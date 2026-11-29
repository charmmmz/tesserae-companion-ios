import SwiftUI
import TesseraeKit
import UIKit

enum DashboardBrowseOrder {
    static func sorted<Item: Identifiable>(_ items: [Item], preferredIDs: [String], name: (Item) -> String) -> [Item]
    where Item.ID == String {
        var ranking: [String: Int] = [:]
        for id in preferredIDs where ranking[id] == nil { ranking[id] = ranking.count }
        return items.sorted { lhs, rhs in
            let leftRank = ranking[lhs.id] ?? Int.max
            let rightRank = ranking[rhs.id] ?? Int.max
            if leftRank != rightRank { return leftRank < rightRank }
            let result = name(lhs).localizedStandardCompare(name(rhs))
            return result == .orderedSame ? lhs.id < rhs.id : result == .orderedAscending
        }
    }

    static func moving(_ id: String, in ids: [String], to index: Int) -> [String]? {
        guard let source = ids.firstIndex(of: id) else { return nil }
        var updated = ids
        updated.remove(at: source)
        updated.insert(id, at: min(max(0, index), updated.count))
        return updated
    }
}

struct DashboardBrowseDisplay: Identifiable {
    let id: String
    let name: String
    let panel: PanelProfile
    var iconName: String? = nil
}

enum DashboardBrowseScope {
    case display(DashboardBrowseDisplay)
    case shared
    case unassigned

    var id: String {
        switch self {
        case let .display(display): "display-\(display.id)"
        case .shared: "shared"
        case .unassigned: "unassigned"
        }
    }

    var title: String {
        switch self {
        case let .display(display): display.name
        case .shared: String(localized: "Shared Displays")
        case .unassigned: String(localized: "Unassigned")
        }
    }

    var subtitle: String? {
        switch self {
        case .display: nil
        case .shared: String(localized: "Dashboards bound to multiple displays")
        case .unassigned: String(localized: "Not bound to an available display")
        }
    }

    var symbol: String {
        switch self {
        case let .display(display):
            display.panel.height > display.panel.width ? "rectangle.portrait.inset.filled" : "rectangle.inset.filled"
        case .shared: "rectangle.3.group.fill"
        case .unassigned: "rectangle.badge.xmark"
        }
    }

    func targetDescription(_ names: [String]) -> String? {
        switch self {
        case .display: nil
        case .shared: names.joined(separator: ", ")
        case .unassigned: String(localized: "No displays")
        }
    }

    var showsTargetPicker: Bool {
        if case .display = self { return false }
        return true
    }

    func pushTargets<Target: Identifiable>(
        _ available: [Target], assignedIDs: Set<String>, canAssign: Bool = false
    ) -> [Target] where Target.ID == String {
        switch self {
        case let .display(display): available.filter { $0.id == display.id }
        case .shared: available.filter { assignedIDs.contains($0.id) }
        case .unassigned: canAssign ? available : []
        }
    }

    @ViewBuilder var icon: some View {
        if case let .display(display) = self {
            PhosphorIcon(name: display.iconName, size: 18, color: TesseraeTheme.accent, fallbackSystemName: symbol)
        } else {
            Image(systemName: symbol).font(.subheadline.weight(.semibold))
        }
    }
}

struct DashboardBrowseSection<Item: Identifiable>: Identifiable where Item.ID == String {
    let scope: DashboardBrowseScope
    let items: [Item]
    var id: String { scope.id }

    static func sections(
        items: [Item],
        displays: [DashboardBrowseDisplay],
        search: String,
        name: (Item) -> String,
        assign: (Item) -> Set<String>
    ) -> [Self] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let availableIDs = Set(displays.map(\.id))
        let matching = items.filter { term.isEmpty || name($0).localizedStandardContains(term) }
            .map { (item: $0, targets: assign($0).intersection(availableIDs)) }
        var sections = displays.compactMap { display -> Self? in
            let assigned = matching.filter { $0.targets.contains(display.id) }.map(\.item)
            guard !assigned.isEmpty else { return nil }
            return Self(scope: .display(display), items: assigned)
        }
        let shared = matching.filter { $0.targets.count > 1 }.map(\.item)
        if !shared.isEmpty { sections.append(Self(scope: .shared, items: shared)) }
        let unassigned = matching.filter { $0.targets.isEmpty }.map(\.item)
        if !unassigned.isEmpty { sections.append(Self(scope: .unassigned, items: unassigned)) }
        return sections
    }
}

