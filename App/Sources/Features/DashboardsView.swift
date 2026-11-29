import SwiftUI
import TesseraeKit
import UIKit

struct DashboardOccurrenceID: Hashable {
    let sectionID: String
    let dashboardID: String

    var accessibilitySuffix: String {
        "\(dashboardID)-\(sectionID)"
    }
}

private struct DashboardSection: Identifiable {
    enum Kind {
        case display(DisplaySummary)
        case shared
        case unassigned
    }

    let id: String
    let kind: Kind
    let dashboards: [DashboardSummary]
}

enum DashboardLayoutMode: String {
    case cards
    case list

    func columns(horizontalSizeClass: UserInterfaceSizeClass?, dynamicTypeSize: DynamicTypeSize) -> [GridItem] {
        if horizontalSizeClass != .regular || self == .list || dynamicTypeSize.isAccessibilitySize {
            [GridItem(.flexible())]
        } else {
            [GridItem(.adaptive(minimum: 340), spacing: 12)]
        }
    }
}

private struct DashboardPushContext: Identifiable {
    enum Scope {
        case display(DisplaySummary)
        case shared([DisplaySummary])
        case unassigned
    }

    let dashboard: DashboardSummary
    let scope: Scope

    var id: String {
        switch scope {
        case let .display(display):
            "\(dashboard.id)|display|\(display.id)"
        case .shared:
            "\(dashboard.id)|shared"
        case .unassigned:
            "\(dashboard.id)|unassigned"
        }
    }

    var previewDeviceID: String? {
        switch scope {
        case let .display(display):
            display.id
        case let .shared(displays):
            displays.first?.id
        case .unassigned:
            nil
        }
    }

    var initialDeviceIDs: Set<String> {
        switch scope {
        case let .display(display):
            [display.id]
        case let .shared(displays):
            Set(displays.map(\.id))
        case .unassigned:
            []
        }
    }

    var boundDisplays: [DisplaySummary] {
        switch scope {
        case let .display(display):
            [display]
        case let .shared(displays):
            displays
        case .unassigned:
            []
        }
    }

    var showsDisplayPicker: Bool {
        if case .display = scope {
            false
        } else {
            true
        }
    }
}

