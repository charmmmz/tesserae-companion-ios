import SwiftUI
import TesseraeKit

func cloudNavigationTitle(_ title: String) -> String {
    title + " ☁︎"
}

func cloudWorkspaceLabel(_ tenant: String?) -> String {
    tenant.map { String(localized: "Tesserae Cloud, \($0)") } ?? String(localized: "Tesserae Cloud")
}

struct CloudResourceList: View {
    let model: CloudBrowseModel
    let isDevice: Bool
    @Binding var dashboardRoute: DashboardSettingsRoute?
    @State private var previewTransition = PreviewTransition()
    let isActive: Bool
    let showResult: (UUID) -> Void
    let onDashboardAccepted: (UUID, CloudPresentationContext, Set<String>) -> Void
    @Environment(ConnectionHost.self) private var host
    @Environment(NearbyDeviceManager.self) private var nearby
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedDisplay: DisplaySelection?
    @State private var draggedDisplayID: String?
    @State private var preferredColumn: NavigationSplitViewColumn = .sidebar
    @State private var connectionsPresented = false
    @State private var pushTarget: CloudDashboardPushTarget?
    @AppStorage("dashboardLayoutMode") private var layoutMode = DashboardLayoutMode.cards
    @State private var query = ""

    private var icon: String { isDevice ? "display" : "rectangle.stack" }
    private var ids: [String] { isDevice ? model.devices.map(\.id) : model.pages.map(\.id) }
    private var canPushDashboard: Bool {
        host.cloud === model && host.canUseCloudSubmissions && !model.devices.isEmpty
            && model.snapshot?.account.auth.scopes.contains(CloudTokenResponse.dashboardPushScope) == true
    }

    var body: some View {
        Group {
            if isDevice {
                displayNavigation
            } else {
                dashboardNavigation
            }
        }
        .onChange(of: ids) { _, ids in
            if let dashboardRoute, !ids.contains(dashboardRoute.dashboardID) {
                self.dashboardRoute = nil
            }
            if let selectedDisplay, !ids.contains(selectedDisplay.id) {
                self.selectedDisplay = nil
                preferredColumn = .sidebar
            }
        }
        .sheet(isPresented: $connectionsPresented) { OnboardingView(isChoosingServer: true) }
        .sheet(item: $pushTarget) { target in
            CloudDashboardPushSheet(model: model, target: target) { id, selectedIDs in
                pushTarget = nil
                onDashboardAccepted(id, target.context, selectedIDs)
            }
        }
    }

    private var pollsDisplays: Bool {
        isActive && scenePhase == .active && draggedDisplayID == nil && !connectionsPresented
            && host.cloud === model && !host.isSwitching && !host.isSigningIn
            && model.snapshot != nil && !model.needsSignIn && !model.isRestricted
    }

