import SwiftUI
import TesseraeKit

struct CloudNavigationTitle: View {
    let title: String
    var compact = false
    var tenant: String? = nil

    var body: some View {
        let context = tenant.map { String(localized: "Tesserae Cloud, \($0)") } ?? String(localized: "Tesserae Cloud")
        HStack(spacing: compact ? 6 : 9) {
            Text(title)
                .font(compact ? .headline : .largeTitle.bold())
                .lineLimit(compact ? 1 : nil)
            Image(systemName: "cloud")
                .font(compact ? .subheadline : .title3)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(title), \(context)"))
        .accessibilityAddTraits(.isHeader)
    }
}

struct CloudResourceList: View {
    let model: CloudBrowseModel
    let isDevice: Bool
    let isActive: Bool
    let showResult: (UUID) -> Void
    let onDashboardAccepted: (UUID, CloudPresentationContext) -> Void
    @Environment(ConnectionHost.self) private var host
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedID: String?
    @State private var preferredColumn: NavigationSplitViewColumn = .sidebar
    @State private var connectionsPresented = false
    @State private var pushTarget: CloudDashboardPushTarget?
    @AppStorage("dashboardLayoutMode") private var layoutMode = DashboardLayoutMode.cards
    @State private var expandedDashboardID: DashboardOccurrenceID?
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    @State private var collapsedSections: Set<String> = ["other"]