struct DashboardsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var query = ""
    @State private var settingsDashboardID: String?
    @State private var draggedOccurrenceID: DashboardOccurrenceID?
    @State private var dropTargetOccurrenceID: DashboardOccurrenceID?
    @State private var expandedOccurrenceID: DashboardOccurrenceID?
    @State private var dashboardToPush: DashboardPushContext?
    @State private var hapticEvent = TesseraeHapticEvent()
    @AppStorage("dashboardLayoutMode")
    private var layoutMode = DashboardLayoutMode.cards
    private let previewCanvasSize = CGSize(width: 112, height: 118)

    let isActive: Bool

    private var shouldAutoRefresh: Bool {
        isActive && dashboardToPush == nil && scenePhase == .active
    }

    private var searchQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var dashboardSections: [DashboardSection] {
        let dashboards = model.sortedDashboards.filter {
            searchQuery.isEmpty || $0.name.localizedStandardContains(searchQuery)
        }
        let displays = model.sortedDisplays
        let displayIDs = Set(displays.map(\.id))
        var sections = displays.compactMap { display -> DashboardSection? in
            let matching = dashboards.filter {
                $0.deviceIDs.contains(display.id)
            }
            guard !matching.isEmpty else { return nil }
            return DashboardSection(
                id: "display-\(display.id)",
                kind: .display(display),
                dashboards: matching
            )
        }
        let shared = dashboards.filter { dashboard in
            dashboard.deviceIDs.filter(displayIDs.contains).count > 1
        }
        if !shared.isEmpty {
            sections.append(
                DashboardSection(
                    id: "shared",
                    kind: .shared,
                    dashboards: shared
                )
            )
        }
        let unassigned = dashboards.filter { dashboard in
            dashboard.deviceIDs.allSatisfy { !displayIDs.contains($0) }
        }
        if !unassigned.isEmpty {
            sections.append(
                DashboardSection(
                    id: "unassigned",
                    kind: .unassigned,
                    dashboards: unassigned
                )
            )
        }
        return sections
    }

    private var selectedContext: DashboardPushContext? {
        guard let selection = dashboardToPush,
              let dashboard = model.dashboards.first(where: { $0.id == selection.dashboard.id })
        else { return nil }
        let scope: DashboardPushContext.Scope
        switch selection.scope {
        case let .display(previous):
            guard let display = model.displays.first(where: { $0.id == previous.id }) else { return nil }
            scope = .display(display)
        case .shared:
            scope = .shared(model.sortedDisplays.filter { dashboard.deviceIDs.contains($0.id) })
        case .unassigned:
            scope = .unassigned
        }
        return DashboardPushContext(dashboard: dashboard, scope: scope)
    }

    var body: some View {
        NavigationStack {
            dashboardList
                .tesseraeMessageCenter()
                .navigationTitle("Dashboards")
                .navigationDestination(item: $settingsDashboardID) { id in
                    DashboardSettingsView(dashboardID: id)
                        .id("\(model.activeStorageID ?? "")|\(id)")
                }
        }
        .sheet(item: $dashboardToPush) { _ in
            if let context = selectedContext {
                DashboardPushSheet(context: context)
                    .id(context.id)
            }
        }
    }

    private var dashboardColumns: [GridItem] {
        layoutMode.columns(horizontalSizeClass: horizontalSizeClass, dynamicTypeSize: dynamicTypeSize)
    }

    @ViewBuilder
    private var dashboardList: some View {
        let sections = dashboardSections
        let dashboardOrder = sections.flatMap(\.dashboards).map(\.id)

        ScrollView {
            LazyVGrid(columns: dashboardColumns, alignment: .leading, spacing: 10) {
                ForEach(sections) { section in
                    let isCollapsed = searchQuery.isEmpty && model.collapsedDashboardSectionIDs.contains(
                        section.id
                    )

                    Section {
                        if !isCollapsed {
                            ForEach(section.dashboards) { dashboard in
                                let occurrenceID = DashboardOccurrenceID(
                                    sectionID: section.id,
                                    dashboardID: dashboard.id
                                )
                                let pushContext = pushContext(
                                    for: dashboard,
                                    in: section
                                )

                                reorderableDashboardCard(
                                    dashboard,
                                    occurrenceID: occurrenceID,
                                    pushContext: pushContext
                                )
                                .animation(
                                    .spring(
                                        response: 0.28,
                                        dampingFraction: 0.82
                                    ),
                                    value: dashboardOrder
                                )
                                .accessibilityHint(
                                    searchQuery.isEmpty
                                        ? "Long press and drag to reorder within this section."
                                        : ""
                                )
                                .task(
                                    id: isCollapsed || layoutMode == .list
                                        ? nil
                                        : model.previewGeneration
                                ) {
                                    guard !isCollapsed, layoutMode == .cards else {
                                        return
                                    }
                                    do {
                                        try await Task.sleep(
                                            for: .milliseconds(260)
                                        )
                                    } catch {
                                        return
                                    }
                                    await model.loadDashboardPreview(
                                        dashboard,
                                        deviceID: pushContext.previewDeviceID
                                    )
                                }
                            }
                        }
                    } header: {
                        dashboardSectionHeader(section)
                            .padding(.top, 10)
                    }
                }
            }
            .padding(16)
        }
        .accessibilityIdentifier("dashboard-list")
        .dashboardBrowseSearch($query)
        .onChange(of: query) { _, _ in
            endDashboardDrag()
            expandedOccurrenceID = nil
        }
        .onChange(of: dynamicTypeSize) { _, _ in
            endDashboardDrag()
        }
        .overlay {
            if !model.dashboards.isEmpty, !searchQuery.isEmpty, sections.isEmpty {
                ContentUnavailableView.search(text: searchQuery)
                    .accessibilityIdentifier("dashboard-search-empty")
            }
        }
        .refreshable {
            await model.refreshDashboards()
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in
            endDashboardDrag()
        }
        .toolbar {
            TesseraeRootToolbar {
                DashboardLayoutToggle(mode: layoutMode, toggle: toggleLayoutMode)
            }
        }
        .overlay {
            if (model.isRefreshingDashboards || model.isRefreshing)
                && model.dashboards.isEmpty
            {
                ProgressView("Loading dashboards…")
            } else if model.dashboards.isEmpty {
                ContentUnavailableView {
                    Label("No Dashboards", systemImage: "rectangle.grid.2x2")
                } description: {
                    Text("Create a Dashboard in Tesserae's web interface, then refresh.")
                } actions: {
                    Button("Refresh") {
                        Task { await model.refreshDashboards() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(TesseraeTheme.accentFill)
                    .foregroundStyle(.white)
                }
            }
        }
        .task(id: shouldAutoRefresh) {
            guard shouldAutoRefresh else { return }

            await model.refreshDashboards(
                showErrors: false,
                saveSnapshot: false
            )
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(15))
                } catch {
                    return
                }
                await model.refreshDashboards(
                    showErrors: false,
                    saveSnapshot: false
                )
            }
        }
        .tesseraeScreenBackground()
        .tesseraeHapticFeedback(trigger: hapticEvent)
    }

    private func dashboardSectionHeader(
        _ section: DashboardSection
    ) -> some View {
        let isCollapsed = searchQuery.isEmpty && model.collapsedDashboardSectionIDs.contains(
            section.id
        )

        return DashboardSectionHeader(
            title: sectionTitle(section),
            subtitle: sectionSubtitle(section),
            count: section.dashboards.count,
            isCollapsed: isCollapsed,
            canCollapse: searchQuery.isEmpty,
            icon: sectionIcon(section)
        ) {
            toggleSection(section)
        }
        .accessibilityIdentifier("dashboard-section-toggle-\(section.id)")
    }

    @ViewBuilder
    private func sectionIcon(_ section: DashboardSection) -> some View {
        switch section.kind {
        case let .display(display):
            PhosphorIcon(
                name: display.canonicalIconName,
                size: 18,
                color: TesseraeTheme.accent,
                fallbackSystemName: display.panel.height > display.panel.width
                    ? "rectangle.portrait.inset.filled"
                    : "rectangle.inset.filled"
            )
        case .shared, .unassigned:
            Image(systemName: sectionSymbol(section))
                .font(.subheadline.weight(.semibold))
        }
    }

    private func toggleSection(_ section: DashboardSection) {
        guard searchQuery.isEmpty else { return }
        let isCollapsing = !model.collapsedDashboardSectionIDs.contains(
            section.id
        )
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if isCollapsing,
               expandedOccurrenceID?.sectionID == section.id
            {
                expandedOccurrenceID = nil
            }
            model.setDashboardSectionCollapsed(
                section.id,
                isCollapsed: isCollapsing
            )
        }
    }

    private func toggleLayoutMode() {
        if layoutMode == .cards {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                expandedOccurrenceID = nil
                layoutMode = .list
            }
        } else {
            layoutMode = .cards
        }
    }

    private func sectionSymbol(_ section: DashboardSection) -> String {
        switch section.kind {
        case let .display(display):
            display.panel.height > display.panel.width
                ? "rectangle.portrait.inset.filled"
                : "rectangle.inset.filled"
        case .shared:
            "rectangle.3.group.fill"
        case .unassigned:
            "rectangle.badge.xmark"
        }
    }

    private func sectionTitle(_ section: DashboardSection) -> String {
        switch section.kind {
        case let .display(display):
            display.name
        case .shared:
            String(localized: "Shared Displays")
        case .unassigned:
            String(localized: "Unassigned")
        }
    }

    private func sectionSubtitle(_ section: DashboardSection) -> String? {
        switch section.kind {
        case .display:
            nil
        case .shared:
            String(localized: "Dashboards bound to multiple displays")
        case .unassigned:
            String(localized: "Not bound to an available display")
        }
    }

    private func pushContext(
        for dashboard: DashboardSummary,
        in section: DashboardSection
    ) -> DashboardPushContext {
        switch section.kind {
        case let .display(display):
            return DashboardPushContext(
                dashboard: dashboard,
                scope: .display(display)
            )
        case .shared:
            let boundIDs = Set(dashboard.deviceIDs)
            return DashboardPushContext(
                dashboard: dashboard,
                scope: .shared(
                    model.sortedDisplays.filter { boundIDs.contains($0.id) }
                )
            )
        case .unassigned:
            return DashboardPushContext(
                dashboard: dashboard,
                scope: .unassigned
            )
        }
    }

    @ViewBuilder
    private func reorderableDashboardCard(
        _ dashboard: DashboardSummary,
        occurrenceID: DashboardOccurrenceID,
        pushContext: DashboardPushContext
    ) -> some View {
        if searchQuery.isEmpty {
            dashboardCard(dashboard, occurrenceID: occurrenceID, pushContext: pushContext)
                .onDrag {
                    draggedOccurrenceID = occurrenceID
                    return NSItemProvider(
                        object: dashboard.id as NSString
                    )
                } preview: {
                    dashboardDragPreview(dashboard)
                }
                .dropDestination(
                    for: String.self
                ) { items, _ in
                    defer { endDashboardDrag() }
                    return items.first != nil
                } isTargeted: { targeted in
                    updateDropTarget(
                        occurrenceID,
                        targeted: targeted
                    )
                }
                .overlay {
                    if dropTargetOccurrenceID == occurrenceID {
                        RoundedRectangle(
                            cornerRadius: 16,
                            style: .continuous
                        )
                        .strokeBorder(
                            TesseraeTheme.accent.opacity(0.8),
                            lineWidth: 2
                        )
                        .allowsHitTesting(false)
                        .transition(.opacity)
                    }
                }
        } else {
            dashboardCard(dashboard, occurrenceID: occurrenceID, pushContext: pushContext)
        }
    }

    @ViewBuilder
    private func dashboardCard(
        _ dashboard: DashboardSummary,
        occurrenceID: DashboardOccurrenceID,
        pushContext: DashboardPushContext
    ) -> some View {
        let expandedImage = layoutMode == .cards
            ? dashboardPreviewImage(for: pushContext)
            : nil
        let isExpanded = expandedOccurrenceID == occurrenceID

        VStack(
            alignment: .leading,
            spacing: layoutMode == .cards && isExpanded ? 14 : 0
        ) {
            if layoutMode == .cards {
                DashboardCardRow {
                    dashboardIdentityIcon(dashboard)
                } details: {
                    dashboardCardDetails(
                        dashboard,
                        occurrenceID: occurrenceID,
                        pushContext: pushContext
                    )
                } preview: {
                    dashboardPreview(
                        dashboard,
                        occurrenceID: occurrenceID,
                        context: pushContext,
                        canExpand: expandedImage != nil,
                        isExpanded: isExpanded
                    )
                }

                if let expandedImage, isExpanded {
                    expandedDashboardPreview(
                        expandedImage,
                        dashboard: dashboard,
                        occurrenceID: occurrenceID
                    )
                    .transition(.opacity)
                }
            } else {
                DashboardBrowseListRow(name: dashboard.name,
                    subtitle: dashboardListSubtitle(dashboard, context: pushContext),
                    titleID: "dashboard-title-\(occurrenceID.accessibilitySuffix)",
                    openID: "dashboard-row-\(occurrenceID.accessibilitySuffix)") {
                    dashboardIdentityIcon(dashboard)
                } open: {
                    settingsDashboardID = dashboard.id
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tesseraeCard()
        .clipShape(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .contentShape(
            .dragPreview,
            RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
    }

    private func dashboardCardDetails(
        _ dashboard: DashboardSummary,
        occurrenceID: DashboardOccurrenceID,
        pushContext: DashboardPushContext
    ) -> some View {
        DashboardBrowseCardDetails(name: dashboard.name, kind: dashboard.kind.rawValue.capitalized,
            targetDescription: cardTargetDescription(pushContext),
            titleID: "dashboard-title-\(occurrenceID.accessibilitySuffix)",
            openID: "dashboard-settings-\(occurrenceID.accessibilitySuffix)",
            open: { settingsDashboardID = dashboard.id }) {
            DashboardBrowsePushButton(identifier: "dashboard-push-\(occurrenceID.accessibilitySuffix)",
                isBusy: model.activeOperationIDs.contains(dashboard.id),
                isDisabled: pushContext.initialDeviceIDs.isEmpty) {
                dashboardToPush = pushContext
            }
        }
    }

    private func dashboardListSubtitle(
        _ dashboard: DashboardSummary,
        context: DashboardPushContext
    ) -> String {
        var parts = [dashboard.kind.rawValue.capitalized]
        if let targetDescription = cardTargetDescription(context) {
            parts.append(targetDescription)
        }
        return parts.joined(separator: " · ")
    }

    private func cardTargetDescription(
        _ context: DashboardPushContext
    ) -> String? {
        switch context.scope {
        case .display:
            nil
        case let .shared(displays):
            displays.map(\.name).joined(separator: ", ")
        case .unassigned:
            String(localized: "No displays")
        }
    }

    private func dashboardIdentityIcon(
        _ dashboard: DashboardSummary
    ) -> some View {
        PhosphorIcon(
            name: dashboard.canonicalIconName,
            size: 18,
            color: TesseraeTheme.accent
        )
        .frame(width: 36, height: 36)
        .background(
            TesseraeTheme.accent.opacity(0.09),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .accessibilityHidden(true)
    }

    private func dashboardPreview(
        _ dashboard: DashboardSummary,
        occurrenceID: DashboardOccurrenceID,
        context: DashboardPushContext,
        canExpand: Bool,
        isExpanded: Bool
    ) -> some View {
        let previewSize = dashboardPreviewSize(for: context)
        let preview = ZStack {
            Color.clear

            PreviewArtwork(
                state: model.dashboardPreview(
                    for: dashboard,
                    deviceID: context.previewDeviceID
                ),
                placeholderSystemName: dashboard.kind == .canvas
                    ? "scribble.variable"
                    : "square.grid.2x2",
                placeholderLabel: "Dashboard preview placeholder",
                imageLabel: "Cached visual preview for \(dashboard.name)",
                accessibilityIdentifier: "dashboard-preview-\(occurrenceID.accessibilitySuffix)"
            )
            .frame(
                width: CGFloat(previewSize.width),
                height: CGFloat(previewSize.height)
            )
        }
        .frame(
            width: previewCanvasSize.width,
            height: previewCanvasSize.height
        )

        return DashboardBrowsePreviewButton(name: dashboard.name,
            identifier: "dashboard-preview-button-\(occurrenceID.accessibilitySuffix)",
            canExpand: canExpand, isExpanded: isExpanded) {
            withAnimation(.smooth(duration: 0.28)) {
                expandedOccurrenceID = isExpanded ? nil : occurrenceID
            }
        } artwork: {
            preview
        }
    }

    private func dashboardPreviewImage(
        for context: DashboardPushContext
    ) -> UIImage? {
        model.dashboardPreview(
            for: context.dashboard,
            deviceID: context.previewDeviceID
        )?
            .data
            .flatMap(UIImage.init(data:))
    }

    private func expandedDashboardPreview(
        _ image: UIImage,
        dashboard: DashboardSummary,
        occurrenceID: DashboardOccurrenceID
    ) -> some View {
        DashboardExpandedPreview(image: image, name: dashboard.name,
            identifier: "dashboard-preview-expanded-\(occurrenceID.accessibilitySuffix)")
    }

    private func dashboardPreviewSize(
        for context: DashboardPushContext
    ) -> CGSize {
        guard
            let targetID = context.previewDeviceID,
            let target = model.displays.first(where: { $0.id == targetID })
        else {
            return previewCanvasSize
        }

        let size = target.panel.fittedPreviewSize(
            maxWidth: previewCanvasSize.width,
            maxHeight: previewCanvasSize.height
        )
        return CGSize(
            width: CGFloat(size.width),
            height: CGFloat(size.height)
        )
    }

    private func dashboardDragPreview(
        _ dashboard: DashboardSummary
    ) -> some View {
        ReorderDragPreview(title: dashboard.name) {
            PhosphorIcon(
                name: dashboard.canonicalIconName,
                size: 17,
                color: .white
            )
        }
        .onDisappear {
            endDashboardDrag()
        }
    }

    private func updateDropTarget(
        _ targetOccurrenceID: DashboardOccurrenceID,
        targeted: Bool
    ) {
        guard searchQuery.isEmpty else { return }
        guard targeted else {
            if dropTargetOccurrenceID == targetOccurrenceID {
                withAnimation(.easeOut(duration: 0.12)) {
                    dropTargetOccurrenceID = nil
                }
            }
            return
        }

        guard
            let sourceOccurrenceID = draggedOccurrenceID,
            sourceOccurrenceID.sectionID == targetOccurrenceID.sectionID
        else {
            return
        }

        withAnimation(.easeInOut(duration: 0.15)) {
            dropTargetOccurrenceID = targetOccurrenceID
        }

        guard
            sourceOccurrenceID.dashboardID != targetOccurrenceID.dashboardID,
            let targetIndex = model.sortedDashboards.firstIndex(
                where: { $0.id == targetOccurrenceID.dashboardID }
            )
        else {
            return
        }

        withAnimation(
            .spring(
                response: 0.28,
                dampingFraction: 0.82
            )
        ) {
            let previousOrder = model.sortedDashboards.map(\.id)
            model.moveDashboard(
                sourceOccurrenceID.dashboardID,
                to: targetIndex
            )
            if model.sortedDashboards.map(\.id) != previousOrder {
                hapticEvent.trigger(.rigidImpact)
            }
        }
    }

    private func endDashboardDrag() {
        withAnimation(.easeOut(duration: 0.12)) {
            draggedOccurrenceID = nil
            dropTargetOccurrenceID = nil
        }
    }
}

private struct DashboardPushSheet: View {
    let context: DashboardPushContext

    var body: some View {
        DashboardPreviewActionSheet(
            dashboardID: context.dashboard.id,
            dashboardName: context.dashboard.name,
            previewDeviceID: context.previewDeviceID,
            displays: context.boundDisplays,
            initialDeviceIDs: context.initialDeviceIDs,
            showsDisplayPicker: context.showsDisplayPicker,
            action: .push(context.dashboard)
        )
    }
}

enum DashboardPreviewAction {
    case push(DashboardSummary)
    case playLineup(lineupID: String, pageID: String)
}

struct DashboardPreviewActionSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let dashboardID: String
    let dashboardName: String
    let previewDeviceID: String?
    let displays: [DisplaySummary]
    let initialDeviceIDs: Set<String>
    let showsDisplayPicker: Bool
    let action: DashboardPreviewAction

    @State private var selectedDeviceIDs: Set<String> = []
    @State private var didLoadInitialSelection = false
    @State private var isSubmitting = false

    private var selectedPreviewDeviceID: String? {
        if case .push = action { return previewDeviceID }
        let targets = (didLoadInitialSelection ? selectedDeviceIDs : initialDeviceIDs)
            .intersection(Set(displays.map(\.id)))
        return targets.count == 1 ? targets.first : nil
    }

    var body: some View {
        let image = previewImage
        DashboardActionPanel(
            title: sheetTitle,
            identifierPrefix: identifierPrefix,
            dashboardID: dashboardID,
            dashboardName: dashboardName,
            image: image,
            resolution: previewResolution(for: image),
            webURL: webURL,
            webLabel: String(localized: "Open in Tesserae"),
            picker: showsDisplayPicker ? .init(title: displayPickerTitle, targets: displayTargets,
                emptyTitle: emptyDisplaysTitle, emptyDescription: emptyDisplaysDescription) : nil,
            selectedIDs: $selectedDeviceIDs,
            submitTitle: actionButtonTitle,
            submitSymbol: actionSystemImage,
            isSubmitting: isSubmitting,
            isSubmitDisabled: selectedDeviceIDs.isEmpty || isOperating || isSelectedScheduleStepOnAllTargets || !canPerformAction
        ) {
            guard !isSubmitting else { return }
            isSubmitting = true
            Task {
                defer { isSubmitting = false }
                await performAction()
            }
        }
        .onChange(of: boundDeviceIDs) { _, ids in selectedDeviceIDs.formIntersection(ids) }
        .task(id: taskID) {
            loadInitialSelection()
            if case .playLineup = action, selectedPreviewDeviceID == nil { return }
            await model.loadDashboardPreview(id: dashboardID, deviceID: selectedPreviewDeviceID)
        }
    }

    private var webURL: URL? {
        guard let baseURL = model.activeInstance?.baseURL,
              let dashboard = model.dashboards.first(where: { $0.id == dashboardID })
        else { return nil }
        return dashboardWebURL(dashboard.webURL, relativeTo: baseURL)
    }

    private var previewImage: UIImage? {
        if case .playLineup = action, selectedPreviewDeviceID == nil { return nil }
        return model.dashboardPreview(
            id: dashboardID,
            deviceID: selectedPreviewDeviceID
        )?
            .data
            .flatMap(UIImage.init(data:))
    }

    private func previewResolution(for image: UIImage?) -> String? {
        if let selectedPreviewDeviceID,
           let display = displays.first(where: { $0.id == selectedPreviewDeviceID })
        {
            return "\(display.panel.width) × \(display.panel.height)"
        }

        guard let cgImage = image?.cgImage else { return nil }
        return "\(cgImage.width) × \(cgImage.height)"
    }

    private var boundDeviceIDs: Set<String> {
        Set(displays.map(\.id))
    }

    private func loadInitialSelection() {
        guard !didLoadInitialSelection else { return }
        didLoadInitialSelection = true

        selectedDeviceIDs = initialDeviceIDs
    }

    private var sheetTitle: String {
        switch action {
        case .push:
            String(localized: "Push Dashboard")
        case .playLineup:
            String(localized: "Dashboard Preview")
        }
    }

    private var identifierPrefix: String {
        switch action {
        case .push:
            "dashboard-push"
        case .playLineup:
            "lineup-dashboard"
        }
    }

    private var taskID: String {
        switch action {
        case .push:
            "push|\(dashboardID)|\(selectedPreviewDeviceID ?? "default")"
        case let .playLineup(lineupID, pageID):
            "lineup|\(lineupID)|\(pageID)|\(selectedPreviewDeviceID ?? "default")"
        }
    }

    private var isOperating: Bool {
        switch action {
        case let .push(dashboard):
            model.activeOperationIDs.contains(dashboard.id)
        case let .playLineup(lineupID, _):
            model.isOperatingOnLineup(lineupID)
        }
    }

    private var isSelectedScheduleStepOnAllTargets: Bool {
        guard
            case let .playLineup(lineupID, pageID) = action,
            !selectedDeviceIDs.isEmpty,
            let lineup = model.lineups.first(where: { $0.id == lineupID })
        else {
            return false
        }

        return selectedDeviceIDs.allSatisfy { deviceID in
            lineup.current.contains {
                $0.deviceID == deviceID && $0.pageID == pageID
            }
        }
    }

    private var actionButtonTitle: String {
        if !canPerformAction {
            return String(localized: "Preview Only")
        }
        if isOperating {
            switch action {
            case .push:
                return String(localized: "Sending…")
            case .playLineup:
                return String(localized: "Sending…")
            }
        }
        if isSelectedScheduleStepOnAllTargets {
            return String(localized: "Selected schedule step")
        }
        return targetActionTitle
    }

    private var canPerformAction: Bool {
        switch action {
        case .push:
            true
        case .playLineup:
            model.supportsLineupControl
        }
    }

    private var actionSystemImage: String {
        switch action {
        case .push:
            "paperplane.fill"
        case .playLineup:
            "play.fill"
        }
    }

    private var displayPickerTitle: String {
        switch action {
        case .push:
            String(localized: "Bound Displays")
        case .playLineup:
            String(localized: "Play On")
        }
    }

    private var emptyDisplaysTitle: String {
        switch action {
        case .push:
            String(localized: "No Bound Displays")
        case .playLineup:
            String(localized: "No Available Displays")
        }
    }

    private var emptyDisplaysDescription: String {
        switch action {
        case .push:
            String(
                localized: "Bind this dashboard to at least one display in Tesserae before pushing it from the app."
            )
        case .playLineup:
            String(
                localized: "This Lineup has no available display target for playback."
            )
        }
    }

    @MainActor
    private func performAction() async {
        let deviceIDs = Array(selectedDeviceIDs).sorted()
        let succeeded: Bool

        switch action {
        case let .push(dashboard):
            succeeded = await model.push(dashboard, deviceIDs: deviceIDs)
        case let .playLineup(lineupID, pageID):
            guard let lineup = model.lineups.first(where: { $0.id == lineupID })
            else {
                return
            }
            succeeded = await model.controlLineup(
                lineup,
                action: .play,
                pageID: pageID,
                deviceIDs: deviceIDs
            )
        }

        if succeeded {
            dismiss()
        }
    }

    private var displayTargets: [DashboardActionTarget] {
        displays.map { .init(id: $0.id, name: $0.name, width: $0.panel.width, height: $0.panel.height) }
    }

    private var targetActionTitle: String {
        if case .push = action {
            return DashboardActionTarget.pushTitle(for: selectedDeviceIDs, in: displayTargets)
        }
        if selectedDeviceIDs.count == 1,
           let display = displays.first(where: { selectedDeviceIDs.contains($0.id) }) {
            return String(localized: "Play on \(display.name)")
        }
        if selectedDeviceIDs.count > 1 {
            return String(localized: "Play on \(selectedDeviceIDs.count) Displays")
        }
        return String(localized: "Play on Selected Displays")
    }
}

struct DashboardActionTarget: Identifiable {
    let id: String
    let name: String
    let width: Int
    let height: Int

    static func pushTitle(for selectedIDs: Set<String>, in targets: [Self]) -> String {
        if selectedIDs.count == 1, let target = targets.first(where: { selectedIDs.contains($0.id) }) {
            return String(localized: "Push to \(target.name)")
        }
        if selectedIDs.count > 1 {
            return String(localized: "Push to \(selectedIDs.count) Displays")
        }
        return String(localized: "Push to Selected Displays")
    }
}

struct DashboardActionPanel: View {
    struct Picker {
        let title: String
        let targets: [DashboardActionTarget]
        let emptyTitle: String
        let emptyDescription: String
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var hapticEvent = TesseraeHapticEvent()

    let title: String
    let identifierPrefix: String
    let dashboardID: String
    let dashboardName: String
    let image: UIImage?
    let resolution: String?
    let webURL: URL?
    let webLabel: String
    let picker: Picker?
    var note: String?
    var error: String?
    @Binding var selectedIDs: Set<String>
    let submitTitle: String
    let submitSymbol: String
    let isSubmitting: Bool
    let isSubmitDisabled: Bool
    let submit: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            sheetHeader

            ScrollView {
                VStack(alignment: .leading, spacing: TesseraeComposerLayout.sectionSpacing) {
                    previewCard
                    if let picker { displayPicker(picker) }
                    if let note {
                        Text(note).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(TesseraeTheme.danger)
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                }
                .padding(.horizontal, TesseraeComposerLayout.pagePadding)
                .padding(.top, TesseraeComposerLayout.pagePadding)
                .padding(.bottom, 12)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)

            Button(action: submit) {
                Label(submitTitle, systemImage: submitSymbol)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(TesseraeTheme.accentFill)
            .foregroundStyle(.white)
            .controlSize(.large)
            .disabled(isSubmitting || isSubmitDisabled)
            .accessibilityIdentifier("\(identifierPrefix)-submit")
            .padding(.horizontal, TesseraeComposerLayout.pagePadding)
            .padding(.vertical, TesseraeComposerLayout.selectionCardSpacing)
            .padding(.top, TesseraeComposerLayout.pagePadding)
        }
        .interactiveDismissDisabled(isSubmitting)
        .tesseraeHapticFeedback(trigger: hapticEvent)
        .frame(idealWidth: 560, idealHeight: preferredSheetHeight)
        .tesseraeScreenBackground()
        .presentationSizing(.fitted)
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(preferredSheetHeight), .large])
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
    }

    private var sheetHeader: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 12) {
                    sheetActions
                    sheetTitleLabel.fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ZStack {
                    sheetTitleLabel
                    sheetActions
                }
            }
        }
        .padding(.horizontal, TesseraeComposerLayout.pagePadding)
        .padding(.top, 24)
        .padding(.bottom, 12)
    }

    private var sheetTitleLabel: some View {
        Text(title)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("\(identifierPrefix)-sheet-title")
    }

    private var sheetActions: some View {
        HStack {
            Button("Cancel", systemImage: "xmark") { dismiss() }
                .tesseraeModalChromeButtonStyle()
                .disabled(isSubmitting)
            Spacer()
            if let webURL {
                Link(destination: webURL) { Label(webLabel, systemImage: "safari") }
                    .tesseraeModalChromeButtonStyle()
                    .accessibilityIdentifier("dashboard-open-web")
            }
        }
    }

    private var preferredSheetHeight: CGFloat {
        if dynamicTypeSize.isAccessibilitySize { return 760 }
        let contentHeight = picker.map { 510 + CGFloat($0.targets.count) * 44 }
            ?? (440 + TesseraeComposerLayout.contentCardSpacing)
        return min(720, contentHeight + TesseraeComposerLayout.pagePadding)
    }

    private var previewCard: some View {
        VStack(spacing: 9) {
            if let image {
                FittedPreviewLayout(aspectRatio: image.size.width / image.size.height,
                    maximumHeight: 220, shrinksWidthAtMaximumHeight: true) {
                    Image(uiImage: image).resizable().interpolation(.none).scaledToFit()
                }
                .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("\(identifierPrefix)-preview-\(dashboardID)")
                .accessibilityLabel("Preview for \(dashboardName)")
            }

            Text(resolution.map { "\(dashboardName) · \($0)" } ?? dashboardName)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("\(identifierPrefix)-preview-caption-\(dashboardID)")
        }
        .frame(maxWidth: .infinity)
        .tesseraeCard()
    }

    private func displayPicker(_ picker: Picker) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(picker.title).font(.headline)
                Spacer()
                if !picker.targets.isEmpty {
                    Button("Select All") {
                        let ids = Set(picker.targets.map(\.id))
                        guard selectedIDs != ids else { return }
                        selectedIDs = ids
                        hapticEvent.trigger(.selection)
                    }
                    .font(.caption.weight(.semibold))
                    .frame(minHeight: 44)
                }
            }

            if picker.targets.isEmpty {
                ContentUnavailableView {
                    Label(picker.emptyTitle, systemImage: "rectangle.badge.xmark")
                } description: {
                    Text(picker.emptyDescription)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            } else {
                ForEach(picker.targets) { target in
                    let isSelected = selectedIDs.contains(target.id)
                    Button {
                        if isSelected { selectedIDs.remove(target.id) }
                        else { selectedIDs.insert(target.id) }
                        hapticEvent.trigger(.selection)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isSelected ? TesseraeTheme.accent : .secondary)
                                .accessibilityHidden(true)
                            Text(target.name).foregroundStyle(.primary)
                            Spacer()
                            Text("\(target.width)×\(target.height)")
                                .font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("\(identifierPrefix)-device-\(target.id)")
                }
            }
        }
        .disabled(isSubmitting)
        .tesseraeCard()
    }
}

