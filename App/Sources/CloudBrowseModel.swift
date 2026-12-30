import Foundation
import Observation
import TesseraeKit
import UIKit

@MainActor @Observable
final class CloudBrowseModel {
    enum Preview: Equatable {
        case loading, image(Data), missing, unavailable(String)
        case rateLimited(until: Date?)
    }
    struct DashboardThumbnailRequest: Hashable {
        let id: String
        let updatedAt: Date
        let revision: Int
    }

    let client: CloudReadClient
    var fence: ConnectionFence { client.fence }
    private(set) var snapshot: CloudBootstrap? {
        didSet {
            if !deviceCardFrames.isEmpty {
                let devicesWithFrames = Set(devices.lazy.filter { $0.frame != nil }.map(\.id))
                deviceCardFrames = deviceCardFrames.filter { devicesWithFrames.contains($0.key) }
            }
            if !dashboardThumbnails.isEmpty {
                let pageIDs = Set(pages.map(\.id))
                dashboardThumbnails = dashboardThumbnails.filter { pageIDs.contains($0.key) }
            }
        }
    }
    private(set) var fetchedAt: Date?
    private(set) var isLoading = false
    private(set) var problem: String?
    private(set) var isServerOffline = false
    var connectionProblem: String? {
        isServerOffline ? String(localized: "Server connection issue") : problem
    }
    private(set) var needsSignIn = false
    private(set) var isRestricted = false
    private(set) var deviceCardFrames: [String: Data] = [:]
    private(set) var dashboardThumbnails: [String: Data] = [:]
    private(set) var dashboardThumbnailRevision = 0
    private(set) var collapsedDashboardSectionIDs: Set<String>
    private var dashboardOrderIDs: [String]
    private var displayOrderIDs: [String]
    private(set) var previews: [String: Preview] = [:]
    private(set) var verifiedDetails: Set<String> = []
    private var previewDates: [String: Date] = [:]
    private var pageVersions: [String: Date] = [:]
    private var visibleDetails: Set<String> = []
    private var generation = UUID()
    private var isActive = true
    private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var deviceReadRevision = 0
    @ObservationIgnored private var pollingDevices = false
    private var previewTasks: [String: Task<Void, Never>] = [:]
    private var dashboardThumbnailTasks: [DashboardThumbnailRequest: Task<Void, Never>] = [:]
    private(set) var retryAfter: Date?
    private var hasRateLimitProblem = false
    private let now: @Sendable () -> Date
    private let preferences: UserDefaults
    private let displayOrder: DisplayOrderPreferences
    private let dashboardOrderKey: String
    private let dashboardSectionsKey: String

    init(client: CloudReadClient, preferences: UserDefaults = .standard,
         displayOrder: DisplayOrderPreferences? = nil, now: @escaping @Sendable () -> Date = { Date() }) {
        self.client = client
        self.preferences = preferences
        self.now = now
        let storageID = client.fence.connectionID.rawValue
        self.displayOrder = displayOrder ?? DisplayOrderPreferences(defaults: preferences)
        displayOrderIDs = self.displayOrder.load(for: storageID, migratingFrom: preferences)
        dashboardOrderKey = "dashboard-order." + storageID
        dashboardSectionsKey = "dashboard-collapsed-sections." + storageID
        dashboardOrderIDs = preferences.stringArray(forKey: dashboardOrderKey) ?? []
        collapsedDashboardSectionIDs = Set(preferences.stringArray(forKey: dashboardSectionsKey) ?? [])
    }
    var canSendPhotos: Bool { snapshot?.account.auth.scopes.contains("app:send") == true }

    var devices: [CloudDevice] {
        snapshot?.devices ?? []
    }
    var pages: [CloudPage] {
        snapshot?.pages ?? []
    }

    var sortedDashboards: [CloudPage] {
        DashboardBrowseOrder.sorted(pages, preferredIDs: dashboardOrderIDs) { $0.name }
    }

    var sortedDisplays: [CloudDevice] {
        DisplayOrderPreferences.orderedCloudDisplays(devices, preferredIDs: displayOrderIDs)
    }

    func moveDisplay(_ id: String, to index: Int) {
        guard let order = DashboardBrowseOrder.moving(id, in: sortedDisplays.map(\.id), to: index),
              order != displayOrderIDs else { return }
        displayOrderIDs = order
        displayOrder.save(order, for: fence.connectionID.rawValue)
    }

    func assignedDisplayIDs(for page: CloudPage) -> Set<String> {
        Set(devices.lazy.filter { $0.pageID == page.id }.map(\.id))
    }

