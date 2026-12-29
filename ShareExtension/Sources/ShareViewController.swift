import SwiftUI
import TesseraeKit
import UIKit
import UniformTypeIdentifiers

func validateSingleShareMedia(_ providers: [NSItemProvider]) throws {
    let count = providers.filter {
        $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
            || $0.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
    }.count
    guard count <= 1 else { throw ShareCloudError.multipleItems }
}

struct CloudShareSelection {
    let availableIDs: Set<String>
    let initialIDs: Set<String>
    let omittedPreferences: Bool

    init(devices: [CloudDevice], preferredIDs: [String], targets: [ShareDisplayTarget]? = nil) {
        let compatible = devices.filter { $0.panel.compositionGeometry != nil }
        let ids = Set(compatible.map(\.id))
        availableIDs = targets.map { current in
            ids.intersection(current.filter { !$0.isBluetooth && $0.isAvailable }.compactMap(\.cloudDeviceID))
        } ?? ids
        let preferred = Set(preferredIDs)
        // Keep the original default or no selection. Never substitute another
        // Cloud recipient when the first display is in manual Bluetooth mode.
        let requested = preferred.isEmpty ? Set(compatible.prefix(1).map(\.id)) : preferred
        initialIDs = requested.intersection(availableIDs)
        omittedPreferences = !preferred.isSubset(of: availableIDs)
    }
    var selectionWarning: String? {
        guard omittedPreferences else { return nil }
        return initialIDs.isEmpty
            ? String(localized: "Your saved displays are unavailable. Choose a display to send to.")
            : String(localized: "Some saved displays are unavailable. Review the selected displays before sending.")
    }

    func canSend(_ ids: Set<String>) -> Bool { !ids.isEmpty && ids.isSubset(of: availableIDs) }
}

@MainActor
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
#if DEBUG
        AppConfiguration.recordSystemDiagnostic("share.loaded")
#endif
        // A preferred size only; the host still constrains this for compact and
        // folded presentations, which use the same scrollable composer.
        preferredContentSize = CGSize(width: 960, height: 760)

        let model = ShareComposerModel(extensionContext: extensionContext) { [weak self] busy in
            self?.isModalInPresentation = busy
        }
        let host = UIHostingController(rootView: ShareComposerView(model: model))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)

        Task {
            await model.load()
        }
    }
}

@MainActor
private final class ShareComposerModel: ObservableObject {
    enum Phase: Equatable {
        case loading
        case ready
        case submitting
        case succeeded
        case failed
    }

    enum ContentKind {
        case image
        case link
    }

    @Published var phase: Phase = .loading
    @Published var snapshot: CompanionSnapshot?
    @Published private(set) var cloudSnapshot: CloudBootstrap?
    @Published private(set) var cloudResult: CloudEntryCompletion?
    private var cloudFence: ConnectionFence?
    private var cloudDecision: UUID?
    private var cloudAccountName: String?
    private var selectedCloudID: ConnectionID?
    @Published var selectedDeviceIDs: Set<String> = []
    @Published var previewDeviceID: String?
    @Published var fit: ImageFitMode = .fill
    @Published var previewImage: UIImage?
    @Published var contentKind: ContentKind?
    @Published var sharedURL: URL?
    @Published var linkKind: LinkPushKind = .webpage
    @Published var errorMessage: String?
    @Published private(set) var invalidInput = false
    @Published private(set) var bluetoothSession: BluetoothShareSession?
    @Published private(set) var bluetoothTargetID: String?
    @Published private(set) var bluetoothIsBusy = false
    @Published private(set) var isPreparingMedia = false
    let framingSession = PhotoFramingSession()
    let mediaFrames: MediaFrameSession
#if DEBUG
    private var testCompletion: (() -> Void)?
#endif
    private var appliedMediaRevision: UUID?

    private weak var extensionContext: NSExtensionContext?
    private var imageData: Data?
    private var contentType = "image/jpeg"
    private var fileName = "shared-photo.jpg"
    private var queuedImageRequests: [SharedImageRequest] = []
    private var queuedLinkRequest: SharedLinkRequest?
    private var failedRequestRetained = false

    private let stateStore: any CompanionStateStoring
    private let sendPreferences: any CompanionSendPreferencesStoring
    private let displayOrderPreferences: DisplayOrderPreferences
    private let queueStore: any ShareQueueStoring
    private let linkQueueStore: any LinkShareQueueStoring
    private let activityThumbnails: any ActivityThumbnailStoring
    private let credentials: any CredentialStoring
    private var client: any TesseraeServing
    private let connectionRuntime: ConnectionRuntime?
    private let connectionDirectory: URL?
    private let bluetoothRecords = BluetoothDisplayStore(fileURL: BluetoothDisplayStore.sharedInventoryURL,
        receiptDirectoryURL: BluetoothDisplayStore.sharedReceiptDirectoryURL, isReadOnly: true)
    private let protectDismissal: (Bool) -> Void

    init(extensionContext: NSExtensionContext?, mediaFrames: MediaFrameSession? = nil,
         displayOrderPreferences: DisplayOrderPreferences? = nil,
         protectDismissal: @escaping (Bool) -> Void) {
        self.extensionContext = extensionContext
        self.mediaFrames = mediaFrames ?? MediaFrameSession()
        self.protectDismissal = protectDismissal

        let appGroup = AppConfiguration.stateSuiteName
        let containerURL = AppConfiguration.sharedContainerURL
        let accessGroup = AppConfiguration.keychainAccessGroup
        connectionDirectory = containerURL

        let runtime = containerURL.map {
            ConnectionRuntime(directory: $0, suiteName: appGroup,
                keychainService: AppConfiguration.keychainService, accessGroup: accessGroup,
                identity: TesseraeClientIdentity(appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0",
                                                 installationID: "share-extension"), isPrimary: false,
                transport: AppConfiguration.cloudReadTestTransport)
        }
        connectionRuntime = runtime
        stateStore = runtime?.stateStore ?? UserDefaultsCompanionStateStore(suiteName: appGroup)
        sendPreferences = UserDefaultsCompanionSendPreferencesStore(
            suiteName: appGroup, directoryURL: containerURL
        )
        self.displayOrderPreferences = displayOrderPreferences ?? DisplayOrderPreferences(
            defaults: appGroup.flatMap(UserDefaults.init(suiteName:)) ?? .standard
        )
        queueStore = FileShareQueueStore(directoryURL: containerURL)
        linkQueueStore = FileLinkShareQueueStore(directoryURL: containerURL)
        activityThumbnails = FileActivityThumbnailStore(
            directoryURL: containerURL
        )
        let keychain = KeychainCredentialStore(
            service: AppConfiguration.keychainService,
            accessGroup: accessGroup
        )
        credentials = keychain
        client = runtime?.bootstrapClient() ?? ConnectionRuntime.localClient(
            credentials: keychain,
            identity: TesseraeClientIdentity(
                appVersion: Bundle.main.object(
                    forInfoDictionaryKey: "CFBundleShortVersionString"
                ) as? String ?? "0.1.0",
                installationID: "share-extension"
            )
        )
    }

    var displays: [DisplaySummary] {
        guard let snapshot else { return [] }
        return displayOrderPreferences.orderedDisplays(
            snapshot.displays, for: snapshot.activeInstance.storageID
        )
    }