#if DEBUG
#Preview("Dashboard Cards") {
    TesseraePreviewHost {
        NavigationStack {
            DashboardsView(isActive: false)
                .navigationTitle("Dashboards")
        }
    }
}
#endif

func dashboardWebURL(_ webURL: String?, relativeTo baseURL: URL) -> URL? {
    guard let path = webURL?.trimmingCharacters(in: .whitespacesAndNewlines),
          !path.isEmpty,
          let url = URL(string: path, relativeTo: baseURL)?.absoluteURL,
          let scheme = url.scheme?.lowercased(),
          ["http", "https"].contains(scheme),
          let host = url.host, !host.isEmpty
    else { return nil }
    return url
}


extension View {
    func dashboardBrowseSearch(_ query: Binding<String>) -> some View {
        searchable(text: query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Dashboards")
    }
}

struct DashboardLayoutToggle: View {
    let mode: DashboardLayoutMode
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Label(mode == .cards ? "Use List View" : "Use Card View",
                systemImage: mode == .cards ? "rectangle.stack" : "list.bullet")
        }
        .accessibilityIdentifier("dashboard-layout-toggle")
    }
}

private struct DashboardBrowseTitle: View {
    let name: String
    let identifier: String

    var body: some View {
        Text(name).font(.headline).lineLimit(2).minimumScaleFactor(0.82)
            .layoutPriority(1).accessibilityIdentifier(identifier)
    }
}