    func moveDashboard(_ id: String, to index: Int) {
        guard let order = DashboardBrowseOrder.moving(id, in: sortedDashboards.map(\.id), to: index),
              order != dashboardOrderIDs else { return }
        dashboardOrderIDs = order
        preferences.set(order, forKey: dashboardOrderKey)
    }

    func setDashboardSectionCollapsed(_ id: String, isCollapsed: Bool) {
        if isCollapsed {
            collapsedDashboardSectionIDs.insert(id)
        } else {
            collapsedDashboardSectionIDs.remove(id)
        }
        preferences.set(collapsedDashboardSectionIDs.sorted(), forKey: dashboardSectionsKey)
    }

    func previewVersion(id: String, isDevice: Bool) -> String? {
        if isDevice {
            guard let device = devices.first(where: { $0.id == id }) else { return nil }
            return device.frame.map { $0.digest + ":" + String($0.renderedAt.timeIntervalSince1970) } ?? "no-frame"
        }
        return pages.first(where: { $0.id == id }).map { String($0.updatedAt.timeIntervalSince1970) }
    }
    func invalidate() {
        isActive = false
        clearPrivateState()
        problem = nil
    }
    func refresh() async {
        guard isActive else { return }
        guard retryAfter.map({ $0 <= now() }) != false else { return }
        if let refreshTask { await refreshTask.value; return }
        deviceReadRevision &+= 1
        let generation = generation
        isLoading = true
        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let value = try await client.bootstrap()
                guard self.generation == generation, !Task.isCancelled else { return }
                snapshot = value; fetchedAt = now(); problem = nil
                isServerOffline = false
                hasRateLimitProblem = false
                previews = previews.filter { key, preview in
                    value.devices.contains { key == "device:\($0.id)" } || value.pages.contains {
                        guard key == "page:\($0.id)" else { return false }
                        if case .rateLimited = preview, visibleDetails.contains(key) { return true }
                        return pageVersions[key] == $0.updatedAt
                    }
                }
                let cachedKeys = Set(previews.keys)
                previewDates = previewDates.filter { cachedKeys.contains($0.key) }
                pageVersions = pageVersions.filter { cachedKeys.contains($0.key) }
                needsSignIn = false; isRestricted = false; retryAfter = nil
                resetDashboardThumbnailRequests()
            } catch {
                guard self.generation == generation, !Task.isCancelled else { return }
                handle(error)
            }
            guard self.generation == generation else { return }
            isLoading = false; refreshTask = nil
        }
        refreshTask = task
        await task.value
    }
    // Poll only the device projection. A manual reload or a detail read takes
    // precedence, even if the older response arrives last.
    func refreshDisplayStatus() async {
        guard isActive, snapshot != nil, !needsSignIn, !isRestricted, !Task.isCancelled,
              !pollingDevices, refreshTask == nil, !previewTasks.keys.contains(where: { $0.hasPrefix("device:") }),
              retryAfter.map({ $0 <= now() }) != false else { return }
        pollingDevices = true
        defer { pollingDevices = false }
        let revision = deviceReadRevision
        let generation = generation
        do {
            let devices = try await client.devices()
            guard !Task.isCancelled, self.generation == generation, deviceReadRevision == revision,
                  let current = snapshot else { return }
            snapshot = CloudBootstrap(account: current.account, devices: devices, pages: current.pages)
            if isServerOffline || (hasRateLimitProblem && retryAfter.map({ $0 <= now() }) != false) {
                isServerOffline = false
                problem = nil
                retryAfter = nil
                hasRateLimitProblem = false
            }
        } catch {
            guard !Task.isCancelled, self.generation == generation, deviceReadRevision == revision else { return }
            if Self.isConnectionFailure(error) {
                isServerOffline = true
            } else {
                handleCardPreviewError(error)
            }
        }
    }

    func loadDisplayCardFrame(id: String, version: String) async -> Data? {
        guard isActive, !needsSignIn, !isRestricted,
              retryAfter.map({ $0 <= now() }) != false,
              previewVersion(id: id, isDevice: true) == version else { return nil }
        let generation = generation
        do {
            let data = try await client.devicePreview(id: id)
            guard self.generation == generation, !Task.isCancelled,
                  previewVersion(id: id, isDevice: true) == version else { return nil }
            deviceCardFrames[id] = data
            return data
        } catch {
            guard self.generation == generation, !Task.isCancelled else { return nil }
            handleCardPreviewError(error)
            return nil
        }
    }

    func loadDashboardThumbnail(_ request: DashboardThumbnailRequest) async {
        guard !Task.isCancelled, isActive, !needsSignIn, !isRestricted,
              retryAfter.map({ $0 <= now() }) != false,
              isCurrentDashboardThumbnailRequest(request) else { return }
        if let task = dashboardThumbnailTasks[request] {
            await task.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            defer { dashboardThumbnailTasks[request] = nil }
            do {
                let data = try await client.pagePreview(id: request.id)
                guard !Task.isCancelled, isCurrentDashboardThumbnailRequest(request) else { return }
                if let data, UIImage(data: data) == nil { return }
                dashboardThumbnails[request.id] = data
            } catch {
                guard !Task.isCancelled, isCurrentDashboardThumbnailRequest(request) else { return }
                handleCardPreviewError(error)
            }
        }
        dashboardThumbnailTasks[request] = task
        await task.value
    }

    private func isCurrentDashboardThumbnailRequest(_ request: DashboardThumbnailRequest) -> Bool {
        request.revision == dashboardThumbnailRevision
            && pages.contains { $0.id == request.id && $0.updatedAt == request.updatedAt }
    }

    private func resetDashboardThumbnailRequests() {
        dashboardThumbnailRevision += 1
        dashboardThumbnailTasks.values.forEach { $0.cancel() }
        dashboardThumbnailTasks.removeAll()
    }

    private func handleCardPreviewError(_ error: Error) {
        switch error {
        case CloudReadError.unauthorized, CloudReadError.forbidden, CloudReadError.retryLater,
             ConnectionError.authorizationRequired, ConnectionError.accessRestricted,
             ConnectionError.signedOut, ConnectionError.rotationOutcomeUnknown, ConnectionError.sessionChanged:
            handle(error)
        default:
            break
        }
    }

    func openDetail(id: String, isDevice: Bool, reuseCached: Bool = true) async {
        guard isActive else { return }
        let key = Self.key(id, isDevice)
        if let task = previewTasks[key] { await task.value; return }
        if isDevice { deviceReadRevision &+= 1 }
        visibleDetails.insert(key)
        trimPageCache()
        if let retryAfter, retryAfter > now() {
            previews[key] = .rateLimited(until: retryAfter)
            return
        }
        let generation = generation
        let cached = previews[key]
        let hasVisibleDashboardImage: Bool
        if !isDevice, verifiedDetails.contains(key), case .image = cached {
            hasVisibleDashboardImage = true
        } else {
            hasVisibleDashboardImage = false
            verifiedDetails.remove(key)
            previews[key] = .loading
        }
        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let exists: Bool
                var pageVersion: Date?
                if isDevice {
                    let values = try await client.devices()
                    guard self.generation == generation, !Task.isCancelled else { return }
                    if let current = snapshot {
                        snapshot = CloudBootstrap(account: current.account, devices: values, pages: current.pages)
                    }
                    exists = values.contains { $0.id == id }
                } else {
                    let values = try await client.pages()
                    guard self.generation == generation, !Task.isCancelled else { return }
                    if let current = snapshot {
                        snapshot = CloudBootstrap(account: current.account, devices: current.devices, pages: values)
                    }
                    exists = values.contains { $0.id == id }
                    pageVersion = values.first { $0.id == id }?.updatedAt
                }
                guard exists else {
                    verifiedDetails.remove(key)
                    previews[key] = .unavailable(String(localized: "This item is no longer available."))
                    previewTasks[key] = nil
                    return
                }
                verifiedDetails.insert(key)
                let version = previewVersion(id: id, isDevice: isDevice)
                // Frames are no-store: never reuse a frame across detail openings.
                if !isDevice, reuseCached, case .image = cached,
                   previewDates[key].map({ now().timeIntervalSince($0) < 60 }) == true,
                   pageVersions[key] == pageVersion {
                    previews[key] = cached
                } else {
                    let data = try await (isDevice ? client.devicePreview(id: id) : client.pagePreview(id: id))
                    guard self.generation == generation, !Task.isCancelled else { return }
                    guard previewVersion(id: id, isDevice: isDevice) == version else {
                        previews[key] = .unavailable(String(localized: "This preview changed. Refresh to load the latest image."))
                        previewTasks[key] = nil
                        return
                    }
                    previews[key] = data.map(Preview.image) ?? .missing
                    previewDates[key] = now()
                    if let pageVersion { pageVersions[key] = pageVersion }
                    trimPageCache()
                }
                if hasRateLimitProblem, retryAfter.map({ $0 <= now() }) ?? true {
                    problem = nil
                    retryAfter = nil
                    hasRateLimitProblem = false
                }
            } catch {
                guard self.generation == generation, !Task.isCancelled else { return }
                handle(error)
                if case CloudReadError.retryLater(let seconds) = error {
                    previews[key] = .rateLimited(until: seconds == nil ? nil : retryAfter)
                } else if !needsSignIn && !isRestricted && !hasVisibleDashboardImage {
                    previews[key] = .unavailable(Self.message(error))
                }
            }
            if self.generation == generation { previewTasks[key] = nil }
        }
        previewTasks[key] = task
        await task.value
    }
    func closeDetail(id: String, isDevice: Bool) {
        let key = Self.key(id, isDevice)
        previewTasks[key]?.cancel(); previewTasks[key] = nil
        visibleDetails.remove(key)
        verifiedDetails.remove(key)
        if isDevice { previews[key] = nil; previewDates[key] = nil }
        trimPageCache()
    }
    static func key(_ id: String, _ isDevice: Bool) -> String { "\(isDevice ? "device" : "page"):\(id)" }
    private func trimPageCache() {
        let inactive = previews.keys.filter { $0.hasPrefix("page:") && !visibleDetails.contains($0) }
            .sorted { (previewDates[$0] ?? .distantPast) < (previewDates[$1] ?? .distantPast) }
        let expired = inactive.filter { now().timeIntervalSince(previewDates[$0] ?? .distantPast) >= 60 }
        let surviving = inactive.filter { !expired.contains($0) }
        for key in expired + surviving.prefix(max(0, surviving.count - 12)) {
            previews[key] = nil; previewDates[key] = nil; pageVersions[key] = nil
        }
    }
    func reportReadAuthorizationError(_ error: Error) { handle(error) }

    // Keep sign-in, permission and rate-limit recovery separate from network outages.
    private static func isConnectionFailure(_ error: Error) -> Bool {
        switch error {
        case CloudReadError.unavailable, CloudReadError.unexpectedStatus(500...599),
             ConnectionError.networkTimeout, ConnectionError.operationTimeout:
            return true
        case let failure as URLError:
            return failure.code != .cancelled
        default:
            return false
        }
    }

    private func handle(_ error: Error) {
        isServerOffline = Self.isConnectionFailure(error)
        problem = Self.message(error)
        hasRateLimitProblem = false
        switch error {
        case CloudReadError.unauthorized, ConnectionError.authorizationRequired,
             ConnectionError.rotationOutcomeUnknown, ConnectionError.signedOut, ConnectionError.sessionChanged:
            clearPrivateState(); needsSignIn = true
        case CloudReadError.forbidden, ConnectionError.accessRestricted:
            clearPrivateState(); isRestricted = true
        case CloudReadError.retryLater(let seconds):
            hasRateLimitProblem = true
            if let seconds { retryAfter = now().addingTimeInterval(seconds) }
        default: break
        }
    }
    private func clearPrivateState() {
        isServerOffline = false
        generation = UUID()
        refreshTask?.cancel(); refreshTask = nil
        previewTasks.values.forEach { $0.cancel() }; previewTasks = [:]
        deviceCardFrames.removeAll()
        dashboardThumbnails.removeAll()
        resetDashboardThumbnailRequests()
        snapshot = nil; previews = [:]; fetchedAt = nil; verifiedDetails = []
        visibleDetails = []
        previewDates = [:]; pageVersions = [:]
        isLoading = false
    }
    static func message(_ error: Error) -> String {
        switch error {
        case let error as CloudReadError: error.localizedDescription
        case ConnectionError.authorizationRequired, ConnectionError.signedOut:
            String(localized: "Sign in again to read this Cloud connection.")
        case ConnectionError.accessRestricted:
            String(localized: "Access to this Cloud tenant is unavailable. Choose another connection or sign in again.")
        default: error.localizedDescription
        }
    }
}

extension CloudDevice {
    // Cloud reports wake cadence and last contact, but no Companion freshness enum.
    // Match the self-hosted heartbeat window of three cycles, with a five-minute floor.
    func freshness(at date: Date) -> DisplayFreshness {
        guard let lastSeenAt else { return .unknown }
        if let staleSince, staleSince >= lastSeenAt, staleSince <= date { return .stale }
        let window = max(300, TimeInterval(sleepInterval) * 3)
        return date.timeIntervalSince(lastSeenAt) <= window ? .fresh : .stale
    }
}