    var canSend: Bool {
        (phase == .ready || (phase == .failed && bluetoothTargetID == nil))
            && !isPreparingMedia
            && !mediaFrames.isBusy
            && (mediaFrames.source == nil || appliedMediaRevision == mediaFrames.outputRevision)
            && (
                contentKind == .image && imageData != nil
                    || contentKind == .link && sharedURL != nil
            )
            && (bluetoothTargetID != nil
                ? bluetoothTarget?.isAvailable == true && bluetoothSession?.canSend == true
                : !selectedDeviceIDs.isEmpty && (snapshot != nil || cloudSnapshot.map {
                    CloudShareSelection(devices: $0.devices, preferredIDs: [], targets: sendTargets).canSend(selectedDeviceIDs)
                } == true))
    }

    var sendTargets: [ShareDisplayTarget] {
        let records = bluetoothSession?.nearby.displayRecords ?? bluetoothRecords
        let nearby = bluetoothSession?.devices ?? []
        if let cloudSnapshot, let selectedCloudID {
            let ordered = DisplayOrderPreferences.orderedCloudDisplays(cloudSnapshot.devices,
                preferredIDs: displayOrderPreferences.load(for: selectedCloudID.rawValue))
            return ShareDisplayTarget.cloudCatalog(displays: ordered, connectionID: selectedCloudID,
                records: records, nearby: nearby)
        }
        return ShareDisplayTarget.catalog(displays: displays, serverID: snapshot?.activeInstance.storageID,
            records: records, nearby: nearby)
    }

    var bluetoothTarget: ShareDisplayTarget? { sendTargets.first { $0.id == bluetoothTargetID } }
    var previewPanel: PanelProfile? {
        if let bluetoothTarget {
            return bluetoothSession?.panel(for: bluetoothTarget) ?? bluetoothTarget.panel
        }
        return previewTarget?.panel
    }
    var previewName: String? { bluetoothTarget?.name ?? previewTarget?.name }
    var previewTargets: [ShareDisplayTarget] {
        sendTargets.filter { !$0.isBluetooth && selectedDeviceIDs.contains($0.resourceID) }
    }
    var previewTarget: ShareDisplayTarget? {
        previewTargets.first { $0.resourceID == previewDeviceID } ?? previewTargets.first
    }
    var previewContentInset: Int {
        cloudSnapshot?.devices.first { $0.id == previewTarget?.cloudDeviceID }?.panel.underscan ?? 0
    }
    var previewAspect: PanelAspectRatio? {
        if let cloud = cloudSnapshot?.devices.first(where: { $0.id == previewTarget?.cloudDeviceID }),
           let geometry = cloud.panel.compositionGeometry { return PanelAspectRatio(width: geometry.width, height: geometry.height) }
        return previewPanel.map(PanelAspectRatio.init(panel:))
    }
    var cloudLabel: String? { cloudAccountName }
    var hasCloudOutcome: Bool { cloudResult != nil }

    func canSelect(_ target: ShareDisplayTarget) -> Bool {
        target.isAvailable && (!target.isBluetooth ||
            (contentKind == .image && bluetoothSession?.nearby.bluetoothUnavailableMessage == nil))
    }

    func select(_ target: ShareDisplayTarget) {
        guard canSelect(target), !isBusy, !mediaFrames.isBusy, !framingSession.isFrozen else { return }
        errorMessage = nil
        if target.isBluetooth {
            selectedDeviceIDs = []
            if bluetoothTargetID == target.id, bluetoothSession?.failure == nil {
                bluetoothTargetID = nil
                bluetoothSession?.changeDisplay()
            } else {
                bluetoothTargetID = target.id
                if let device = target.nearby { bluetoothSession?.select(device) }
                else { bluetoothSession?.changeDisplay() }
            }
        } else {
            if bluetoothTargetID != nil { bluetoothSession?.changeDisplay() }
            bluetoothTargetID = nil
            if selectedDeviceIDs.contains(target.resourceID) { selectedDeviceIDs.remove(target.resourceID) }
            else { selectedDeviceIDs.insert(target.resourceID); previewDeviceID = target.resourceID }
        }
        if !fitModes.contains(fit) {
            fit = fitModes.contains(.fill) ? .fill : fitModes.first ?? .fill
        }
    }

    func reconcileBluetoothSelection() {
        selectedDeviceIDs.subtract(sendTargets.filter(\.isBluetooth).map(\.resourceID))
        guard let session = bluetoothSession, bluetoothTargetID != nil, !isBusy else { return }
        // Once authenticated info supplies a full identity, fold a discovery row into its saved row.
        if bluetoothTarget == nil, let id = session.selectedDevice?.id,
           let resolved = sendTargets.first(where: { $0.nearby?.id == id }) {
            bluetoothTargetID = resolved.id
        }
        if let device = bluetoothTarget?.nearby,
           session.selectedDevice?.id != device.id {
            session.select(device)
        }
    }

    func sendBluetooth() {
        guard canSend, bluetoothTargetID != nil, let session = bluetoothSession,
              let image = previewImage, let panel = previewPanel else { return }
        phase = .submitting
        framingSession.freeze()
        errorMessage = nil
        protectDismissal(true)
        session.send(image: image, fit: fit,
            framing: framingSession.framing(for: PanelAspectRatio(panel: panel)),
            preparationChanged: setBluetoothBusy)
    }

    var sharedImageData: Data? { imageData }
    var isBusy: Bool { bluetoothIsBusy || isPreparingMedia || phase == .submitting }

    func setBluetoothBusy(_ busy: Bool) {
        bluetoothIsBusy = busy
        if !busy, phase == .submitting, let failure = bluetoothSession?.failure {
            phase = .ready
            errorMessage = failure
            framingSession.resumeEditing()
        }
        protectDismissal(isBusy)
    }

    func bluetoothSent() {
        phase = .succeeded
        complete()
    }

    func applyMediaFrame() {
        guard phase != .submitting, !framingSession.isFrozen,
              appliedMediaRevision != mediaFrames.outputRevision,
              let image = mediaFrames.output else { return }
        appliedMediaRevision = mediaFrames.outputRevision
        imageData = image.data
        previewImage = UIImage(data: image.data)
        contentType = image.contentType
        fileName = "shared-photo.\(image.fileExtension)"
        framingSession.discardAnalysis()
    }