struct DashboardBrowseListRow<Icon: View>: View {
    let name: String
    let subtitle: String
    let titleID: String
    let openID: String
    @ViewBuilder let icon: () -> Icon
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .center, spacing: 12) {
                icon()
                VStack(alignment: .leading, spacing: 5) {
                    DashboardBrowseTitle(name: name, identifier: titleID)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(openID)
        .accessibilityHint("Opens Dashboard settings.")
    }
}

struct DashboardBrowseCardDetails<Push: View>: View {
    let name: String
    let kind: String
    let targetDescription: String?
    let titleID: String
    let openID: String
    let open: () -> Void
    @ViewBuilder let push: () -> Push

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button(action: open) {
                HStack {
                    DashboardBrowseTitle(name: name, identifier: titleID)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(openID)
            Text(kind).font(.caption.monospaced()).foregroundStyle(.secondary)
            if let targetDescription {
                Label(targetDescription, systemImage: "rectangle.connected.to.line.below")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            push()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DashboardBrowsePushButton: View {
    let identifier: String
    var label = String(localized: "Push")
    var isBusy = false
    var isDisabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if isBusy { ProgressView().controlSize(.mini) }
                else { Image(systemName: "paperplane.fill") }
                Text("Push")
            }
            .font(.caption.weight(.semibold))
        }
        .buttonStyle(.borderedProminent)
        .tint(TesseraeTheme.accentFill)
        .foregroundStyle(.white)
        .controlSize(.small)
        .fixedSize()
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
        .disabled(isDisabled || isBusy)
    }
}

struct DashboardBrowsePreviewButton<Artwork: View>: View {
    let name: String
    let identifier: String
    let canExpand: Bool
    let isExpanded: Bool
    let toggle: () -> Void
    @ViewBuilder let artwork: () -> Artwork