struct DashboardBrowseRowContext {
    let occurrence: DashboardOccurrenceID
    let scope: DashboardBrowseScope
    let isExpanded: Bool
    let togglePreview: () -> Void
}

struct DashboardBrowseNavigation<Content: View, Detail: View>: View {
    @Binding var query: String
    @Binding var selection: String?
    @Binding var layout: DashboardLayoutMode
    let isActive: Bool
    let isPushPresented: Bool
    var showsCloudBadge = false
    @ViewBuilder let content: () -> Content
    @ViewBuilder let detail: (String) -> Detail
    @FocusState private var searchFocused: Bool

    private var title: String {
        let name = String(localized: "Dashboards")
        return showsCloudBadge ? name + " ☁︎" : name
    }

    var body: some View {
        NavigationStack {
            content()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.large)
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Dashboards")
                .searchFocused($searchFocused)
                .scrollDismissesKeyboard(.interactively)
                .toolbar {
                    TesseraeRootToolbar {
                        DashboardLayoutToggle(mode: $layout)
                    }
                }
                .navigationDestination(item: $selection, destination: detail)
        }
        .onChange(of: selection) { _, id in
            if id != nil { searchFocused = false }
        }
        .onChange(of: isPushPresented) { _, presented in
            if presented { searchFocused = false }
        }
        .onChange(of: isActive) { _, active in
            if !active { searchFocused = false }
        }
    }
}

struct DashboardBrowseGrid<Item: Identifiable, Card: View, DragIcon: View>: View where Item.ID == String {
    let sections: [DashboardBrowseSection<Item>]
    let orderedIDs: [String]
    let query: String
    let layout: DashboardLayoutMode
    let collapsedSections: Set<String>
    let sectionIdentifier: (String) -> String
    let setCollapsed: (String, Bool) -> Void
    let move: (String, Int) -> Void
    let name: (Item) -> String
    @ViewBuilder let dragIcon: (Item) -> DragIcon
    @ViewBuilder let card: (Item, DashboardBrowseRowContext) -> Card

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var dragged: DashboardOccurrenceID?
    @State private var dropTarget: DashboardOccurrenceID?
    @State private var expanded: DashboardOccurrenceID?
    @State private var hapticEvent = TesseraeHapticEvent()

    private var searchTerm: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isSearching: Bool { !searchTerm.isEmpty }

    var body: some View {
        Group {
            if isSearching, !orderedIDs.isEmpty, sections.isEmpty {
                ContentUnavailableView.search(text: searchTerm)
                    .accessibilityIdentifier("dashboard-search-empty")
            } else {
                grid
            }
        }
        .onChange(of: query) {
            endDrag()
            expanded = nil
        }
        .onChange(of: layout) { expanded = nil }
        .onChange(of: dynamicTypeSize) { endDrag() }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in endDrag() }
        .tesseraeHapticFeedback(trigger: hapticEvent)
    }

    private var grid: some View {
        LazyVGrid(
            columns: layout.columns(horizontalSizeClass: horizontalSizeClass, dynamicTypeSize: dynamicTypeSize),
            alignment: .leading,
            spacing: 10
        ) {
            ForEach(sections) { section in
                let collapsed = !isSearching && collapsedSections.contains(section.id)
                Section {
                    if !collapsed {
                        ForEach(section.items) { item in
                            let occurrence = DashboardOccurrenceID(sectionID: section.id, dashboardID: item.id)
                            let context = DashboardBrowseRowContext(
                                occurrence: occurrence, scope: section.scope, isExpanded: expanded == occurrence
                            ) {
                                withAnimation(.smooth(duration: 0.28)) {
                                    expanded = expanded == occurrence ? nil : occurrence
                                }
                            }
                            reorderableCard(item, context: context)
                                .animation(.spring(response: 0.28, dampingFraction: 0.82), value: orderedIDs)
                        }
                    }
                } header: {
                    DashboardSectionHeader(
                        title: section.scope.title, subtitle: section.scope.subtitle, count: section.items.count,
                        isCollapsed: collapsed, canCollapse: !isSearching, minimumHeight: 44, icon: section.scope.icon
                    ) {
                        toggleSection(section.id, isCollapsed: collapsed)
                    }
                    .accessibilityIdentifier(sectionIdentifier(section.id))
                    .padding(.top, 10)
                }
            }
        }
    }

    private func toggleSection(_ id: String, isCollapsed: Bool) {
        guard !isSearching else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if !isCollapsed, expanded?.sectionID == id { expanded = nil }
            setCollapsed(id, !isCollapsed)
        }
    }

    @ViewBuilder private func reorderableCard(_ item: Item, context: DashboardBrowseRowContext) -> some View {
        if isSearching {
            card(item, context)
        } else {
            card(item, context)
                .accessibilityHint("Long press and drag to reorder within this section.")
                .onDrag {
                    dragged = context.occurrence
                    return NSItemProvider(object: item.id as NSString)
                } preview: {
                    ReorderDragPreview(title: name(item)) { dragIcon(item) }
                        .onDisappear { endDrag() }
                }
                .dropDestination(for: String.self) { items, _ in
                    defer { endDrag() }
                    return items.first != nil
                } isTargeted: { targeted in
                    updateDropTarget(context.occurrence, targeted: targeted)
                }
                .overlay {
                    if dropTarget == context.occurrence {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(TesseraeTheme.accent.opacity(0.8), lineWidth: 2)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
        }
    }

    private func updateDropTarget(_ target: DashboardOccurrenceID, targeted: Bool) {
        guard !isSearching else { return }
        guard targeted else {
            if dropTarget == target {
                withAnimation(.easeOut(duration: 0.12)) { dropTarget = nil }
            }
            return
        }
        guard let source = dragged, source.sectionID == target.sectionID else { return }
        withAnimation(.easeInOut(duration: 0.15)) { dropTarget = target }
        guard source.dashboardID != target.dashboardID,
              let targetIndex = orderedIDs.firstIndex(of: target.dashboardID) else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            move(source.dashboardID, targetIndex)
            hapticEvent.trigger(.rigidImpact)
        }
    }

    private func endDrag() {
        withAnimation(.easeOut(duration: 0.12)) {
            dragged = nil
            dropTarget = nil
        }
    }
}