    func replaceSharedMedia(_ selection: MediaPickerSelection) async {
        guard !isBusy else { return }
        isPreparingMedia = true
        defer { isPreparingMedia = false }
        do {
            let displayMaxEdge = displays.map { max($0.panel.width, $0.panel.height) }.max() ?? 2_048
            let source = try await selection.load(maximumPixelSize: max(2_048, displayMaxEdge))
            try Task.checkCancellation()
            mediaFrames.adopt(source)
            framingSession.replaceImage()
            applyMediaFrame()
            errorMessage = nil
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    func autoFrame(aspect: PanelAspectRatio) {
        guard phase == .ready, framingEditorIsActive,
              !selectedDeviceIDs.isEmpty || bluetoothTargetID != nil,
              let imageData else { return }
        framingSession.request(data: imageData, aspect: aspect, maximumZoom: maximumFramingZoom)
    }

    var automaticFramingContext: PhotoFramingSession.AutomaticContext {
        .init(
            imageID: framingSession.imageID, instanceID: selectedCloudID?.rawValue ?? snapshot?.activeInstance.storageID,
            aspect: previewAspect,
            targetIDs: bluetoothTargetID.map { [$0] } ?? selectedDeviceIDs, maximumZoom: maximumFramingZoom,
            isReady: phase == .ready && framingEditorIsActive
        )
    }

    func updateAutomaticFraming(_ context: PhotoFramingSession.AutomaticContext) {
        framingSession.updateAutomaticContext(context, data: imageData)
    }

    var previewDisplay: DisplaySummary? {
        if let previewDeviceID,
           selectedDeviceIDs.contains(previewDeviceID),
           let preview = displays.first(where: { $0.id == previewDeviceID })
        {
            return preview
        }
        return displays.first { selectedDeviceIDs.contains($0.id) }
    }

    var selectedDisplays: [DisplaySummary] {
        displays.filter { selectedDeviceIDs.contains($0.id) }
    }

    var supportsImageFraming: Bool {
        bluetoothTargetID != nil || cloudSnapshot != nil || snapshot?.capabilities?.supportsImageFraming == true
    }

    var maximumFramingZoom: Double {
        bluetoothTargetID != nil || cloudSnapshot != nil ? 4 : max(snapshot?.capabilities?.limits.imageFramingMaxZoom ?? 1, 1)
    }

    var framingEditorIsActive: Bool {
        contentKind == .image
            && fit == .fill
            && previewImage != nil
            && supportsImageFraming
    }

    var fitModes: [ImageFitMode] {
        if bluetoothTargetID != nil || cloudSnapshot != nil { return [.fill, .fit] }
        let advertised = snapshot?.capabilities?.limits.imageFitModes
            ?? ImageFitMode.legacyModes
        let modes = ImageFitMode.allCases.filter(advertised.contains)
        return modes.isEmpty ? ImageFitMode.legacyModes : modes
    }

    var supportedLinkKinds: [LinkPushKind] {
        guard let capabilities = snapshot?.capabilities else { return [] }
        return LinkPushKind.allCases.filter(capabilities.supports)
    }

    func load() async {
        do {
            try? await queueStore.purge(
                expiredBefore: Date().addingTimeInterval(-24 * 60 * 60)
            )
            try? await linkQueueStore.purge(
                expiredBefore: Date().addingTimeInterval(-24 * 60 * 60)
            )
            // Bluetooth photo sharing is independent of server pairing and reachability.
            if let saved = try await stateStore.load() {
                if let connectionRuntime {
                    guard let fence = saved.connectionFence else { throw ConnectionError.invalidIdentity }
                    try await connectionRuntime.sessions.validate(fence)
                    client = try connectionRuntime.client(for: saved)
                    snapshot = saved
                } else if try await credentials.token(for: saved.activeInstance.id) != nil {
                    snapshot = saved
                }
            }
            if self.snapshot == nil, let runtime = connectionRuntime,
               let id = try runtime.registry.selectedID(), let saved = try runtime.registry.connection(id),
               case .cloud = saved.identity {
                selectedCloudID = id
                cloudAccountName = saved.name
                do {
                    let transport = try await runtime.cloudTransport(for: id)
                    let loaded = try await CloudReadClient(transport: transport).bootstrap()
                    cloudSnapshot = loaded; cloudFence = transport.fence
                } catch { errorMessage = error.localizedDescription }
            }
            let snapshot = self.snapshot
            let availableLinkKinds = LinkPushKind.allCases.filter {
                snapshot?.capabilities?.supports($0) == true
            }
            try validateSingleSharedMedia()
            if let url = try await loadSharedURLIfPresent() {
                guard selectedCloudID == nil else { throw ShareCloudError.unsupportedLink }
                guard snapshot != nil else { throw ShareComposerError.notPaired }
                guard !availableLinkKinds.isEmpty else {
                    throw ShareComposerError.linkUnsupported
                }
                sharedURL = url
                contentKind = .link
                linkKind = availableLinkKinds.contains(.webpage)
                    ? .webpage
                    : availableLinkKinds[0]
            } else {
                let displayMaxEdge = snapshot?.displays
                    .map { max($0.panel.width, $0.panel.height) }
                    .max() ?? 2_048
                let loaded = try await loadSharedImage(
                    maximumPixelSize: max(2_048, displayMaxEdge)
                )
                imageData = loaded.data
                framingSession.replaceImage()
                previewImage = UIImage(data: loaded.data)
                contentType = loaded.contentType
                fileName = loaded.fileName
                contentKind = .image
                fit = .fill
                bluetoothSession = BluetoothShareSession()
                bluetoothSession?.start()
            }
            if let cloud = cloudSnapshot, let id = selectedCloudID {
                do {
                    let preferences = try await sendPreferences.preferences(for: id.rawValue)
                    let selection = CloudShareSelection(devices: cloud.devices,
                        preferredIDs: preferences?.deviceIDs ?? [], targets: sendTargets)
                    selectedDeviceIDs = selection.initialIDs
                    errorMessage = selection.selectionWarning
                    previewDeviceID = previewTargets.first?.resourceID
                    if let preferredFit = preferences?.imageFitMode, [.fill, .fit].contains(preferredFit) { fit = preferredFit }
                } catch {
                    selectedDeviceIDs = []
                    previewDeviceID = nil
                    errorMessage = String(localized: "Could not load your saved displays. Choose a display to send to.")
                }
                phase = .ready
                return
            }
            guard let snapshot else {
                phase = .ready
                return
            }
            let savedPreferences = try? await sendPreferences.preferences(
                for: snapshot.activeInstance.storageID
            )
            let availableDeviceIDs = Set(displays.map(\.id))
            let preferredDeviceIDs = Set(savedPreferences?.deviceIDs ?? [])
                .intersection(availableDeviceIDs)
            if !preferredDeviceIDs.isEmpty {
                selectedDeviceIDs = preferredDeviceIDs
            } else {
                selectedDeviceIDs = Set(displays.prefix(1).map(\.id))
            }
            previewDeviceID = displays.first {
                selectedDeviceIDs.contains($0.id)
            }?.id
            if let preferredBluetooth = sendTargets.first(where: { selectedDeviceIDs.contains($0.id) && $0.isBluetooth }) {
                if canSelect(preferredBluetooth), let device = preferredBluetooth.nearby {
                    selectedDeviceIDs = []
                    bluetoothTargetID = preferredBluetooth.id
                    bluetoothSession?.select(device)
                }
            }
            selectedDeviceIDs.subtract(sendTargets.filter(\.isBluetooth).map(\.id))
            if let preferredFit = savedPreferences?.imageFitMode,
               [.fill, .fit].contains(preferredFit),
               fitModes.contains(preferredFit)
            {
                fit = preferredFit
            } else if !fitModes.contains(fit) {
                fit = fitModes.contains(.fill) ? .fill : fitModes.first ?? .fill
            }
            phase = .ready
        } catch {
            invalidInput = error is ShareCloudError
            errorMessage = error.localizedDescription
            phase = .failed
        }
    }

    func send(imageTargetGroups: [ImageSendTargetGroup] = []) async {
        if cloudSnapshot != nil, bluetoothTargetID == nil { await sendCloud(); return }
        guard
            let snapshot,
            phase == .ready || phase == .failed,
            !mediaFrames.isBusy,
            mediaFrames.source == nil || appliedMediaRevision == mediaFrames.outputRevision,
            !selectedDeviceIDs.isEmpty
        else {
            return
        }
        phase = .submitting
        protectDismissal(true)
        defer { protectDismissal(false) }
        if contentKind == .image { framingSession.freeze() }
        errorMessage = nil
        failedRequestRetained = false
        await savePreferences()

        do {
            let submittedJobs: [PushJob]
            var submissionError: (any Error)?
            switch contentKind {
            case .image:
                guard let imageData else { return }
                let maximumPixelSize = snapshot.capabilities?.limits.imageMaxEdge
                    ?? snapshot.displays.map { max($0.panel.width, $0.panel.height) }.max() ?? 2_048
                let sourceType = contentType
                let prepared = try await Task.detached(priority: .userInitiated) {
                    try UploadImagePreparer.prepare(data: imageData, fallbackContentType: sourceType,
                                                   maximumPixelSize: maximumPixelSize)
                }.value
                try validate(data: prepared.data, contentType: prepared.contentType, capabilities: snapshot.capabilities)
                contentType = prepared.contentType
                fileName = "shared-photo.\(prepared.fileExtension)"
                let outcome = try await submitImages(
                    prepared.data,
                    targetGroups: imageTargetGroups,
                    snapshot: snapshot
                )
                submittedJobs = outcome.jobs
                submissionError = outcome.firstError
            case .link:
                guard let sharedURL else { return }
                submittedJobs = [
                    try await submitLink(
                        sharedURL,
                        snapshot: snapshot
                    ),
                ]
            case nil:
                return
            }
            let submittedIDs = Set(submittedJobs.map(\.id))
            let jobs = submittedJobs
                + snapshot.jobs.filter { !submittedIDs.contains($0.id) }
            try await stateStore.save(
                CompanionSnapshot(
                    activeInstance: snapshot.activeInstance,
                    capabilities: snapshot.capabilities,
                    displays: snapshot.displays,
                    dashboards: snapshot.dashboards,
                    jobs: jobs,
                    activityClearedBefore: snapshot.activityClearedBefore,
                    connectionFence: snapshot.connectionFence
                )
            )
            if let submissionError {
                errorMessage = failedRequestRetained
                    ? [
                        submissionError.localizedDescription,
                        queuedRetryMessage,
                    ].joined(separator: " ")
                    : submissionError.localizedDescription
                phase = .failed
                return
            }
            phase = .succeeded
            try? await Task.sleep(for: .milliseconds(220))
            guard phase == .succeeded else { return }
            complete()
        } catch {
            errorMessage = failedRequestRetained
                ? [
                    error.localizedDescription,
                    queuedRetryMessage,
                ].joined(separator: " ")
                : error.localizedDescription
            phase = .failed
        }
    }

    private func submitImages(
        _ imageData: Data,
        targetGroups: [ImageSendTargetGroup],
        snapshot: CompanionSnapshot
    ) async throws -> ImageSubmissionOutcome {
        if queuedImageRequests.isEmpty {
            guard !targetGroups.isEmpty else {
                throw TesseraeClientError.noTargets
            }
            queuedImageRequests = targetGroups.map { group in
                SharedImageRequest(
                    instanceID: snapshot.activeInstance.storageID,
                    connectionEpoch: snapshot.connectionFence?.epoch,
                    fileName: fileName,
                    contentType: contentType,
                    fit: fit,
                    framing: group.framing,
                    deviceIDs: group.deviceIDs,
                    overrideQuietHours: ManualSendPolicy.overridesQuietHours
                )
            }
        }

        var jobs: [PushJob] = []
        var remaining: [SharedImageRequest] = []
        var firstError: (any Error)?
        for request in queuedImageRequests {
            let submitting = request.updating(
                status: .submitting,
                error: nil
            )
            do {
                // Re-enqueueing is intentional: it gives every ratio group a
                // stable request and idempotency key even if persistence failed
                // part-way through the previous attempt.
                try await queueStore.enqueue(
                    imageData: imageData,
                    request: request
                )
                try await queueStore.update(submitting)
                let job = try await client.sendImage(
                    data: imageData,
                    fileName: submitting.fileName,
                    contentType: submitting.contentType,
                    fit: submitting.fit,
                    framing: submitting.framing,
                    deviceIDs: submitting.deviceIDs,
                    overrideQuietHours: submitting.overrideQuietHours,
                    idempotencyKey: submitting.idempotencyKey,
                    instance: snapshot.activeInstance
                )
                _ = try? await activityThumbnails.save(
                    imageData: imageData,
                    jobID: job.id,
                    instanceID: snapshot.activeInstance.storageID,
                    createdAt: job.createdAt
                )
                try await queueStore.remove(submitting)
                jobs.append(job)
            } catch {
                let failed = request.updating(
                    status: .failed,
                    error: error.localizedDescription
                )
                try? await queueStore.update(failed)
                remaining.append(failed)
                if firstError == nil {
                    firstError = error
                }
            }
        }
        queuedImageRequests = remaining
        failedRequestRetained = !remaining.isEmpty
        return ImageSubmissionOutcome(jobs: jobs, firstError: firstError)
    }

    private func submitLink(
        _ url: URL,
        snapshot: CompanionSnapshot
    ) async throws -> PushJob {
        guard supportedLinkKinds.contains(linkKind) else {
            throw ShareComposerError.linkUnsupported
        }
        let request = queuedLinkRequest ?? SharedLinkRequest(
            instanceID: snapshot.activeInstance.storageID,
                    connectionEpoch: snapshot.connectionFence?.epoch,
            url: url,
            kind: linkKind,
            fit: fit,
            deviceIDs: Array(selectedDeviceIDs).sorted(),
            overrideQuietHours: ManualSendPolicy.overridesQuietHours
        )
        do {
            if queuedLinkRequest == nil {
                try await linkQueueStore.enqueue(request)
                queuedLinkRequest = request
            }
            let submitting = request.updating(
                status: .submitting,
                error: nil
            )
            try await linkQueueStore.update(submitting)
            queuedLinkRequest = submitting

            let job: PushJob
            switch submitting.kind {
            case .imageURL:
                job = try await client.sendImageURL(
                    url: submitting.url,
                    fit: submitting.fit,
                    deviceIDs: submitting.deviceIDs,
                    overrideQuietHours: submitting.overrideQuietHours,
                    idempotencyKey: submitting.idempotencyKey,
                    instance: snapshot.activeInstance
                )
            case .webpage:
                job = try await client.sendWebpage(
                    url: submitting.url,
                    fit: submitting.fit,
                    viewportW: nil,
                    deviceIDs: submitting.deviceIDs,
                    overrideQuietHours: submitting.overrideQuietHours,
                    idempotencyKey: submitting.idempotencyKey,
                    instance: snapshot.activeInstance
                )
            }
            try await linkQueueStore.remove(submitting)
            queuedLinkRequest = nil
            return job
        } catch {
            if shouldRetainLinkRequest(after: error) {
                let failed = request.updating(
                    status: .failed,
                    error: error.localizedDescription
                )
                try? await linkQueueStore.update(failed)
                queuedLinkRequest = failed
                failedRequestRetained = true
            } else {
                try? await linkQueueStore.remove(request)
                queuedLinkRequest = nil
            }
            throw error
        }
    }

    private func shouldRetainLinkRequest(after error: Error) -> Bool {
        guard let clientError = error as? TesseraeClientError else {
            return true
        }
        switch clientError {
        case let .server(code, _, _):
            return ![
                "invalid_request",
                "invalid_target",
                "url_blocked",
            ].contains(code)
        case let .httpStatus(status):
            return status == 408 || status == 429 || status >= 500
        case .invalidPairingCode,
             .invalidServerURL,
             .missingFeatures,
             .noTargets,
             .pairingUnavailable:
            return false
        case .decoding,
             .forbidden,
             .incompatibleServer,
             .invalidResponse,
             .missingCredential,
             .offlineAlbumConflict,
             .offlineAlbumUnsupportedTargets,
             .transport,
             .unauthorized,
             .unavailable:
            return true
        }
    }

    private var queuedRetryMessage: String {
        switch contentKind {
        case .image:
            String(
                localized: "The image is saved for up to 24 hours and the app will retry with the same request key."
            )
        case .link:
            String(
                localized: "The link is saved for up to 24 hours and the app will retry with the same request key."
            )
        case nil:
            ""
        }
    }

    func savePreferences() async {
        guard bluetoothTargetID == nil, !selectedDeviceIDs.isEmpty,
              cloudSnapshot == nil || errorMessage == nil,
              let storageID = selectedCloudID?.rawValue ?? snapshot?.activeInstance.storageID else { return }
        try? await sendPreferences.save(
            CompanionSendPreferences(
                instanceID: storageID,
                deviceIDs: Array(selectedDeviceIDs),
                imageFitMode: fit
            )
        )
    }

    private func validateSingleSharedMedia() throws {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else { return }
        try validateSingleShareMedia(items.flatMap { $0.attachments ?? [] })
    }

    private func sendCloud() async {
        guard canSend, !isBusy, let runtime = connectionRuntime, let fence = cloudFence,
              let snapshot = cloudSnapshot, let bytes = imageData,
              let directory = connectionDirectory else { return }
        phase = .submitting; errorMessage = nil; framingSession.freeze(); protectDismissal(true)
        defer { protectDismissal(false) }
        if cloudDecision == nil { cloudDecision = UUID() }
        do {
            let geometry = Dictionary(uniqueKeysWithValues: try snapshot.devices.filter { selectedDeviceIDs.contains($0.id) }.map {
                guard let geometry = $0.panel.compositionGeometry else { throw CloudSubmissionError.changedGeometry }
                return ($0.id, geometry)
            })
            let targets = try CloudEntryTargets(connectionID: fence.connectionID, deviceIDs: selectedDeviceIDs.sorted(),
                reviewedFence: fence, reviewedGeometry: geometry)
#if DEBUG
            AppConfiguration.recordSystemInput(decision: cloudDecision!, data: bytes, contentType: contentType,
                recipe: .init(fit: fit, framings: framingSession.framings), deviceIDs: selectedDeviceIDs.sorted(),
                sourceKind: String(describing: mediaFrames.source?.kind),
                requestedSeconds: mediaFrames.usesPrimaryImage ? nil : mediaFrames.position * mediaFrames.duration,
                outputRevision: appliedMediaRevision)
#endif
            let request = CloudEntryRequest.photo(targets: targets, data: bytes, contentType: contentType,
                recipe: .init(fit: fit, framings: framingSession.framings))
            cloudResult = try await CloudPhotoPreparer.systemEntry(runtime: runtime, directory: directory)
                .submit(request, decision: cloudDecision!)
#if DEBUG
            AppConfiguration.recordSystemDiagnostic("share.completed")
#endif
            await savePreferences()
            phase = .ready
        } catch { errorMessage = error.localizedDescription; phase = .ready; framingSession.resumeEditing() }
    }

    func complete() {
        mediaFrames.cancelWork()
        protectDismissal(false)
        framingSession.discardAnalysis()
        bluetoothSession?.stop()
#if DEBUG
        if let testCompletion { testCompletion(); return }
#endif
        extensionContext?.completeRequest(returningItems: nil)
    }

    func cancel() {
        mediaFrames.cancelWork()
        guard !isBusy else { return }
        framingSession.discardAnalysis()
        bluetoothSession?.stop()
        extensionContext?.cancelRequest(
            withError: ShareComposerError.cancelled
        )
    }

    private func loadSharedURLIfPresent() async throws -> URL? {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            throw ShareComposerError.noSharedItem
        }
        let providers = items.flatMap { $0.attachments ?? [] }
        if providers.contains(where: { $0.hasItemConformingToTypeIdentifier(UTType.movie.identifier) }) { return nil }
        guard let provider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.url.identifier)
        }) else {
            return nil
        }

        let url = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<URL, Error>) in
            provider.loadItem(
                forTypeIdentifier: UTType.url.identifier,
                options: nil
            ) { item, error in
                if let url = item as? URL {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(
                        throwing: error ?? ShareComposerError.invalidURL
                    )
                }
            }
        }
        guard
            let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https",
            url.host() != nil,
            url.user() == nil,
            url.password() == nil
        else {
            throw ShareComposerError.invalidURL
        }
        return url
    }

    private func loadSharedImage(
        maximumPixelSize: Int
    ) async throws -> (
        data: Data,
        contentType: String,
        fileName: String
    ) {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            throw ShareComposerError.noSharedItem
        }
        let providers = items.flatMap { item in
            item.attachments ?? []
        }
        guard let provider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
                || $0.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
        }) else {
            throw ShareComposerError.noSharedItem
        }

        let selection = MediaPickerSelection(provider: provider, allowsLibraryRecovery: true)
        if selection.kind != .photo {
            let source = try await selection.load(maximumPixelSize: maximumPixelSize)
            mediaFrames.adopt(source)
            appliedMediaRevision = mediaFrames.outputRevision
            let prepared = source.primaryImage
            return (prepared.data, prepared.contentType, "shared-photo.\(prepared.fileExtension)")
        }

        let type = provider.registeredTypeIdentifiers
            .compactMap(UTType.init)
            .first(where: { $0.conforms(to: UTType.image) }) ?? .jpeg
        let data = try await loadData(
            from: provider,
            typeIdentifier: type.identifier
        )
        let prepared: PreparedUploadImage
        do {
            prepared = try await Task.detached(priority: .userInitiated) {
                try UploadImagePreparer.prepare(
                    data: data,
                    fallbackContentType: type.preferredMIMEType ?? "image/jpeg",
                    maximumPixelSize: maximumPixelSize
                )
            }.value
        } catch UploadImagePreparationError.decoding {
            // UIKit share sources may vend an archived UIImage rather than image-file bytes.
            let pixels = try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Data, Error>) in
                provider.loadItem(forTypeIdentifier: type.identifier, options: nil) { object, error in
                    if let image = object as? UIImage, let data = image.pngData() {
                        continuation.resume(returning: data)
                    } else if let url = object as? URL, url.isFileURL {
                        do { continuation.resume(returning: try Data(contentsOf: url)) }
                        catch { continuation.resume(throwing: error) }
                    } else { continuation.resume(throwing: error ?? ShareComposerError.noImage) }
                }
            }
            prepared = try await Task.detached(priority: .userInitiated) {
                try UploadImagePreparer.prepare(data: pixels, fallbackContentType: "image/png",
                                               maximumPixelSize: maximumPixelSize)
            }.value
        }
        return (
            prepared.data,
            prepared.contentType,
            "shared-photo.\(prepared.fileExtension)"
        )
    }

    private func loadData(
        from provider: NSItemProvider,
        typeIdentifier: String
    ) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadDataRepresentation(
                forTypeIdentifier: typeIdentifier
            ) { data, error in
                if let data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(
                        throwing: error ?? ShareComposerError.noImage
                    )
                }
            }
        }
    }

    private func validate(
        data: Data,
        contentType: String,
        capabilities: ServerCapabilities?
    ) throws {
        guard let capabilities else { return }
        guard data.count <= capabilities.limits.imageUploadBytes else {
            throw ShareComposerError.imageTooLarge(
                capabilities.limits.imageUploadBytes
            )
        }
        guard capabilities.limits.imageContentTypes.contains(contentType) else {
            throw ShareComposerError.unsupportedImageType(contentType)
        }
        if
            let image = UIImage(data: data),
            max(
                image.size.width * image.scale,
                image.size.height * image.scale
            ) > CGFloat(capabilities.limits.imageMaxEdge)
        {
            throw ShareComposerError.imageDimensionsTooLarge(
                capabilities.limits.imageMaxEdge
            )
        }
    }
}