    var body: some View {
        Button(action: toggle) { artwork().contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .contentShape(Rectangle())
            .accessibilityIdentifier(identifier)
            .accessibilityLabel("Preview \(name)")
            .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
            .accessibilityHint(canExpand ? Text(isExpanded ? "Collapse dashboard preview" : "Expand dashboard preview")
                : Text("Dashboard preview unavailable"))
            .disabled(!canExpand)
    }
}

struct DashboardExpandedPreview: View {
    let image: UIImage
    let name: String
    let identifier: String

    var body: some View {
        FittedPreviewLayout(aspectRatio: image.size.width / image.size.height, maximumHeight: 420) {
            Image(uiImage: image).resizable().interpolation(.none).scaledToFit()
        }
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .accessibilityIdentifier(identifier)
        .accessibilityLabel("Expanded preview for \(name)")
    }
}

struct DashboardCardRow<Icon: View, Details: View, Preview: View>: View {
    @ViewBuilder let icon: Icon
    @ViewBuilder let details: Details
    @ViewBuilder let preview: Preview

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            icon
            details
            preview
        }
    }
}

struct DashboardSectionHeader<Icon: View>: View {
    let title: String
    let subtitle: String?
    let count: Int
    let isCollapsed: Bool
    let canCollapse: Bool
    var minimumHeight: CGFloat? = nil
    let icon: Icon
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 10) {
                icon
                    .foregroundStyle(TesseraeTheme.accent)
                    .frame(width: 34, height: 34)
                    .background(
                        TesseraeTheme.accent.opacity(0.11),
                        in: RoundedRectangle(
                            cornerRadius: 10,
                            style: .continuous
                        )
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)

                    if let subtitle = subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Text(count, format: .number)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Color.primary.opacity(0.055),
                        in: Capsule()
                    )

                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(
                        .degrees(isCollapsed ? -90 : 0)
                    )
                    .frame(width: 16)
            }
            .frame(minHeight: minimumHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 2)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(title)
        .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
        .accessibilityHint(
            canCollapse
                ? (isCollapsed ? "Expands this group." : "Collapses this group.")
                : ""
        )
        .disabled(!canCollapse)
    }
}