    private var title: String { isDevice ? String(localized: "Displays") : String(localized: "Dashboards") }
    private var icon: String { isDevice ? "display" : "rectangle.stack" }
    private var ids: [String] { isDevice ? model.devices.map(\.id) : model.pages.map(\.id) }
    private var searchTerm: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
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
            if let selectedID, !ids.contains(selectedID) {
                self.selectedID = nil
                preferredColumn = .sidebar
            }
        }
        .onChange(of: isActive) { _, active in
            if !active { searchFocused = false }
        }
        .sheet(isPresented: $connectionsPresented) { OnboardingView(isChoosingServer: true) }
        .sheet(item: $pushTarget) { target in
            CloudDashboardPushSheet(model: model, target: target) { id in
                pushTarget = nil
                onDashboardAccepted(id, target.context)
            }
        }
    }

    private var displayNavigation: some View {
        NavigationSplitView(preferredCompactColumn: $preferredColumn) {
            browseContent
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    TesseraeRootToolbar(showsGlobalActions: horizontalSizeClass == .compact || selectedID == nil) {
                        EmptyView()
                    }
                }
        } detail: {
            NavigationStack {
                if let selectedID {
                    CloudResourceDetail(model: model, id: selectedID, isDevice: true, isActive: isActive,
                        showResult: showResult, pushDashboard: nil)
                        .id(selectedID)
                } else {
                    ContentUnavailableView("Select an Item", systemImage: icon)
                        .tesseraeScreenBackground()
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var dashboardNavigation: some View {
        NavigationStack {
            browseContent
                .navigationTitle("Dashboards")
                .navigationBarTitleDisplayMode(.inline)
                .dashboardBrowseSearch($query)
                .searchFocused($searchFocused)
                .onChange(of: query) { _, _ in expandedDashboardID = nil }
                .toolbar {
                    ToolbarItem(id: "cloud-dashboard-browse-title", placement: .principal) {
                        CloudNavigationTitle(title: title, compact: true, tenant: model.snapshot?.account.tenant.name)
                            .accessibilityIdentifier("cloud-current-tenant")
                    }
                    TesseraeRootToolbar {
                        DashboardLayoutToggle(mode: layoutMode) {
                            expandedDashboardID = nil
                            layoutMode = layoutMode == .cards ? .list : .cards
                        }
                    }
                }
                .navigationDestination(item: $selectedID) { id in
                    CloudResourceDetail(model: model, id: id, isDevice: false, isActive: isActive, showResult: showResult,
                        pushDashboard: canPushDashboard ? { page in beginPush(page) } : nil)
                        .id(id)
                }
        }
    }

    private var browseContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if isDevice {
                    CloudNavigationTitle(title: title, tenant: model.snapshot?.account.tenant.name)
                        .accessibilityIdentifier("cloud-current-tenant")
                }
                if let problem = model.problem { readProblem(problem) }
                if ids.isEmpty {
                    emptyState
                } else if isDevice {
                    displays
                } else {
                    dashboards
                }
            }
            .frame(maxWidth: 820, alignment: .leading)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.always)
        .scrollDismissesKeyboard(.interactively)
        .accessibilityIdentifier("cloud-resource-list")
        .refreshable { await model.refresh() }
        .accessibilityAction(named: Text("Refresh List")) { Task { await model.refresh() } }
        .tesseraeScreenBackground()
        .tesseraeMessageCenter()
    }

    private func beginPush(_ page: CloudPage, preferredDeviceID: String? = nil) {
        guard canPushDashboard, let context = host.cloudPresentationContext else { return }
        searchFocused = false
        let assigned = model.devices.filter { $0.pageID == page.id || $0.id == page.deviceID }.map(\.id)
        pushTarget = .init(page: page, context: context,
            deviceIDs: preferredDeviceID.map { Set([$0]) } ?? Set(assigned))
    }

    private var displays: some View {
        LazyVStack(spacing: 14) {
            ForEach(model.devices) { device in
                Button {
                    open(device.id)
                } label: {
                    CloudDisplayCard(model: model, device: device, loadsPreview: loadsPreviews)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("cloud-device-\(device.id)")
            }
        }
    }

    private var loadsPreviews: Bool { isActive && (horizontalSizeClass != .compact || preferredColumn == .sidebar) }

    private struct PageSection: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let pages: [CloudPage]
        var deviceID: String? = nil
    }

    private var sections: [PageSection] {
        let pages = model.pages.filter {
            searchTerm.isEmpty || $0.name.localizedStandardContains(searchTerm)
        }
        var result = model.devices.compactMap { device -> PageSection? in
            let matching = pages.filter { $0.id == device.pageID }
            guard !matching.isEmpty else { return nil }
            return PageSection(id: "display-\(device.id)", title: device.name,
                symbol: device.panel.height > device.panel.width ? "rectangle.portrait.inset.filled" : "display",
                pages: matching, deviceID: device.id)
        }
        let assigned = Set(model.devices.compactMap(\.pageID))
        let other = pages.filter { !assigned.contains($0.id) }
        if !other.isEmpty {
            result.append(PageSection(id: "other", title: String(localized: "Other Dashboards"),
                symbol: "square.grid.2x2", pages: other))
        }
        return result
    }

    private var dashboardColumns: [GridItem] {
        layoutMode.columns(horizontalSizeClass: horizontalSizeClass, dynamicTypeSize: dynamicTypeSize)
    }


    @ViewBuilder private var dashboards: some View {
        let sections = sections
        if sections.isEmpty {
            ContentUnavailableView.search(text: searchTerm)
        } else {
            LazyVGrid(columns: dashboardColumns, alignment: .leading, spacing: 10) {
                ForEach(sections) { section in
                    let collapsed = searchTerm.isEmpty && collapsedSections.contains(section.id)
                    Section {
                        if !collapsed {
                            ForEach(section.pages) { page in
                                let occurrenceID = DashboardOccurrenceID(sectionID: section.id, dashboardID: page.id)
                                CloudDashboardCard(model: model, page: page, layoutMode: layoutMode,
                                    loadsPreview: isActive && selectedID == nil,
                                    isExpanded: expandedDashboardID == occurrenceID,
                                    togglePreview: {
                                        withAnimation(.smooth(duration: 0.28)) {
                                            expandedDashboardID = expandedDashboardID == occurrenceID ? nil : occurrenceID
                                        }
                                    },
                                    open: { open(page.id) },
                                    push: canPushDashboard ? { beginPush(page, preferredDeviceID: section.deviceID) } : nil)
                            }
                        }
                    } header: {
                        DashboardSectionHeader(title: section.title, subtitle: nil, count: section.pages.count,
                            isCollapsed: collapsed, canCollapse: searchTerm.isEmpty, minimumHeight: 44, icon: Image(systemName: section.symbol)) {
                            if collapsed { collapsedSections.remove(section.id) }
                            else { collapsedSections.insert(section.id) }
                        }
                        .accessibilityIdentifier("cloud-dashboard-section-\(section.id)")
                    }
                }
            }
        }
    }

    @ViewBuilder private var emptyState: some View {
        if model.isLoading {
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

    private func readProblem(_ problem: String) -> some View {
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

    private func open(_ id: String) {
        searchFocused = false
        selectedID = id
        if isDevice { preferredColumn = .detail }
    }
}

private struct CloudDisplayCard: View {
    let model: CloudBrowseModel
    let device: CloudDevice
    let loadsPreview: Bool
    @Environment(NearbyDeviceManager.self) private var nearby

    var body: some View {
        let panel = device.panel.displayProfile
        let local = nearby.displayRecords.presentation(for: device, connectionID: model.fence.connectionID)
        DisplayCardLayout {
            DisplayCardDetails(name: device.name, hardware: DisplayHardwarePresentation(kind: device.kind), local: local,
                metricsIdentifier: "display-metrics-\(device.id)", fallbackIcon: panel.cardPreviewSymbol,
                lastSeenAt: local.lastSeenAt(fallback: device.lastSeenAt))
        } preview: { canvasSize in
            DisplayCardPreview(panel: panel, canvasSize: canvasSize) {
                CloudCardPreview(model: model, id: device.id, isDevice: true,
                    loadsPreview: loadsPreview && device.frame != nil, title: device.name,
                    symbol: panel.cardPreviewSymbol, detail: "\(panel.width) × \(panel.height)", localPreview: local.preview)
            }
        }
    }
}

private struct CloudDashboardCard: View {
    let model: CloudBrowseModel
    let page: CloudPage
    let layoutMode: DashboardLayoutMode
    let loadsPreview: Bool
    let isExpanded: Bool
    let togglePreview: () -> Void
    let open: () -> Void
    let push: (() -> Void)?
    @State private var artwork: (version: String, state: PreviewImageState, image: UIImage)?

    private var version: String? {
        guard layoutMode == .cards, loadsPreview, !model.needsSignIn, !model.isRestricted else { return nil }
        return model.previewVersion(id: page.id, isDevice: false)
    }

    var body: some View {
        let currentArtwork = version == artwork?.version ? artwork : nil
        VStack(alignment: .leading, spacing: isExpanded ? 14 : 0) {
            if layoutMode == .cards {
                DashboardCardRow {
                    icon
                } details: {
                    DashboardBrowseCardDetails(name: page.name, kind: page.kind.capitalized, targetDescription: nil,
                        titleID: "cloud-dashboard-title-\(page.id)", openID: "cloud-page-\(page.id)", open: open) {
                        if let push {
                            DashboardBrowsePushButton(identifier: "cloud-dashboard-push-\(page.id)",
                                label: String(localized: "Push \(page.name)"), action: push)
                        }
                    }
                } preview: {
                    DashboardBrowsePreviewButton(name: page.name, identifier: "cloud-dashboard-preview-button-\(page.id)",
                        canExpand: currentArtwork != nil, isExpanded: isExpanded, toggle: togglePreview) {
                        PreviewArtwork(state: currentArtwork?.state, placeholderSystemName: "rectangle.stack",
                            placeholderLabel: String(localized: "Dashboard preview placeholder"),
                            imageLabel: String(localized: "Preview for \(page.name)"),
                            accessibilityIdentifier: "cloud-card-preview-\(page.id)", cachesDecodedImage: false)
                            .frame(width: 112, height: 118)
                            .accessibilityHidden(true)
                    }
                }
                if let currentArtwork, isExpanded {
                    DashboardExpandedPreview(image: currentArtwork.image, name: page.name,
                        identifier: "cloud-dashboard-preview-expanded-\(page.id)")
                        .transition(.opacity)
                }
            } else {
                DashboardBrowseListRow(name: page.name, subtitle: page.kind.capitalized,
                    titleID: "cloud-dashboard-title-\(page.id)", openID: "cloud-page-\(page.id)") {
                    icon
                } open: {
                    open()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tesseraeCard()
        .task(id: version) {
            artwork = nil
            guard let version,
                  let preview = await model.cardPreview(id: page.id, isDevice: false, version: version),
                  !Task.isCancelled, self.version == version,
                  let image = UIImage(data: preview) else { return }
            artwork = (version, PreviewImageState(data: preview, eTag: nil, phase: .ready), image)
        }
        .onDisappear { artwork = nil }
    }

    private var icon: some View {
        Image(systemName: page.kind == "album" ? "photo.on.rectangle" : "rectangle.grid.2x2")
            .font(.system(size: 18))
            .foregroundStyle(TesseraeTheme.accent)
            .frame(width: 36, height: 36)
            .background(TesseraeTheme.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }
}

private struct CloudCardPreview: View {
    let model: CloudBrowseModel
    let id: String
    let isDevice: Bool
    let loadsPreview: Bool
    let title: String
    let symbol: String
    let detail: String?
    var localPreview: PreviewImageState?
    @State private var data: Data?
    @State private var loadedVersion: String?

    private var version: String? {
        guard localPreview == nil, loadsPreview, !model.needsSignIn, !model.isRestricted else { return nil }
        return model.previewVersion(id: id, isDevice: isDevice)
    }

    var body: some View {
        PreviewArtwork(
            state: localPreview ?? (version == loadedVersion ? data.map {
                PreviewImageState(data: $0, eTag: nil, phase: .ready)
            } : nil),
            placeholderSystemName: symbol,
            placeholderLabel: String(localized: "Preview unavailable for \(title)"),
            imageLabel: String(localized: "Preview for \(title)"),
            accessibilityIdentifier: "cloud-card-preview-\(id)",
            placeholderDetail: detail,
            cachesDecodedImage: false
        )
        .accessibilityHidden(true)
        .task(id: version) {
            data = nil
            loadedVersion = nil
            guard let request = version else { return }
            let preview = await model.cardPreview(id: id, isDevice: isDevice, version: request)
            guard !Task.isCancelled, version == request else { return }
            loadedVersion = request
            data = preview
        }
        .onDisappear { data = nil; loadedVersion = nil }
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
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(id: "cloud-detail-title", placement: .principal) {
                CloudNavigationTitle(title: name, compact: true)
            }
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
                    DisplayConnectionPowerCard(deviceID: device.id, bluetooth: bluetooth, freshness: .unknown,
                        lastSeenAt: device.lastSeenAt,
                        signal: device.rssi.map { "\($0.formatted(.number.precision(.fractionLength(0)))) dBm" })
                    DisplayDeviceDetails(deviceID: device.id, kind: device.kind,
                        panel: device.panel.displayProfile, firmwareVersion: bluetooth.firmwareVersion)
                } else {
                    detailStatus
                }
            }
            .frame(maxWidth: 820)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .tesseraeScreenBackground()
    }

    private var dashboardContent: some View {
        DashboardDetailForm {
            if let page, model.verifiedDetails.contains(key) {
                Section {
                    DashboardDetailPreview {
                        preview
                    } action: {
                        if let pushDashboard {
                            Button { pushDashboard(page) } label: {
                                Label("Push", systemImage: "paperplane.fill")
                                    .tesseraeIconActionLabel()
                                    .background(.regularMaterial, in: Circle())
                                    .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("cloud-dashboard-detail-push")
                            .padding(10)
                        }
                    }
                }
                dashboardDetails(page)
            } else {
                Section { detailStatus }
            }
        }
    }

    @ViewBuilder private var detailStatus: some View {
        if exists, case .rateLimited(let until) = previewState {
            rateLimitedPreview(until: until)
        } else if exists && (previewState == nil || previewState == .loading) {
            ProgressView("Loading Preview…").frame(maxWidth: .infinity, minHeight: 180)
        } else {
            ContentUnavailableView("Item Unavailable", systemImage: "rectangle.slash",
                description: Text(model.problem ?? String(localized: "This item is no longer available.")))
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
                    preview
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
                } else {
                    preview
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
        let names = model.devices.filter { $0.pageID == page.id }.map(\.name)
        return Section("General") {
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
    let onAccepted: (UUID) -> Void
    @Environment(ConnectionHost.self) private var host
    @State private var selected: Set<String> = []
    @State private var decision = UUID()
    @State private var isSubmitting = false
    @State private var error: String?
    @State private var preview: (version: String, image: UIImage)?

    private var displays: [DashboardActionTarget] {
        model.devices.compactMap { device in
            guard device.panel.compositionGeometry != nil else { return nil }
            return .init(id: device.id, name: device.name, width: device.panel.width, height: device.panel.height)
        }
    }

    private var displayIDs: Set<String> { Set(displays.map(\.id)) }
    private var previewVersion: String? {
        guard host.cloudPresentationContext == target.context, !model.needsSignIn, !model.isRestricted else { return nil }
        return model.previewVersion(id: target.page.id, isDevice: false)
    }

    var body: some View {
        let displays = displays
        let image = preview?.version == previewVersion ? preview?.image : nil
        DashboardActionPanel(
            title: String(localized: "Push Dashboard"),
            identifierPrefix: "cloud-dashboard",
            dashboardID: target.page.id,
            dashboardName: target.page.name,
            image: image,
            resolution: image?.cgImage.map { "\($0.width) × \($0.height)" },
            webURL: cloudDashboardURL(target.page, issuer: model.client.issuer),
            webLabel: String(localized: "Open in Cloud"),
            picker: .init(title: String(localized: "Displays"), targets: displays,
                emptyTitle: String(localized: "No Available Displays"),
                emptyDescription: String(localized: "No displays can receive this Dashboard.")),
            note: String(localized: "This assigns the Dashboard to the selected displays. They can collect the new frame on their next wake."),
            error: error,
            selectedIDs: Binding(get: { selected }, set: select),
            submitTitle: isSubmitting ? String(localized: "Sending…") : DashboardActionTarget.pushTitle(for: selected, in: displays),
            submitSymbol: "paperplane.fill",
            isSubmitting: isSubmitting,
            isSubmitDisabled: selected.isEmpty || host.cloudPresentationContext != target.context,
            submit: submit
        )
        .onAppear { selected = target.deviceIDs.intersection(displayIDs) }
        .onChange(of: displayIDs) { _, ids in select(selected.intersection(ids)) }
        .task(id: previewVersion) {
            guard let version = previewVersion,
                  let data = await model.cardPreview(id: target.page.id, isDevice: false, version: version),
                  !Task.isCancelled, previewVersion == version,
                  let image = UIImage(data: data) else { return }
            preview = (version, image)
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
                host.withCurrentCloudPresentation(target.context) { onAccepted(id) }
            } catch {
                host.withCurrentCloudPresentation(target.context) { self.error = error.localizedDescription }
            }
        }
    }
}