#if DEBUG
extension ShareComposerModel {
    static func fixture(image: UIImage, data: Data, mediaFrames: MediaFrameSession,
                        onBusy: @escaping (Bool) -> Void, onSent: @escaping () -> Void) -> ShareComposerModel {
        let orderSuite = ProcessInfo.processInfo.environment["TESSERAE_UI_TEST_SHARE_DISPLAY_ORDER"] == "1"
            ? "ShareComposerOrderTests.\(UUID().uuidString)" : nil
        let orderDefaults = orderSuite.flatMap(UserDefaults.init(suiteName:))
        let orderPreferences = orderDefaults.map { DisplayOrderPreferences(defaults: $0) }
        let model = ShareComposerModel(extensionContext: nil, mediaFrames: mediaFrames,
            displayOrderPreferences: orderPreferences, protectDismissal: onBusy)
        model.imageData = data
        model.previewImage = image
        model.contentKind = .image
        model.fit = .fill
        model.phase = .ready
        model.testCompletion = {
            if let orderSuite { orderDefaults?.removePersistentDomain(forName: orderSuite) }
            onSent()
        }
        let records = BluetoothDisplayStore(fileURL: nil)
        let nearby = NearbyDeviceManager(displayRecords: records, photoSharingOnly: true)
        if ProcessInfo.processInfo.environment["TESSERAE_UI_TEST_UNIFIED_SHARE_TARGETS"] == "1",
           let device = nearby.nearbyDevices.first {
            let instance = TesseraeInstance(id: "share-test", name: "Test Server",
                baseURL: URL(string: "http://127.0.0.1")!, serverVersion: "test", timezone: "UTC", webURL: "/")
            records.activeServerID = instance.storageID
            records.observe(deviceID: "picpak-f85b1ba1b2c3", name: "Kitchen", mode: .bluetooth,
                batteryMillivolts: nil, peripheralID: device.id)
            let panel = PanelProfile(width: 400, height: 300, gamut: "bwry_4", orientation: "landscape")
            model.snapshot = CompanionSnapshot(activeInstance: instance, capabilities: nil, displays: [
                DisplaySummary(id: "picpak-f85b1ba1b2c3", name: "Kitchen", kind: "picpak_4_2", iconName: "display",
                    panel: panel, freshness: .stale),
                DisplaySummary(id: "living-room", name: "Living Room", kind: "test_panel", iconName: "display",
                    panel: panel, freshness: .stale)
            ], dashboards: [], jobs: [])
        }
        if ProcessInfo.processInfo.environment["TESSERAE_UI_TEST_SHARE_ASPECT_SWITCH"] == "1",
           let snapshot = model.snapshot {
            let portrait = DisplaySummary(id: "portrait", name: "Portrait", kind: "test_panel", iconName: "display",
                panel: PanelProfile(width: 1200, height: 1600, gamut: "spectra_6", orientation: "portrait"), freshness: .stale)
            let landscape = DisplaySummary(id: "landscape", name: "Landscape", kind: "test_panel", iconName: "display",
                panel: PanelProfile(width: 1872, height: 1404, gamut: "gray_16", orientation: "landscape"), freshness: .stale)
            model.snapshot = CompanionSnapshot(activeInstance: snapshot.activeInstance, capabilities: nil,
                displays: snapshot.displays + [portrait, landscape], dashboards: [], jobs: [])
        }
        if let snapshot = model.snapshot, let orderPreferences {
            orderPreferences.save(snapshot.displays.reversed().map(\.id), for: snapshot.activeInstance.storageID)
        }
        model.bluetoothSession = BluetoothShareSession(nearby: nearby)
        model.bluetoothSession?.start()
        model.applyMediaFrame()
        return model
    }
}

