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
    let dashboard: DashboardSummary
    let scope: DashboardBrowseScope
    let boundDisplays: [DisplaySummary]

    var id: String { "\(dashboard.id)|\(scope.id)" }
    var previewDeviceID: String? { boundDisplays.first?.id }
    var initialDeviceIDs: Set<String> { Set(boundDisplays.map(\.id)) }
}

struct DashboardsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var query = ""
    @Binding var settingsRoute: DashboardSettingsRoute?
    @State private var previewTransition = PreviewTransition()
    @State private var dashboardToPush: DashboardPushContext?
    @AppStorage("dashboardLayoutMode") private var layoutMode = DashboardLayoutMode.cards

    let isActive: Bool

    private var shouldAutoRefresh: Bool {
        isActive && dashboardToPush == nil && scenePhase == .active
    }

    private var dashboardSections: [DashboardBrowseSection<DashboardSummary>] {
        DashboardBrowseSection.sections(
            items: model.sortedDashboards,
            displays: model.sortedDisplays.map {
                DashboardBrowseDisplay(id: $0.id, name: $0.name, panel: $0.panel, iconName: $0.canonicalIconName)
            },
            search: query,
            name: { $0.name },
            assign: { Set($0.deviceIDs) }
        )
    }

    private var selectedContext: DashboardPushContext? {
        guard let selection = dashboardToPush,
              let dashboard = model.dashboards.first(where: { $0.id == selection.dashboard.id })
        else { return nil }
        let context = pushContext(for: dashboard, scope: selection.scope)
        if case .display = selection.scope, context.boundDisplays.isEmpty { return nil }
        return context
    }

    var body: some View {
        DashboardBrowseNavigation(
            query: $query, selection: $settingsRoute, layout: $layoutMode,
            isActive: isActive, isPushPresented: dashboardToPush != nil
        ) {
            dashboardList.tesseraeMessageCenter()
        } detail: { route in
            DashboardSettingsView(route: route, previewTransition: previewTransition)
                .id("\(model.activeStorageID ?? "")|\(route.dashboardID)")
        }
        .sheet(item: $dashboardToPush) { _ in
            if let context = selectedContext {
                DashboardPushSheet(context: context)
                    .id(context.id)
            }
        }
    }

    private var dashboardList: some View {
        let sections = dashboardSections
        return ScrollView {
            DashboardBrowseGrid(
                sections: sections, orderedIDs: model.sortedDashboards.map(\.id), query: query, layout: layoutMode,
                collapsedSections: model.collapsedDashboardSectionIDs,
                sectionIdentifier: { "dashboard-section-toggle-\($0)" },
                setCollapsed: { model.setDashboardSectionCollapsed($0, isCollapsed: $1) },
                move: { model.moveDashboard($0, to: $1) },
                name: { $0.name }
            ) { dashboard in
                PhosphorIcon(name: dashboard.canonicalIconName, size: 17, color: .white)
            } card: { dashboard, context in
                dashboardCard(dashboard, context: context)
            }
            .padding(16)
        }
        .accessibilityIdentifier("dashboard-list")
        .refreshable {
            await model.refreshDashboards()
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
    }

    private func dashboardCard(_ dashboard: DashboardSummary, context: DashboardBrowseRowContext) -> some View {
        let pushContext = pushContext(for: dashboard, scope: context.scope)
        let suffix = context.occurrence.accessibilitySuffix
        let previewDeviceID = pushContext.previewDeviceID

        return DashboardBrowseCard(
            name: dashboard.name, kind: dashboard.kind.rawValue.capitalized,
            targets: context.scope.targetDescription(pushContext.boundDisplays.map(\.name)),
            layout: layoutMode, context: context,
            identifiers: .init(
                title: "dashboard-title-\(suffix)", openSettings: "dashboard-settings-\(suffix)",
                openListRow: "dashboard-row-\(suffix)", preview: "dashboard-preview-\(suffix)",
                previewButton: "dashboard-preview-button-\(suffix)", expandedPreview: "dashboard-preview-expanded-\(suffix)"
            ),
            previewState: layoutMode == .cards ? model.dashboardPreview(for: dashboard, deviceID: previewDeviceID) : nil,
            previewPanel: model.displays.first { $0.id == previewDeviceID }?.panel,
            placeholderSymbol: dashboard.kind == .canvas ? "scribble.variable" : "square.grid.2x2",
            previewTransition: previewTransition, previewDeviceID: previewDeviceID,
            open: { settingsRoute = $0 }
        ) {
            PhosphorIcon(name: dashboard.canonicalIconName, size: 18, color: TesseraeTheme.accent)
        } push: {
            DashboardBrowsePushButton(
                identifier: "dashboard-push-\(suffix)",
                isDisabled: pushContext.initialDeviceIDs.isEmpty || model.activeOperationIDs.contains(dashboard.id)
            ) {
                dashboardToPush = pushContext
            }
        }
        .task(id: layoutMode == .cards ? model.previewGeneration : nil) {
            guard layoutMode == .cards else { return }
            do {
                try await Task.sleep(for: .milliseconds(260))
            } catch {
                return
            }
            await model.loadDashboardPreview(dashboard, deviceID: previewDeviceID)
        }
    }

    private func pushContext(for dashboard: DashboardSummary, scope: DashboardBrowseScope) -> DashboardPushContext {
        DashboardPushContext(
            dashboard: dashboard, scope: scope,
            boundDisplays: scope.pushTargets(model.sortedDisplays, assignedIDs: Set(dashboard.deviceIDs))
        )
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
            showsDisplayPicker: context.scope.showsTargetPicker,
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
    @Environment(CompanionPresentation.self) private var presentation
    @Environment(TesseraeMessageCenter.self) private var messageCenter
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
            performAction()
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
            presentation.sendSubmission.isSubmitting || model.activeOperationIDs.contains(dashboard.id)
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
        if isOperating { return String(localized: "Sending…") }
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

    private func performAction() {
        guard !isSubmitting, !isOperating, !selectedDeviceIDs.isEmpty else { return }
        let deviceIDs = Array(selectedDeviceIDs).sorted()
        switch action {
        case let .push(dashboard):
            guard let session = model.connectionSession else { return }
            let names = displays.filter { selectedDeviceIDs.contains($0.id) }.map(\.name)
            let task = presentation.sendSubmission.submit(
                messageCenter: messageCenter, targets: names,
                isCurrent: { [model] in model.connectionSession == session }
            ) { [model] in
                guard model.connectionSession == session else { return .cancelled }
                let outcome = await model.push(dashboard, deviceIDs: deviceIDs)
                guard model.connectionSession == session else { return .cancelled }
                model.lastError = nil
                return outcome
            }
            if task != nil { dismiss() }
        case let .playLineup(lineupID, pageID):
            guard let lineup = model.lineups.first(where: { $0.id == lineupID }) else { return }
            isSubmitting = true
            Task {
                defer { isSubmitting = false }
                if await model.controlLineup(lineup, action: .play, pageID: pageID, deviceIDs: deviceIDs) {
                    dismiss()
                }
            }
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
            DashboardsView(settingsRoute: .constant(nil), isActive: false)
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


struct DashboardLayoutToggle: View {
    @Binding var mode: DashboardLayoutMode

    var body: some View {
        Button {
            if mode == .cards {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { mode = .list }
            } else {
                mode = .cards
            }
        } label: {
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
    var isDisabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "paperplane.fill")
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
        .disabled(isDisabled)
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

// Place the same artwork beside the title or below it. The button in the row
// keeps its hit area and becomes the collapse control when the image moves.
struct DashboardPreviewLayout: Layout {
    let canvas: CGSize
    let thumbnail: CGSize
    let expandedRatio: CGFloat?
    private let spacing: CGFloat = 14

    private func expandedHeight(_ width: CGFloat) -> CGFloat {
        expandedRatio.map { min(width / max($0, 0.01), 420) } ?? 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let row = subviews[0].sizeThatFits(.init(width: proposal.width, height: nil))
        let width = proposal.width ?? row.width
        return CGSize(width: width, height: row.height + (expandedRatio == nil ? 0 : spacing + expandedHeight(width)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let row = ProposedViewSize(width: bounds.width, height: nil)
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: row)
        let height = expandedHeight(bounds.width)
        let center = expandedRatio == nil
            ? CGPoint(x: bounds.maxX - canvas.width / 2, y: bounds.minY + subviews[0].sizeThatFits(row).height / 2)
            : CGPoint(x: bounds.midX, y: bounds.maxY - height / 2)
        let size = expandedRatio == nil ? thumbnail : CGSize(width: bounds.width, height: height)
        subviews[1].place(at: center, anchor: .center, proposal: ProposedViewSize(size))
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