struct DashboardBrowseCard<Icon: View, Push: View>: View {
    struct Identifiers {
        let title: String
        let openSettings: String
        let openListRow: String
        let preview: String
        let previewButton: String
        let expandedPreview: String
    }

    let name: String
    let kind: String
    let targets: String?
    let layout: DashboardLayoutMode
    let context: DashboardBrowseRowContext
    let identifiers: Identifiers
    let previewState: PreviewImageState?
    let previewPanel: PanelProfile?
    let placeholderSymbol: String
    var cachesDecodedImage = true
    let open: () -> Void
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder let push: () -> Push

    private let canvasSize = CGSize(width: 112, height: 118)

    var body: some View {
        VStack(alignment: .leading, spacing: layout == .cards && context.isExpanded ? 14 : 0) {
            if layout == .cards {
                let image = previewState?.data.flatMap(UIImage.init(data:))
                DashboardCardRow {
                    identityIcon
                } details: {
                    DashboardBrowseCardDetails(
                        name: name, kind: kind, targetDescription: targets, titleID: identifiers.title,
                        openID: identifiers.openSettings, open: open, push: push
                    )
                } preview: {
                    DashboardBrowsePreviewButton(
                        name: name, identifier: identifiers.previewButton, canExpand: image != nil,
                        isExpanded: context.isExpanded, toggle: context.togglePreview
                    ) { thumbnail }
                }
                if context.isExpanded, let image {
                    DashboardExpandedPreview(image: image, name: name, identifier: identifiers.expandedPreview)
                        .transition(.opacity)
                }
            } else {
                DashboardBrowseListRow(
                    name: name, subtitle: [kind, targets].compactMap { $0 }.joined(separator: " · "),
                    titleID: identifiers.title, openID: identifiers.openListRow
                ) { identityIcon } open: { open() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tesseraeCard()
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(.dragPreview, RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var identityIcon: some View {
        icon()
            .frame(width: 36, height: 36)
            .background(TesseraeTheme.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }

    private var thumbnail: some View {
        let size = previewPanel?.fittedPreviewSize(maxWidth: canvasSize.width, maxHeight: canvasSize.height)
        return ZStack {
            Color.clear
            PreviewArtwork(
                state: previewState, placeholderSystemName: placeholderSymbol,
                placeholderLabel: "Dashboard preview placeholder",
                imageLabel: "Cached visual preview for \(name)",
                accessibilityIdentifier: identifiers.preview,
                cachesDecodedImage: cachesDecodedImage
            )
            .frame(width: size.map { CGFloat($0.width) } ?? canvasSize.width,
                   height: size.map { CGFloat($0.height) } ?? canvasSize.height)
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
    }
}