/// Hosts the production share composer, so fixture tests exercise its actual selection and send actions.
struct ShareComposerTestView: View {
    @StateObject private var model: ShareComposerModel
    init(image: UIImage, imageData: Data, mediaFrames: MediaFrameSession,
         onBusyChange: @escaping (Bool) -> Void, onSent: @escaping () -> Void) {
        _model = StateObject(wrappedValue: .fixture(image: image, data: imageData, mediaFrames: mediaFrames,
            onBusy: onBusyChange, onSent: onSent))
    }
    var body: some View { ShareComposerView(model: model) }
}
#endif

private struct ImageSubmissionOutcome {
    let jobs: [PushJob]
    let firstError: (any Error)?
}

private struct ShareComposerView: View {
    @ObservedObject var model: ShareComposerModel
    @State private var previewHeight: CGFloat = 276
    @State private var showsMediaPicker = false
    @State private var livePhotosOnly = false
    @State private var mediaSelection: MediaPickerSelection?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var hapticEvent = TesseraeHapticEvent()
    @Environment(\.scenePhase) private var scenePhase

    private var page: some View {
        // Toolbar builders may otherwise keep the pre-authentication value
        // until an unrelated Published field, such as Fit, changes.
        let canSubmit = !model.isBusy && !model.mediaFrames.isBusy && model.canSend
        return NavigationStack {
            Group {
                switch model.phase {
                case .loading:
                    ProgressView("Loading shared item…")
                case .failed where model.contentKind == nil:
                    ContentUnavailableView(
                        model.invalidInput ? "Cannot Share This Item" : "Open Tesserae Companion",
                        systemImage: "iphone.and.arrow.forward",
                        description: Text(
                            model.errorMessage
                                ?? String(localized: "Pair the app before sharing an item.")
                        )
                    )
                default:
                    if model.hasCloudOutcome { cloudOutcome } else { composer }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .tesseraeScreenBackground()
            .navigationTitle("Send to Tesserae")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(
                TesseraeTheme.background,
                for: .navigationBar
            )
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                if model.phase == .failed && model.contentKind == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", systemImage: "checkmark") { model.complete() }
                            .labelStyle(.iconOnly)
                    }
                } else if model.hasCloudOutcome {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", systemImage: "checkmark") { model.complete() }.labelStyle(.iconOnly)
                            .accessibilityIdentifier("share-cloud-done")
                    }
                } else if model.phase == .succeeded {
                    ToolbarItem(placement: .confirmationAction) {
                        Image(systemName: "checkmark")
                            .foregroundStyle(TesseraeTheme.success)
                            .accessibilityLabel("Sent")
                    }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", systemImage: "xmark") { model.cancel() }
                            .labelStyle(.iconOnly)
                            .disabled(model.isBusy)
                            .accessibilityIdentifier("share-cancel")
                    }
                    if model.contentKind != nil {
                        ToolbarItem(placement: .confirmationAction) {
                            sendToolbarButton(isEnabled: canSubmit)
                        }
                    }
                }
            }
        }
    }

    private var styledPage: some View {
        page
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            previewHeight = composerCanvasHeight(in: size)
        }
        .tint(TesseraeTheme.accent)
        .interactiveDismissDisabled(model.isBusy)
        .tesseraeHapticFeedback(trigger: hapticEvent)
    }

    private var lifecyclePage: some View {
        styledPage
        .onDisappear {
            guard !showsMediaPicker else { return }
            model.mediaFrames.cancelWork()
            model.bluetoothSession?.stop()
        }
        .onChange(of: scenePhase) { _, phase in
            model.bluetoothSession?.nearby.updateApplicationActivity(phase == .active)
        }
        .onChange(of: model.sendTargets) { _, _ in model.reconcileBluetoothSelection() }
    }

    private var bluetoothPage: some View {
        lifecyclePage
        .onChange(of: model.bluetoothSession?.isBusy) { _, busy in model.setBluetoothBusy(busy == true) }
        .onChange(of: model.bluetoothSession?.failure) { _, _ in
            model.setBluetoothBusy(model.bluetoothSession?.isBusy == true)
        }
        .onChange(of: model.bluetoothSession?.nearby.photoState) { _, state in
            if state == .received, model.bluetoothTargetID != nil, model.phase == .submitting {
                model.bluetoothSent()
            }
        }
    }

    var body: some View {
        bluetoothPage
        .mediaLibraryPicker(isPresented: $showsMediaPicker, selection: $mediaSelection, livePhotosOnly: livePhotosOnly)
        .task(id: mediaSelection) {
            if let mediaSelection { await model.replaceSharedMedia(mediaSelection) }
        }
        .onChange(of: model.mediaFrames.outputRevision) { _, _ in model.applyMediaFrame() }
        .onAppear {
            model.mediaFrames.loadTimeline()
            model.bluetoothSession?.start()
        }
        .onChange(of: model.automaticFramingContext, initial: true) { _, context in
            model.updateAutomaticFraming(context)
        }
        .onChange(of: model.phase) { oldValue, newValue in
            guard oldValue == .submitting else { return }
            switch newValue {
            case .succeeded:
                hapticEvent.trigger(.success)
            case .failed:
                hapticEvent.trigger(.error)
            default:
                break
            }
        }
        .onChange(of: model.selectedDeviceIDs) {
            guard model.phase == .ready else { return }
            Task { await model.savePreferences() }
        }
        .onChange(of: model.fit) {
            guard model.phase == .ready else { return }
            Task { await model.savePreferences() }
        }
    }

    @ViewBuilder private var cloudOutcome: some View {
        if let result = model.cloudResult { CloudEntryOutcomeView(completion: result) }
    }

    private var composer: some View {
        AdaptiveComposerLayout {
            contentCard
        } controls: {
            displaysCard
                .disabled(model.framingSession.isFrozen || model.mediaFrames.isBusy)

            bluetoothStatus

            if let errorMessage = model.errorMessage, model.bluetoothTargetID == nil {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(TesseraeTheme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .tesseraeCard()
            }
        }
    }

    private func sendToolbarButton(isEnabled: Bool) -> some View {
        Button {
            guard !model.mediaFrames.isBusy, model.canSend || model.phase == .failed else { return }
            if model.bluetoothTargetID != nil {
                model.sendBluetooth()
                return
            }
            if model.contentKind == .image { model.framingSession.freeze() }
            let groups = outgoingImageTargetGroups
            Task {
                await model.send(imageTargetGroups: groups)
            }
        } label: {
            TesseraeSendActionLabel(
                title: model.phase == .failed ? "Retry" : "Send",
                isSending: model.isBusy
            )
        }
        .buttonStyle(TesseraeToolbarButtonStyle())
        .accessibilityIdentifier("share-send")
        .disabled(!isEnabled)
        .accessibilityLabel(
            model.isBusy
                ? "Sending"
                : model.phase == .failed ? "Retry" : "Send"
        )
    }

    @ViewBuilder private var bluetoothStatus: some View {
        if model.bluetoothTargetID != nil, let session = model.bluetoothSession {
            if let failure = session.failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(TesseraeTheme.danger).tesseraeCard()
                    .accessibilityIdentifier("share-bluetooth-error")
            } else if let message = session.nearby.bluetoothUnavailableMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(TesseraeTheme.warning).tesseraeCard()
            } else if session.isBusy {
                VStack(alignment: .leading, spacing: 10) {
                    if session.isPreparing {
                        ProgressView(session.nearby.usesChroma16 ? "Preparing Chroma 16…" : "Preparing photo…")
                    }
                    else {
                        ProgressView(value: session.nearby.photoProgress) {
                            Text(session.nearby.photoProgress >= 1 ? "Waiting for display confirmation…" : "Sending photo…")
                        }
                    }
                }
                .tesseraeCard()
            }
        }
    }

    @ViewBuilder
    private var contentCard: some View {
        switch model.contentKind {
        case .image:
            imageCard
        case .link:
            linkCard
        case nil:
            EmptyView()
        }
    }

    private var imageCard: some View {
        VStack(alignment: .leading, spacing: TesseraeComposerLayout.contentCardSpacing) {
            TesseraeComposerPreviewHeader(
                titleAccessibilityIdentifier: "share-preview-title",
                changePhotoAccessibilityIdentifier: "share-change-photo",
                isLoading: model.isPreparingMedia,
                onChoosePhoto: { livePhotosOnly = false; showsMediaPicker = true }
            )
            .disabled(model.isBusy)

            TesseraeComposerMediaPreview(
                session: model.mediaFrames,
                canvasHeight: previewHeight,
                isSending: model.framingSession.isFrozen || model.isPreparingMedia,
                onChooseLivePhoto: { livePhotosOnly = true; showsMediaPicker = true }
            ) {
                if let panel = model.previewPanel {
                    TesseraePanelImagePreview(
                        image: model.mediaFrames.scrubbingPreview ?? model.previewImage,
                        panel: panel,
                        contentInset: model.previewContentInset,
                        fit: model.fit,
                        maximumCanvasHeight: max(1, previewHeight - 2 * TesseraePanelImagePreview.canvasPadding),
                        emptyTitle: String(localized: "Loading shared image…"),
                        accessibilityIdentifier: "share-panel-preview",
                        imageAccessibilityIdentifier: "shared-image-preview",
                        framing: previewImageFramingBinding,
                        fitSelection: $model.fit,
                        availableFitModes: model.fitModes,
                        maximumFramingZoom: model.maximumFramingZoom,
                        prioritizesFramingGesture: true,
                        framingEditingEnabled: !model.framingSession.isFrozen && !model.mediaFrames.isBusy && !model.isPreparingMedia,
                        onAutoFrame: model.framingEditorIsActive ? { autoFrame() } : nil,
                        isAutoFraming: model.framingSession.isAnalyzing,
                        autoFramingFeedback: model.framingSession.feedback,
                        onFramingInteraction: { framingInteractionStarted() }
                    )
                    .accessibilityLabel("Display image preview")
                    .accessibilityValue(
                        previewAccessibilityValue(panel: panel)
                    )
                    .accessibilityHint(
                        model.framingEditorIsActive && !model.framingSession.isFrozen
                            ? "Drag to reposition the photo and pinch to zoom."
                            : ""
                    )
                } else {
                    if let image = model.mediaFrames.scrubbingPreview ?? model.previewImage {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: previewHeight)
                            .accessibilityLabel("Shared photo")
                            .accessibilityIdentifier("shared-image-preview")
                    }
                }
            } targets: {
                previewTargetPicker
            }
        }
        .tesseraeCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("share-preview-card")
    }

    private var linkCard: some View {
        VStack(
            alignment: .leading,
            spacing: TesseraeComposerLayout.contentCardSpacing
        ) {
            Text("Link")
                .font(.headline)

            if let url = model.sharedURL {
                Label {
                    Text(url.absoluteString)
                        .lineLimit(3)
                        .textSelection(.enabled)
                } icon: {
                    Image(systemName: "link")
                }
                .font(.subheadline)
            }

            if model.supportedLinkKinds.count > 1 {
                Picker("Link Action", selection: $model.linkKind) {
                    ForEach(model.supportedLinkKinds, id: \.self) { kind in
                        Text(linkKindName(kind)).tag(kind)
                    }
                }
                .tesseraeAdaptivePickerStyle()
            } else if let kind = model.supportedLinkKinds.first {
                Label(
                    linkKindName(kind),
                    systemImage: kind == .webpage
                        ? "safari"
                        : "photo.badge.arrow.down"
                )
                .font(.subheadline.weight(.semibold))
            }

            Text(linkKindHelp(model.linkKind))
                .font(.footnote)
                .foregroundStyle(.secondary)

            Text(
                "No Safari cookies or browsing session are shared. Private and local addresses are blocked."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .tesseraeCard()
    }

    private var displaysCard: some View {
        VStack(
            alignment: .leading,
            spacing: TesseraeComposerLayout.selectionCardSpacing
        ) {
            Text("Displays")
                .font(.headline)
            if let account = model.cloudLabel { Text(account).font(.footnote).foregroundStyle(.secondary) }
            VStack(spacing: 0) {
                ForEach(model.sendTargets) { target in
                    let panel = model.bluetoothSession?.panel(for: target) ?? target.panel
                    Button {
                        model.select(target)
                        hapticEvent.trigger(.selection)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            TesseraeDisplaySelectionRow(
                                name: target.name,
                                resolution: panel.map { "\($0.width)×\($0.height)" } ?? "—",
                                isSelected: target.isBluetooth ? model.bluetoothTargetID == target.id
                                    : model.selectedDeviceIDs.contains(target.resourceID),
                                transport: target.isBluetooth ? String(localized: "Bluetooth") : nil,
                                isAvailable: model.canSelect(target)
                            )
                            if let reason = target.unavailableReason {
                                Text(reason).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(!model.canSelect(target))
                    .accessibilityIdentifier("share-display-\(target.id)")
                }
            }
            if let session = model.bluetoothSession, model.sendTargets.isEmpty {
                if let message = session.nearby.bluetoothUnavailableMessage {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                } else if session.devices.isEmpty && session.selectedDevice == nil {
                    ProgressView().accessibilityLabel("Looking for nearby displays…")
                }
            }
        }
        .tesseraeCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("share-displays-card")
    }

    @ViewBuilder
    private var previewTargetPicker: some View {
        if model.previewTargets.count > 1 {
            Menu {
                ForEach(model.previewTargets) { display in
                    Button {
                        model.previewDeviceID = display.resourceID
                    } label: {
                        Label(
                            "\(display.name) · \(display.panel.map { PanelAspectRatio(panel: $0).displayName } ?? "—")",
                            systemImage: model.previewTarget?.id == display.id
                                ? "checkmark.circle.fill"
                                : "circle"
                        )
                    }
                    .accessibilityIdentifier("share-preview-display-\(display.resourceID)")
                }
            } label: {
                previewTargetLabel(showsChevron: true)
            }
            .menuIndicator(.hidden)
            .accessibilityIdentifier("share-preview-display-picker")
        } else {
            previewTargetLabel(showsChevron: false)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(previewTargetSummary)
                .accessibilityIdentifier("share-preview-display-picker")
        }
    }

    private func previewTargetLabel(showsChevron: Bool) -> some View {
        HStack(spacing: 5) {
            if !dynamicTypeSize.isAccessibilitySize {
                Image(
                    systemName: model.previewPanel == nil
                        ? "rectangle.slash"
                        : "rectangle.on.rectangle"
                )
                .accessibilityHidden(true)
            }
            Text(previewTargetSummary)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
            }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(TesseraeTheme.accent)
        .padding(.horizontal, 2)
        .padding(.vertical, 7)
        .frame(
            maxWidth: .infinity,
            minHeight: 44,
            alignment: .center
        )
        .contentShape(Rectangle())
        .layoutPriority(1)
    }

    private var previewTargetSummary: String {
        guard let panel = model.previewPanel, let name = model.previewName else {
            return model.previewName ?? String(localized: "None selected")
        }
        let aspect = PanelAspectRatio(panel: panel).displayName
        return "\(name) · \(panel.width) × \(panel.height) · \(aspect)"
    }


    private func previewAccessibilityValue(panel: PanelProfile) -> String {
        if model.framingEditorIsActive {
            return "fill, \(panel.width) by \(panel.height), \(previewImageFraming.zoom.formatted(.number.precision(.fractionLength(1...2)))) times zoom"
        }
        return "\(model.fit.rawValue), \(panel.width) by \(panel.height)"
    }

    private var previewAspectRatio: PanelAspectRatio? {
        model.previewAspect
    }

    private var previewImageFraming: ImageFraming {
        guard let previewAspectRatio else { return .centeredFill }
        return model.framingSession.framing(for: previewAspectRatio)
    }

    private var previewImageFramingBinding: Binding<ImageFraming>? {
        guard model.framingEditorIsActive, let previewAspectRatio else {
            return nil
        }
        return Binding(
            get: {
                model.framingSession.framing(for: previewAspectRatio)
            },
            set: { framing in
                model.framingSession.setFraming(framing, for: previewAspectRatio)
            }
        )
    }

    private var outgoingImageTargetGroups: [ImageSendTargetGroup] {
        imageSendTargetGroups(
            displays: model.displays,
            selectedDeviceIDs: model.selectedDeviceIDs,
            framingsByAspect: model.framingSession.framings,
            separatesByAspect: model.framingEditorIsActive,
            maximumZoom: model.maximumFramingZoom
        )
    }

    private func autoFrame() {
        guard let previewAspectRatio else { return }
        model.autoFrame(aspect: previewAspectRatio)
    }

    private func framingInteractionStarted() {
        guard let previewAspectRatio else { return }
        model.framingSession.userDidInteract(with: previewAspectRatio)
    }

    private func linkKindName(_ kind: LinkPushKind) -> String {
        switch kind {
        case .imageURL:
            String(localized: "Image URL")
        case .webpage:
            String(localized: "Webpage Snapshot")
        }
    }

    private func linkKindHelp(_ kind: LinkPushKind) -> String {
        switch kind {
        case .imageURL:
            String(
                localized: "Fetch the link as an image, then apply the selected layout."
            )
        case .webpage:
            String(
                localized: "Render a desktop-width webpage snapshot, then apply the selected layout."
            )
        }
    }
}

private enum ShareComposerError: Error, LocalizedError {
    case cancelled
    case imageDimensionsTooLarge(Int)
    case imageTooLarge(Int)
    case invalidURL
    case linkUnsupported
    case noDisplays
    case noImage
    case noSharedItem
    case notPaired
    case unsupportedImageType(String)

    var errorDescription: String? {
        switch self {
        case .cancelled:
            String(localized: "Sharing was cancelled.")
        case let .imageDimensionsTooLarge(maxEdge):
            String(
                localized: "This image exceeds the server limit of \(maxEdge) pixels on its longest edge."
            )
        case let .imageTooLarge(bytes):
            String(
                localized: "This image exceeds the server upload limit of \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))."
            )
        case .invalidURL:
            String(
                localized: "The shared link is not a valid HTTP or HTTPS URL."
            )
        case .linkUnsupported:
            String(
                localized: "This Tesserae server does not support sharing links from iOS."
            )
        case .noDisplays:
            String(
                localized: "No Tesserae displays are available. Refresh the main app first."
            )
        case .noImage:
            String(
                localized: "The shared item does not contain one readable still image."
            )
        case .noSharedItem:
            String(
                localized: "The shared item does not contain one readable image or web link."
            )
        case .notPaired:
            String(
                localized: "Pair Tesserae Companion with a server before using the Share Sheet."
            )
        case let .unsupportedImageType(type):
            String(
                localized: "The Tesserae server does not accept \(type) images."
            )
        }
    }
}

private enum ShareCloudError: LocalizedError {
    case unsupportedLink, multipleItems
    var errorDescription: String? {
        switch self {
        case .unsupportedLink: String(localized: "Cloud sharing supports one photo or a selected video frame. Links cannot be sent to Cloud.")
        case .multipleItems: String(localized: "Share one photo or video at a time. No items were sent.")
        }
    }
}