    private var displayNavigation: some View {
        NavigationSplitView(preferredCompactColumn: $preferredColumn) {
            VStack(spacing: 0) { browseContent }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text(cloudWorkspaceLabel(model.snapshot?.account.tenant.name)))
                .accessibilityIdentifier("cloud-current-tenant")
                .navigationTitle(cloudNavigationTitle(String(localized: "Displays")))
                .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 440)
                .toolbar {
                    TesseraeRootToolbar(showsGlobalActions: horizontalSizeClass == .compact || selectedDisplay == nil) {
                        EmptyView()
                    }
                }
        } detail: {
            NavigationStack {
                if let selectedDisplay {
                    CloudResourceDetail(model: model, id: selectedDisplay.id, isDevice: true, isActive: isActive,
                        showResult: showResult, pushDashboard: nil)
                        .id(selectedDisplay.id)
                } else {
                    ContentUnavailableView("Select an Item", systemImage: icon)
                        .tesseraeScreenBackground()
                }
            }
            .previewNavigationTransition(
                sourceID: horizontalSizeClass == .compact ? selectedDisplay?.previewSourceID : nil,
                in: previewTransition
            )
        }
        .navigationSplitViewStyle(.balanced)
        .task(id: pollsDisplays) {
            guard pollsDisplays else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                guard pollsDisplays else { return }
                if !model.isServerOffline { await model.refreshDisplayStatus() }
            }
        }
    }

    private var dashboardNavigation: some View {
        DashboardBrowseNavigation(
            query: $query, selection: $dashboardRoute, layout: $layoutMode,
            isActive: isActive, isPushPresented: pushTarget != nil, showsCloudBadge: true
        ) {
            browseContent
        } detail: { route in
            CloudResourceDetail(
                model: model, id: route.dashboardID, isDevice: false, isActive: isActive, showResult: showResult,
                pushDashboard: canPushDashboard ? { page in beginPush(page) } : nil
            )
            .id(route.dashboardID)
            .previewNavigationTransition(sourceID: route.source, in: previewTransition)
        }
    }

    private var browseContent: some View {
        Group {
            if isDevice {
                ReorderableDisplayList(
                    displays: model.sortedDisplays, name: { $0.name }, move: model.moveDisplay,
                    draggedDisplayID: $draggedDisplayID
                ) {
                    if let problem = model.problem, !model.isServerOffline { readProblem(problem) }
                    if ids.isEmpty { emptyState }
                } row: { device, lifted in
                    displayRow(device, lifted: lifted)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let problem = model.problem, !model.isServerOffline { readProblem(problem) }
                        if ids.isEmpty { emptyState } else { dashboards }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .scrollBounceBehavior(.always)
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("cloud-resource-list")
        .refreshable { await model.refresh() }
        .accessibilityAction(named: Text("Refresh List")) { Task { await model.refresh() } }
        .tesseraeScreenBackground()
        .tesseraeMessageCenter()
    }

    private func beginPush(_ page: CloudPage, scope: DashboardBrowseScope? = nil) {
        guard canPushDashboard, let context = host.cloudPresentationContext else { return }
        let assigned = model.assignedDisplayIDs(for: page)
        let initialIDs: Set<String>
        if case let .display(display) = scope {
            initialIDs = [display.id]
        } else if scope == nil, let preferredID = page.deviceID {
            initialIDs = assigned.union([preferredID])
        } else {
            initialIDs = assigned
        }
        pushTarget = .init(page: page, context: context, scope: scope, deviceIDs: initialIDs)
    }

    private func displayRow(_ device: CloudDevice, lifted: Bool) -> some View {
        let local = nearby.displayRecords.presentation(for: device, connectionID: model.fence.connectionID)
        let freshness = device.freshness(at: .now)
        return Button {
            openDisplay(device)
        } label: {
            CloudDisplayCard(model: model, device: device, local: local, freshness: freshness,
                loadsPreview: !lifted && loadsPreviews, previewTransition: lifted ? nil : previewTransition)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("cloud-device-\(device.id)")
        .displayCardAccessibility(name: device.name, hardware: .init(kind: device.kind),
            panel: device.panel.displayProfile, local: local, freshness: freshness)
    }

    private var loadsPreviews: Bool { isActive && (horizontalSizeClass != .compact || preferredColumn == .sidebar) }

    private var dashboards: some View {
        let pages = model.sortedDashboards
        let displays = model.sortedDisplays
        let sections = DashboardBrowseSection.sections(
            items: pages,
            displays: displays.map {
                DashboardBrowseDisplay(id: $0.id, name: $0.name, panel: $0.panel.displayProfile)
            },
            search: query,
            name: { $0.name },
            assign: { model.assignedDisplayIDs(for: $0) }
        )
        return DashboardBrowseGrid(
            sections: sections, orderedIDs: pages.map(\.id), query: query, layout: layoutMode,
            collapsedSections: model.collapsedDashboardSectionIDs,
            sectionIdentifier: { "cloud-dashboard-section-\($0)" },
            setCollapsed: { model.setDashboardSectionCollapsed($0, isCollapsed: $1) },
            move: { model.moveDashboard($0, to: $1) },
            name: { $0.name }
        ) { page in
            Image(systemName: cloudDashboardSymbol(page)).foregroundStyle(.white)
        } card: { page, context in
            let assigned = model.assignedDisplayIDs(for: page)
            let bound = displays.filter { assigned.contains($0.id) }
            let previewDevice = context.scope.pushTargets(bound, assignedIDs: assigned).first
            CloudDashboardCard(
                model: model, page: page, layout: layoutMode, context: context,
                targets: context.scope.targetDescription(bound.map(\.name)),
                previewPanel: previewDevice?.panel.displayProfile,
                loadsPreview: isActive && dashboardRoute == nil,
                previewTransition: previewTransition, open: { dashboardRoute = $0 },
                push: canPushDashboard ? { beginPush(page, scope: context.scope) } : nil
            )
        }
    }

    @ViewBuilder private var emptyState: some View {
        if model.isServerOffline {
            ContentUnavailableView("Server connection issue", systemImage: "icloud.slash")
        } else if model.isLoading {
            ProgressView("Loading Cloud…").frame(maxWidth: .infinity, minHeight: 150)
        } else if model.problem == nil {
            ContentUnavailableView {
                Label(isDevice ? String(localized: "No Cloud Displays") : String(localized: "No Cloud Dashboards"), systemImage: icon)
            } description: {
                Text(isDevice ? String(localized: "Set up a display in Tesserae Cloud, then refresh this list.")
                    : String(localized: "Create a dashboard in Tesserae Cloud to see it here."))
            } actions: {
                Link(isDevice ? String(localized: "Set Up in Cloud") : String(localized: "Open Tesserae Cloud"),
                    destination: isDevice ? AppConfiguration.cloudSetupURL(issuer: model.client.issuer)
                    : model.client.issuer.appending(path: "app/"))
                .accessibilityIdentifier("cloud-setup-link")
            }
        }
    }

    @ViewBuilder private func readProblem(_ problem: String) -> some View {
        if model.needsSignIn || model.isRestricted {
            // The workspace notice opens the connection chooser for both tabs.
            ContentUnavailableView {
                Label(problem, systemImage: "key.fill")
                    .font(.headline)
            }
            .accessibilityIdentifier("cloud-read-problem")
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Label(problem, systemImage: "exclamationmark.triangle")
                if let date = model.fetchedAt, model.snapshot != nil {
                    Text("Last updated: \(date.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button("Choose Connection", systemImage: "arrow.triangle.swap") { connectionsPresented = true }
                    .frame(minHeight: 44)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .tesseraeCard()
            .accessibilityIdentifier("cloud-read-problem")
        }
    }

    private func openDisplay(_ device: CloudDevice) {
        guard host.cloud === model, !model.needsSignIn, !model.isRestricted else { return }
        let local = nearby.displayRecords.presentation(for: device, connectionID: model.fence.connectionID)
        selectedDisplay = DisplaySelection(id: device.id, sizeClass: horizontalSizeClass,
            preview: local.preview?.data ?? model.deviceCardFrames[device.id])
        preferredColumn = .detail
    }
}

private struct CloudDisplayCard: View {
    let model: CloudBrowseModel
    let device: CloudDevice
    let local: DisplayBluetoothPresentation
    let freshness: DisplayFreshness
    let loadsPreview: Bool
    let previewTransition: PreviewTransition?

    var body: some View {
        let panel = device.panel.displayProfile
        DisplayCardLayout {
            DisplayCardDetails(name: device.name, hardware: DisplayHardwarePresentation(kind: device.kind), panel: panel, local: local,
                metricsIdentifier: "display-metrics-\(device.id)", fallbackIcon: panel.cardPreviewSymbol,
                freshness: freshness)
        } preview: { canvasSize in
            DisplayCardPreview(displayID: device.id, panel: panel, canvasSize: canvasSize, previewTransition: previewTransition,
                               previewData: local.preview?.data ?? model.deviceCardFrames[device.id]) {
                CloudDisplayCardPreview(model: model, id: device.id,
                    loadsPreview: loadsPreview && device.frame != nil, title: device.name,
                    symbol: panel.cardPreviewSymbol, detail: "\(panel.width) × \(panel.height)", localPreview: local.preview)
            }
        }
    }
}

private func cloudDashboardSymbol(_ page: CloudPage) -> String {
    page.kind == "album" ? "photo.on.rectangle" : "rectangle.grid.2x2"
}

private struct CloudDashboardCard: View {
    let model: CloudBrowseModel
    let page: CloudPage
    let layout: DashboardLayoutMode
    let context: DashboardBrowseRowContext
    let targets: String?
    let previewPanel: PanelProfile?
    let loadsPreview: Bool
    let previewTransition: PreviewTransition
    let open: (DashboardSettingsRoute) -> Void
    let push: (() -> Void)?

    private var thumbnailRequest: CloudBrowseModel.DashboardThumbnailRequest? {
        guard layout == .cards, loadsPreview, !model.needsSignIn, !model.isRestricted else { return nil }
        return .init(id: page.id, updatedAt: page.updatedAt, revision: model.dashboardThumbnailRevision)
    }

    var body: some View {
        let thumbnail = layout == .cards ? model.dashboardThumbnails[page.id] : nil
        let suffix = context.scope.id == "shared" ? context.occurrence.accessibilitySuffix : page.id
        DashboardBrowseCard(
            name: page.name, kind: page.kind.capitalized, targets: targets, layout: layout, context: context,
            identifiers: .init(
                title: "cloud-dashboard-title-\(suffix)", openSettings: "cloud-page-\(suffix)",
                openListRow: "cloud-page-\(suffix)", preview: "cloud-card-preview-\(suffix)",
                previewButton: "cloud-dashboard-preview-button-\(suffix)",
                expandedPreview: "cloud-dashboard-preview-expanded-\(suffix)"
            ),
            previewState: thumbnail.map { PreviewImageState(data: $0, eTag: nil, phase: .ready) },
            previewPanel: previewPanel, placeholderSymbol: cloudDashboardSymbol(page),
            cachesDecodedImage: false, previewTransition: previewTransition, previewDeviceID: nil, open: open
        ) {
            Image(systemName: cloudDashboardSymbol(page))
                .font(.system(size: 18))
                .foregroundStyle(TesseraeTheme.accent)
        } push: {
            if let push {
                DashboardBrowsePushButton(identifier: "cloud-dashboard-push-\(suffix)",
                    label: String(localized: "Push \(page.name)"), action: push)
            }
        }
        .task(id: thumbnailRequest) {
            guard let thumbnailRequest else { return }
            await model.loadDashboardThumbnail(thumbnailRequest)
        }
    }
}

private struct CloudDisplayCardPreview: View {
    let model: CloudBrowseModel
    let id: String
    let loadsPreview: Bool
    let title: String
    let symbol: String
    let detail: String?
    var localPreview: PreviewImageState?

    private var version: String? {
        guard localPreview == nil, loadsPreview, !model.needsSignIn, !model.isRestricted else { return nil }
        return model.previewVersion(id: id, isDevice: true)
    }

    var body: some View {
        PreviewArtwork(
            state: localPreview ?? model.deviceCardFrames[id].map {
                PreviewImageState(data: $0, eTag: nil, phase: .ready)
            },
            placeholderSystemName: symbol,
            placeholderLabel: String(localized: "Preview unavailable for \(title)"),
            imageLabel: String(localized: "Preview for \(title)"),
            accessibilityIdentifier: "cloud-card-preview-\(id)",
            placeholderDetail: detail,
            cachesDecodedImage: false
        )
        .accessibilityHidden(true)
        .task(id: version) {
            guard let version else { return }
            _ = await model.loadDisplayCardFrame(id: id, version: version)
        }
    }
}

private struct CloudResourceDetail: View {
    let model: CloudBrowseModel
    let id: String
    let isDevice: Bool
    let isActive: Bool
    let showResult: (UUID) -> Void
    let pushDashboard: ((CloudPage) -> Void)?
    @Environment(ConnectionHost.self) private var host
    @Environment(NearbyDeviceManager.self) private var nearby
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var refreshDecision = UUID()
    @State private var refreshObservation: UUID?
    @State private var refreshTask: Task<Void, Never>?
    @State private var refreshFeedback: RefreshFeedback?
    @State private var retriedAfterRateLimit = false
    @State private var upcoming: CloudDisplayUpcoming?
    @State private var stagedPreview: Data?
    @State private var upcomingError: String?
    @State private var upcomingReload = 0

    private enum RefreshFeedback: Equatable {
        case ready, attention(UUID), failed(String)
    }

    private struct UpcomingLoad: Equatable {
        let pageID: String?
        let lineupID: String?
        let pausedAt: Date?
        let lastSeenAt: Date?
        let previewVersion: String?
        let reload: Int
    }

    private var key: String { CloudBrowseModel.key(id, isDevice) }
    private var previewState: CloudBrowseModel.Preview? { model.previews[key] }
    private var previewRetryDate: Date? {
        guard case .rateLimited(let until) = previewState else { return nil }
        return until
    }
    private var device: CloudDevice? { isDevice ? model.devices.first { $0.id == id } : nil }
    private var bluetooth: DisplayBluetoothPresentation? {
        device.map { nearby.displayRecords.presentation(for: $0, connectionID: model.fence.connectionID) }
    }
    private var page: CloudPage? { isDevice ? nil : model.pages.first { $0.id == id } }
    private var name: String { device?.name ?? page?.name ?? String(localized: "Preview") }
    private var exists: Bool { device != nil || page != nil }
    private var canRefresh: Bool {
        device?.pageID != nil && model.snapshot?.account.auth.scopes.contains("app:refresh") == true
    }
    private var upcomingLoad: UpcomingLoad? {
        guard isActive, scenePhase == .active, host.cloud === model, model.verifiedDetails.contains(key),
              let device, bluetooth?.isBluetooth != true else { return nil }
        return UpcomingLoad(pageID: device.pageID, lineupID: device.lineupID, pausedAt: device.pausedAt,
            lastSeenAt: device.lastSeenAt, previewVersion: model.previewVersion(id: id, isDevice: true), reload: upcomingReload)
    }

    var body: some View {
        Group {
            if isDevice {
                displayContent
            } else {
                dashboardContent
            }
        }
        .scrollBounceBehavior(.always)
        .accessibilityIdentifier("cloud-resource-detail")
        .refreshable { await reloadPreview() }
        .accessibilityAction(named: Text("Reload Preview")) { Task { await reloadPreview() } }
        .navigationTitle(cloudNavigationTitle(name))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            TesseraeRootToolbar(showsGlobalActions: isDevice || horizontalSizeClass != .compact) {
                if let page, model.verifiedDetails.contains(key), let url = cloudDashboardURL(page, issuer: model.client.issuer) {
                    Link(destination: url) {
                        Label("Open in Cloud", systemImage: "safari")
                    }
                    .accessibilityIdentifier("cloud-dashboard-web")
                }
            }
        }
        .tesseraeMessageCenter()
        .task(id: model.previewVersion(id: id, isDevice: isDevice)) {
            await model.openDetail(id: id, isDevice: isDevice)
        }
        .task(id: upcomingLoad) {
            guard let load = upcomingLoad else { return }
            await loadUpcoming(load)
            guard upcomingLoad == load, let delay = upcoming?.estimatedSwitchAt?.timeIntervalSinceNow, delay > 1 else { return }
            do {
                try await Task.sleep(for: .seconds(delay + 1))
                await loadUpcoming(load)
            } catch {}
        }
        .task(id: previewRetryDate) {
            guard let date = previewRetryDate, !retriedAfterRateLimit else { return }
            do {
                while date > .now {
                    try await Task.sleep(for: .seconds(min(date.timeIntervalSinceNow, 60)))
                }
                try Task.checkCancellation()
            } catch { return }
            guard exists, previewRetryDate == date else { return }
            retriedAfterRateLimit = true
            await reloadPreview()
        }
        .task(id: refreshFeedback) {
            guard refreshFeedback == .ready else { return }
            do { try await Task.sleep(for: .seconds(4)) }
            catch { return }
            if refreshFeedback == .ready { refreshFeedback = nil }
        }
        .onDisappear {
            refreshTask?.cancel()
            refreshTask = nil
            refreshObservation = nil
            retriedAfterRateLimit = false
            model.closeDetail(id: id, isDevice: isDevice)
        }
    }

    private var displayContent: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let device, let bluetooth, model.verifiedDetails.contains(key) {
                    displayPreviewCard(device)
                    if !bluetooth.isBluetooth { nextInLine }
                    DisplayConnectionPowerCard(deviceID: device.id, panel: device.panel.displayProfile,
                        bluetooth: bluetooth, freshness: device.freshness(at: .now),
                        lastSeenAt: device.lastSeenAt,
                        signal: device.rssi.map { "\($0.formatted(.number.precision(.fractionLength(0)))) dBm" })
                    DisplayDeviceDetails(deviceID: device.id, kind: device.kind,
                        panel: device.panel.displayProfile, firmwareVersion: bluetooth.firmwareVersion)
                } else if let device, isCheckingPreview {
                    // Reserve geometry only. A list thumbnail never becomes a verified detail frame.
                    DisplayPreviewCard {
                        Label(previewTitleText, systemImage: "display").font(.headline)
                            .frame(minHeight: 40)
                        Color.clear.aspectRatio(panelAspectRatio(device), contentMode: .fit)
                            .frame(maxHeight: 380)
                            .overlay { detailStatus }
                            .previewDestination()
                    }
                } else {
                    detailStatus
                }
            }
            .frame(maxWidth: 820)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .tesseraeAvoidFloatingSend()
        .tesseraeScreenBackground()
    }

    private var dashboardContent: some View {
        DashboardDetailForm {
            if let page, model.verifiedDetails.contains(key) {
                TesseraeSettingsSection {
                    DashboardDetailPreview {
                        preview
                    } action: {
                        if let pushDashboard {
                            DashboardDetailPushButton(identifier: "cloud-dashboard-detail-push") {
                                pushDashboard(page)
                            }
                        }
                    }
                }
                dashboardDetails(page)
            } else if isCheckingPreview {
                TesseraeSettingsSection {
                    DashboardDetailPreview { detailStatus } action: { EmptyView() }
                }
            } else {
                TesseraeSettingsSection { detailStatus }
            }
        }
    }

    private var isCheckingPreview: Bool {
        exists && !model.isRestricted && !model.needsSignIn && (previewState == nil || previewState == .loading)
    }

    @ViewBuilder private var detailStatus: some View {
        if exists, case .rateLimited(let until) = previewState {
            rateLimitedPreview(until: until)
        } else if isCheckingPreview {
            ProgressView("Loading Preview…").frame(maxWidth: .infinity, minHeight: 180)
        } else {
            ContentUnavailableView("Item Unavailable", systemImage: "rectangle.slash",
                description: Text(model.connectionProblem ?? String(localized: "This item is no longer available.")))
        }
    }

    private func displayPreviewCard(_ device: CloudDevice) -> some View {
        DisplayPreviewCard {
            if let stagedPreview, upcoming?.preview != nil,
               bluetooth?.isBluetooth != true, bluetooth?.usesLocalPreview != true {
                DisplayScreenCarousel(displayID: id, currentTitle: previewTitleText,
                    panelAspectRatio: panelAspectRatio(device), hasNext: true, nextRenderedAt: nil) {
                    displayPreviewHeader
                } current: {
                    preview.previewDestination()
                } next: {
                    PreviewArtwork(state: PreviewImageState(data: stagedPreview, eTag: nil, phase: .ready),
                        placeholderSystemName: "display", placeholderLabel: String(localized: "Preview Unavailable"),
                        imageLabel: String(localized: "Next device preview for \(device.name)"),
                        accessibilityIdentifier: "display-detail-pending-preview-\(id)", cachesDecodedImage: false)
                }
            } else {
                displayPreviewHeader
                if let localPreview = bluetooth?.preview {
                    PreviewArtwork(state: localPreview, placeholderSystemName: "display",
                        placeholderLabel: "Preview Unavailable", imageLabel: "Last Bluetooth Send",
                        accessibilityIdentifier: "cloud-bluetooth-preview", cachesDecodedImage: false)
                        .aspectRatio(panelAspectRatio(device), contentMode: .fit)
                        .frame(maxHeight: 380)
                        .previewDestination()
                } else {
                    preview.previewDestination()
                }
            }
            refreshMessage
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func panelAspectRatio(_ device: CloudDevice) -> CGFloat {
        CGFloat(max(1, device.panel.width)) / CGFloat(max(1, device.panel.height))
    }

    private var previewTitleText: String {
        bluetooth?.usesLocalPreview == true ? String(localized: "Last Bluetooth Send") : String(localized: "Screen Preview")
    }

    private var displayPreviewHeader: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Label(previewTitleText, systemImage: "display").font(.headline)
                Spacer(minLength: 8)
                refreshButton
            }
            VStack(alignment: .leading, spacing: 0) {
                Label(previewTitleText, systemImage: "display").font(.headline)
                refreshButton
            }
        }
    }

    @ViewBuilder private var nextInLine: some View {
        if let upcoming {
            DisplayNextInLineCard(displayID: id) {
                DisplayNextUpdateContent(name: upcoming.dashboard.name, scheduledAt: upcoming.estimatedSwitchAt,
                    effect: .changeScreen, certainty: upcoming.estimatedSwitchAt == nil ? nil : .estimated)
            }
        } else if let upcomingError {
            DisplayNextInLineCard(displayID: id) {
                HStack(spacing: 12) {
                    Text(upcomingError).font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Button("Retry") { upcomingReload += 1 }
                        .frame(minHeight: 44)
                        .buttonStyle(.bordered)
                }
            }
        }
    }

    @ViewBuilder private var refreshButton: some View {
        if canRefresh {
            Button(action: refreshCurrentPage) {
                Group {
                    if refreshTask != nil {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .foregroundStyle(TesseraeTheme.accent)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(refreshTask != nil || !host.canUseCloudSubmissions)
            .accessibilityLabel(refreshTask == nil ? Text("Refresh") : Text("Refreshing…"))
            .accessibilityHint("Prepares a fresh image for the display’s current dashboard.")
            .accessibilityIdentifier("cloud-refresh-current")
        }
    }

    @ViewBuilder private var refreshMessage: some View {
        switch refreshFeedback {
        case .ready:
            Label("Ready for next wake", systemImage: "checkmark.circle")
                .font(.footnote).foregroundStyle(TesseraeTheme.success)
                .accessibilityIdentifier("cloud-refresh-ready")
        case .attention(let batchID):
            HStack {
                Label("Check this refresh", systemImage: "exclamationmark.circle")
                    .foregroundStyle(TesseraeTheme.warning)
                Spacer()
                Button("View") { showResult(batchID) }.frame(minHeight: 44)
            }
            .font(.subheadline)
        case .failed(let message):
            Text(message).font(.footnote).foregroundStyle(TesseraeTheme.danger)
        case nil:
            EmptyView()
        }
    }

    private func dashboardDetails(_ page: CloudPage) -> some View {
        let assigned = model.assignedDisplayIDs(for: page)
        let names = model.sortedDisplays.filter { assigned.contains($0.id) }.map(\.name)
        return TesseraeSettingsSection("General") {
            LabeledContent("Name", value: page.name)
            LabeledContent("Type", value: page.kind.capitalized)
            if !names.isEmpty {
                LabeledContent("Assigned to", value: names.formatted(.list(type: .and)))
            }
            LabeledContent("Updated", value: page.updatedAt.formatted())
        }
    }

    private func reloadPreview() async {
        await model.openDetail(id: id, isDevice: isDevice, reuseCached: false)
        if isDevice { upcomingReload += 1 }
    }

    private func loadUpcoming(_ load: UpcomingLoad) async {
        guard upcomingLoad == load, !Task.isCancelled else { return }
        let value: CloudDisplayUpcoming?
        do {
            value = try await model.client.deviceUpcoming(id: id)
        } catch CloudReadError.notFound {
            value = nil
        } catch {
            guard upcomingLoad == load, !Task.isCancelled else { return }
            upcoming = nil
            stagedPreview = nil
            upcomingError = CloudBrowseModel.message(error)
            reportUpcomingAuthorizationError(error)
            return
        }
        guard upcomingLoad == load, !Task.isCancelled else { return }
        let previousRevision = upcoming?.preview?.revision
        upcoming = value
        upcomingError = nil
        if previousRevision != value?.preview?.revision { stagedPreview = nil }
        guard let revision = value?.preview?.revision else { return }

        do {
            let data = try await model.client.nextDevicePreview(id: id, revision: revision)
            guard upcomingLoad == load, !Task.isCancelled else { return }
            stagedPreview = data.flatMap { UIImage(data: $0) == nil ? nil : $0 }
        } catch {
            guard upcomingLoad == load, !Task.isCancelled else { return }
            stagedPreview = nil
            reportUpcomingAuthorizationError(error)
        }
    }

    private func reportUpcomingAuthorizationError(_ error: Error) {
        switch error {
        case CloudReadError.unauthorized, CloudReadError.forbidden,
             ConnectionError.authorizationRequired, ConnectionError.accessRestricted,
             ConnectionError.signedOut, ConnectionError.rotationOutcomeUnknown, ConnectionError.sessionChanged:
            model.reportReadAuthorizationError(error)
        default: break
        }
    }

    private func rateLimitedPreview(until: Date?) -> some View {
        VStack(spacing: 12) {
            ContentUnavailableView {
                Label("Preview Temporarily Unavailable", systemImage: "clock")
                    .accessibilityIdentifier("cloud-preview-rate-limited")
            } description: {
                if let until {
                    Text("Try again at \(until.formatted(date: .omitted, time: .standard)).")
                } else {
                    Text("Cloud is busy. Wait before trying again.")
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { clock in
                Button("Reload Preview") { Task { await reloadPreview() } }
                    .frame(minHeight: 44)
                    .buttonStyle(.bordered)
                    .disabled(until.map { clock.date < $0 } ?? false)
                    .accessibilityIdentifier("cloud-reload-preview")
            }
        }
    }

    private func refreshCurrentPage() {
        guard refreshTask == nil, host.cloud === model, let context = host.cloudPresentationContext else { return }
        let observation = UUID()
        refreshObservation = observation
        refreshFeedback = nil
        refreshTask = Task {
            defer {
                if refreshObservation == observation {
                    refreshTask = nil
                    refreshObservation = nil
                }
            }
            do {
                let batchID = try await host.refreshCloudCurrentPage(id, decision: refreshDecision, context: context)
                try Task.checkCancellation()
                refreshDecision = UUID()
                let batch = try await host.waitForCloudResult(batchID, context: context)
                try Task.checkCancellation()
                host.withCurrentCloudPresentation(context) {
                    refreshFeedback = batch.results.first?.outcome.isCleanGenerated == true ? .ready : .attention(batchID)
                }
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                host.withCurrentCloudPresentation(context) { refreshFeedback = .failed(error.localizedDescription) }
            }
        }
    }

    @ViewBuilder private var preview: some View {
        switch previewState {
        case .image(let data):
            if let image = UIImage(data: data) {
                let artwork = Image(uiImage: image).resizable().interpolation(.none).scaledToFit()
                    .accessibilityLabel("Existing Cloud Preview")
                    .accessibilityIdentifier("cloud-preview-image")

                if isDevice {
                    artwork
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: 380)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                } else {
                    artwork
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(TesseraeTheme.surfaceInset, in: RoundedRectangle(cornerRadius: 9))
                }
            } else {
                ContentUnavailableView("Preview Unavailable", systemImage: "photo.badge.exclamationmark",
                    description: Text("This saved preview could not be opened."))
            }
        case .missing:
            ContentUnavailableView("No Preview Yet", systemImage: "photo",
                description: Text("A preview will appear when a saved image is available in Cloud."))
                .accessibilityIdentifier("cloud-no-preview")
        case .unavailable(let message):
            ContentUnavailableView("Preview Unavailable", systemImage: "wifi.exclamationmark", description: Text(message))
        case .rateLimited(let until):
            rateLimitedPreview(until: until)
        default:
            ProgressView("Loading Preview…").frame(maxWidth: .infinity, minHeight: 180)
        }
    }
}


private struct CloudDashboardPushTarget: Identifiable {
    let id = UUID()
    let page: CloudPage
    let context: CloudPresentationContext
    let scope: DashboardBrowseScope?
    let deviceIDs: Set<String>
}

private func cloudDashboardURL(_ page: CloudPage, issuer: URL) -> URL? {
    var url = URLComponents(url: issuer.appending(path: "app/"), resolvingAgainstBaseURL: false)
    let editor = page.kind == "ink" || page.kind == "album" ? page.kind : "editor"
    url?.fragment = "/\(editor)/\(page.id)"
    return url?.url
}

private struct CloudDashboardPushSheet: View {
    let model: CloudBrowseModel
    let target: CloudDashboardPushTarget
    let onAccepted: (UUID, Set<String>) -> Void
    @Environment(ConnectionHost.self) private var host
    @State private var selected: Set<String> = []
    @State private var decision = UUID()
    @State private var isSubmitting = false
    @State private var error: String?

    private var displays: [DashboardActionTarget] {
        let available = model.sortedDisplays.compactMap { device -> DashboardActionTarget? in
            guard device.panel.compositionGeometry != nil else { return nil }
            return .init(id: device.id, name: device.name, width: device.panel.width, height: device.panel.height)
        }
        guard let scope = target.scope else { return available }
        return scope.pushTargets(available, assignedIDs: model.assignedDisplayIDs(for: target.page), canAssign: true)
    }

    private var displayIDs: Set<String> { Set(displays.map(\.id)) }
    private var previewRequest: CloudBrowseModel.DashboardThumbnailRequest? {
        guard host.cloudPresentationContext == target.context, !model.needsSignIn, !model.isRestricted,
              let page = model.pages.first(where: { $0.id == target.page.id }) else { return nil }
        return .init(id: page.id, updatedAt: page.updatedAt, revision: model.dashboardThumbnailRevision)
    }

    var body: some View {
        let displays = displays
        let image = previewRequest.flatMap { model.dashboardThumbnails[$0.id] }.flatMap(UIImage.init(data:))
        DashboardActionPanel(
            title: String(localized: "Push Dashboard"),
            identifierPrefix: "cloud-dashboard",
            dashboardID: target.page.id,
            dashboardName: target.page.name,
            image: image,
            resolution: image?.cgImage.map { "\($0.width) × \($0.height)" },
            webURL: cloudDashboardURL(target.page, issuer: model.client.issuer),
            webLabel: String(localized: "Open in Cloud"),
            picker: target.scope?.showsTargetPicker == false ? nil : .init(
                title: String(localized: "Displays"), targets: displays,
                emptyTitle: String(localized: "No Available Displays"),
                emptyDescription: String(localized: "No displays can receive this Dashboard.")
            ),
            note: String(localized: "This assigns the Dashboard to the selected displays. They can collect the new frame on their next wake."),
            error: error,
            // Swift 6.1.2 crashes during IR generation if the setter is a direct method reference.
            selectedIDs: Binding(get: { selected }, set: { ids in select(ids) }),
            submitTitle: isSubmitting ? String(localized: "Sending…") : DashboardActionTarget.pushTitle(for: selected, in: displays),
            submitSymbol: "paperplane.fill",
            isSubmitting: isSubmitting,
            isSubmitDisabled: selected.isEmpty || host.cloudPresentationContext != target.context,
            submit: submit
        )
        .onAppear { selected = target.deviceIDs.intersection(displayIDs) }
        .onChange(of: displayIDs) { _, ids in select(selected.intersection(ids)) }
        .task(id: previewRequest) {
            guard let previewRequest else { return }
            await model.loadDashboardThumbnail(previewRequest)
        }
    }

    private func select(_ ids: Set<String>) {
        guard ids != selected else { return }
        selected = ids
        decision = UUID()
    }

    private func submit() {
        guard !isSubmitting, !selected.isEmpty, host.cloudPresentationContext == target.context else { return }
        isSubmitting = true
        error = nil
        let deviceIDs = selected
        let decision = decision
        Task {
            defer { isSubmitting = false }
            do {
                let id = try await host.pushCloudDashboard(pageID: target.page.id, deviceIDs: deviceIDs,
                    decision: decision, context: target.context)
                host.withCurrentCloudPresentation(target.context) { onAccepted(id, deviceIDs) }
            } catch {
                host.withCurrentCloudPresentation(target.context) { self.error = error.localizedDescription }
            }
        }
    }
}
