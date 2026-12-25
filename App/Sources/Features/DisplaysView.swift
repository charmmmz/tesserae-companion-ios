import SwiftUI
import TesseraeKit
import UIKit
import Observation

private struct DisplayPreviewRefreshID: Hashable {
    let generation: Int
    let hasPendingRender: Bool?
    let nativePreview: NativePanelPreview?
    let lastSeenAt: Date?
}

// Keep only the identity of the tapped card. Cloud detail must fetch its own frame.
struct DisplaySelection {
    let id: String
    let previewSourceID: String?

    init(id: String, sizeClass: UserInterfaceSizeClass?, preview: Data?) {
        self.id = id
        previewSourceID = sizeClass == .compact && preview.flatMap(UIImage.init(data:)) != nil ? id : nil
    }
}

struct DisplaysView: View {
    @Environment(NearbyDeviceManager.self) private var nearby
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var draggedDisplayID: String?
    @State private var reorderMotion = DisplayReorderMotion()
    @State private var transientDisplayOrderIDs: [String]?
    @State private var displayCardSizes: [String: CGSize] = [:]
    @State private var dragStartFrames: [String: CGRect] = [:]
    @State private var dragStartOrderIDs: [String] = []
    @State private var lastReorderedIndex: Int?
    @State private var selection: DisplaySelection?
    @State private var previewTransition = PreviewTransition()
    @State private var preferredColumn: NavigationSplitViewColumn = .sidebar
    @State private var lineupsPresented = false
    @State private var hapticEvent = TesseraeHapticEvent()
    private let displayCardSpacing: CGFloat = 14

    let isActive: Bool

    private var shouldAutoRefresh: Bool {
        isActive && !lineupsPresented && scenePhase == .active
    }

    private var usesCompactOfflineHeader: Bool {
        model.connectionHealth == .restoring || model.connectionHealth == .offline
    }

    private var displayedDisplays: [DisplaySummary] {
        guard let transientDisplayOrderIDs else {
            return model.sortedDisplays
        }

        let displaysByID = Dictionary(
            uniqueKeysWithValues: model.displays.map { ($0.id, $0) }
        )
        let ordered = transientDisplayOrderIDs.compactMap { displaysByID[$0] }
        let orderedIDs = Set(ordered.map(\.id))
        return ordered + model.sortedDisplays.filter { !orderedIDs.contains($0.id) }
    }

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $preferredColumn) {
            displayList
                .tesseraeMessageCenter()
                .navigationTitle("Displays")
                .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 440)
        } detail: {
            NavigationStack {
                if let display = model.displays.first(where: { $0.id == selection?.id }) {
                    DisplayDetailView(display: display)
                        .id(display.id)
                } else {
                    ContentUnavailableView("Select a Display", systemImage: "display")
                        .tesseraeScreenBackground()
                }
            }
            .lineupDestinations()
            .previewNavigationTransition(
                sourceID: horizontalSizeClass == .compact ? selection?.previewSourceID : nil,
                in: previewTransition
            )
        }
        .navigationSplitViewStyle(.balanced)
        .tesseraeScreenBackground()
    }

    @ViewBuilder
    private var displayList: some View {
        let displays = displayedDisplays
        let displayOrder = displays.map(\.id)

        ScrollView {
            LazyVStack(spacing: displayCardSpacing) {
                ForEach(displays) { display in
                    displayRow(display, displayOrder: displayOrder)
                }
            }
            .padding(16)
            .animation(
                reduceMotion ? nil : .easeInOut(duration: 0.18),
                value: displayOrder
            )
        }
        .coordinateSpace(name: "displays-scroll")
        .scrollDisabled(draggedDisplayID != nil)
        .overlay {
            GeometryReader { _ in
                if
                    let draggedDisplayID,
                    let display = model.displays.first(
                        where: { $0.id == draggedDisplayID }
                    ),
                    let origin = dragStartFrames[draggedDisplayID]
                {
                    LiftedDisplayCard(
                        display: display,
                        preview: model.displayPreviews[display.id],
                        origin: origin,
                        motion: reorderMotion
                    )
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                }
            }
        }
        .overlay {
            if model.displays.isEmpty &&
                (model.isRefreshing || model.isRestoringConnection || model.activeOperationIDs.contains("pair")) {
                ProgressView("Loading displays…")
            } else if model.displays.isEmpty {
                ContentUnavailableView {
                    Label("No Displays", systemImage: "rectangle.slash")
                } description: {
                    Text("No displays were returned by this Tesserae server.")
                } actions: {
                    Button("Refresh") {
                        Task { await model.refreshDisplays() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(TesseraeTheme.accentFill)
                    .foregroundStyle(.white)
                }
            }
        }
        .refreshable {
            await model.refreshDisplays()
        }
        .navigationDestination(isPresented: $lineupsPresented) {
            LineupsView(isActive: isActive && lineupsPresented)
                .lineupDestinations()
                .toolbar {
                    if horizontalSizeClass == .regular {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Displays", systemImage: "chevron.backward") {
                                lineupsPresented = false
                            }
                            .labelStyle(.iconOnly)
                            .accessibilityIdentifier("lineups-back-to-displays")
                        }
                    }
                }
        }
        .task(id: shouldAutoRefresh) {
            guard shouldAutoRefresh else { return }

            await model.refreshDisplays(
                showErrors: false,
                saveSnapshot: false
            )
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(15))
                } catch {
                    return
                }
                guard draggedDisplayID == nil else { continue }
                await model.refreshDisplays(
                    showErrors: false,
                    saveSnapshot: false
                )
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
            cancelDisplayDrag()
        }
        .onDisappear { cancelDisplayDrag() }
        .toolbar {
            TesseraeRootToolbar(
                showsGlobalActions: horizontalSizeClass == .compact || selection == nil
            ) {
                if model.supportsLineups {
                    manageLineupsButton
                }
            }
        }
        .tesseraeScreenBackground()
        .tesseraeHapticFeedback(trigger: hapticEvent)
    }

    private var manageLineupsButton: some View {
        Button {
            lineupsPresented = true
        } label: {
            Label {
                Text("Manage Lineups")
            } icon: {
                PhosphorIcon(name: "monitor-play", size: TesseraeActionMetrics.iconSize)
            }
        }
        .accessibilityLabel("Manage Lineups")
        .accessibilityIdentifier("manage-lineups")
        .accessibilityHint("Opens Lineups and controls.")
    }

    private func displayCardButton(
        _ display: DisplaySummary,
        displayOrder: [String]
    ) -> some View {
        Button {
            lineupsPresented = false
            let preview = localState(display).preview ?? model.displayPreviews[display.id]
            selection = DisplaySelection(id: display.id, sizeClass: horizontalSizeClass, preview: preview?.data)
            preferredColumn = .detail
        } label: {
            DisplayCard(
                display: display,
                preview: model.displayPreviews[display.id],
                previewTransition: previewTransition
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("display-card-\(display.id)")
        .accessibilityAddTraits(.isButton)
        // Reordering needs size only; the recognizer supplies the current origin.
        // Tracking scroll-relative frames here invalidated the list on every scroll tick.
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            displayCardSizes[display.id] = size
        }
        .opacity(draggedDisplayID == display.id ? 0 : 1)
        .overlay {
            if draggedDisplayID == display.id {
                RoundedRectangle(
                    cornerRadius: 16,
                    style: .continuous
                )
                .fill(TesseraeTheme.accent.opacity(0.07))
                .overlay {
                    RoundedRectangle(
                        cornerRadius: 16,
                        style: .continuous
                    )
                    .stroke(
                        TesseraeTheme.accent.opacity(0.4),
                        style: StrokeStyle(
                            lineWidth: 1.5,
                            dash: [6, 5]
                        )
                    )
                }
                .allowsHitTesting(false)
            }
        }
        .gesture(
            DisplayReorderLongPressGesture(
                onBegan: { currentOrigin in
                    beginDisplayDrag(
                        displayID: display.id,
                        displayOrder: displayOrder,
                        currentOrigin: currentOrigin
                    )
                },
                onChanged: { translation in
                    guard draggedDisplayID == display.id else {
                        return
                    }
                    reorderMotion.translation = translation
                    reorderMotion.didMove = reorderMotion.didMove
                        || abs(translation.height) > 2
                    updateLiveReorder(translation: translation)
                },
                onEnded: endDisplayDrag
            )
        )
    }

    private func localState(_ display: DisplaySummary) -> DisplayBluetoothPresentation {
        nearby.displayRecords.presentation(for: display, serverID: model.activeStorageID)
    }

    private func displayRow(
        _ display: DisplaySummary,
        displayOrder: [String]
    ) -> some View {
        displayCardButton(display, displayOrder: displayOrder)
            .accessibilityHint(
                "Tap for details. Long press and drag to reorder."
            )
            .accessibilityLabel(Text("\(display.name), \(localState(display).isBluetooth ? String(localized: "Bluetooth Mode") : display.freshnessLabel)"))
            .accessibilityValue(
                Text("Display \((displayOrder.firstIndex(of: display.id) ?? 0) + 1) of \(displayOrder.count)")
            )
            .accessibilityCustomContent(
                "Hardware",
                Text([display.hardwarePresentation.brand?.displayName,
                      display.hardwarePresentation.modelName].compactMap { $0 }.joined(separator: ", "))
            )
            .accessibilityCustomContent(
                AccessibilityCustomContentKey("Battery"),
                display.panel.isFullColour && !localState(display).hasBatteryReading
                    ? nil : Text(localState(display).batteryText)
            )
            .accessibilityCustomContent("Connection", Text(localState(display).isBluetooth
                ? String(localized: "Bluetooth") : "Wi-Fi"))
            .accessibilityCustomContent(
                "Status",
                Text(localState(display).isBluetooth ? String(localized: "Bluetooth Mode") : display.isWaitingForFrame
                     ? String(localized: "Waiting for display refresh")
                     : display.freshnessLabel)
            )
            .accessibilityActions {
                if let index = displayOrder.firstIndex(of: display.id) {
                    if index > 0 {
                        Button("Move Up") {
                            moveDisplayForAccessibility(display, to: index - 1)
                        }
                    }
                    if index < displayOrder.count - 1 {
                        Button("Move Down") {
                            moveDisplayForAccessibility(display, to: index + 1)
                        }
                    }
                }
            }
            .task(
                id: display.previewRefreshID(
                    generation: model.displayPreviewGeneration
                )
            ) {
                await model.loadDisplayPreview(display)
            }
    }

    private func moveDisplayForAccessibility(_ display: DisplaySummary, to index: Int) {
        guard draggedDisplayID == nil else { return }
        model.moveDisplay(display.id, to: index)
        hapticEvent.trigger(.selection)
        UIAccessibility.post(
            notification: .announcement,
            argument: String(localized: "\(display.name), display \(index + 1) of \(model.displays.count)")
        )
    }

    private func beginDisplayDrag(
        displayID: String,
        displayOrder: [String],
        currentOrigin: CGPoint
    ) {
        guard
            draggedDisplayID == nil,
            let sourceIndex = displayOrder.firstIndex(of: displayID),
            let sourceSize = displayCardSizes[displayID]
                ?? displayCardSizes.values.first
        else { return }

        // Build ordered slots around the exact origin reported by the recognizer.
        let slotStride = sourceSize.height + displayCardSpacing
        let correctedFrames = Dictionary(
            uniqueKeysWithValues: displayOrder.enumerated().map { index, id in
                let offset = CGFloat(index - sourceIndex) * slotStride
                return (
                    id,
                    CGRect(
                        x: currentOrigin.x,
                        y: currentOrigin.y + offset,
                        width: sourceSize.width,
                        height: sourceSize.height
                    )
                )
            }
        )

        draggedDisplayID = displayID
        dragStartFrames = correctedFrames
        dragStartOrderIDs = displayOrder
        transientDisplayOrderIDs = displayOrder
        reorderMotion.reset()
        lastReorderedIndex = sourceIndex
        hapticEvent.trigger(.lightImpact)
    }

    private func updateLiveReorder(translation: CGSize) {
        guard
            let sourceID = draggedDisplayID,
            let sourceFrame = dragStartFrames[sourceID],
            let sourceIndex = dragStartOrderIDs.firstIndex(of: sourceID)
        else {
            return
        }

        let draggedCenterY = sourceFrame.midY + translation.height
        let slots = dragStartOrderIDs.enumerated().compactMap {
            index, id -> (index: Int, frame: CGRect)? in
            guard let frame = dragStartFrames[id] else { return nil }
            return (index, frame)
        }

        guard let targetIndex = slots.min(by: {
                abs($0.frame.midY - draggedCenterY)
                    < abs($1.frame.midY - draggedCenterY)
            })?.index
        else {
            return
        }

        guard targetIndex != lastReorderedIndex else { return }

        if
            let lastReorderedIndex,
            let lastFrame = dragStartFrames[dragStartOrderIDs[lastReorderedIndex]],
            let targetFrame = dragStartFrames[dragStartOrderIDs[targetIndex]]
        {
            let midpoint = (lastFrame.midY + targetFrame.midY) / 2
            let hysteresis = min(
                18,
                abs(lastFrame.midY - targetFrame.midY) * 0.1
            )
            if targetIndex < lastReorderedIndex {
                guard draggedCenterY < midpoint - hysteresis else { return }
            } else {
                guard draggedCenterY > midpoint + hysteresis else { return }
            }
        }

        var order = dragStartOrderIDs
        order.remove(at: sourceIndex)
        order.insert(sourceID, at: min(targetIndex, order.count))
        guard order != transientDisplayOrderIDs else { return }

        lastReorderedIndex = targetIndex
        transientDisplayOrderIDs = order
        hapticEvent.trigger(.selection)
    }

    private func endDisplayDrag() {
        if let sourceID = draggedDisplayID,
           let finalIndex = transientDisplayOrderIDs?.firstIndex(of: sourceID)
        {
            model.moveDisplay(sourceID, to: finalIndex)
            if reorderMotion.didMove {
                hapticEvent.trigger(.rigidImpact)
            }
        }
        cancelDisplayDrag()
    }

    private func cancelDisplayDrag() {
        draggedDisplayID = nil
        reorderMotion.reset()
        transientDisplayOrderIDs = nil
        dragStartFrames = [:]
        dragStartOrderIDs = []
        lastReorderedIndex = nil
    }
}

@Observable
private final class DisplayReorderMotion {
    var translation: CGSize = .zero
    var didMove = false

    func reset() {
        translation = .zero
        didMove = false
    }
}

private struct LiftedDisplayCard: View {
    let display: DisplaySummary
    let preview: PreviewImageState?
    let origin: CGRect
    let motion: DisplayReorderMotion

    var body: some View {
        DisplayCard(display: display, preview: preview)
            .frame(width: origin.width, height: origin.height)
            .drawingGroup()
            .scaleEffect(1.015)
            .shadow(
                color: .black.opacity(0.18),
                radius: 14,
                y: 7
            )
            .position(
                x: origin.midX,
                y: origin.midY + motion.translation.height
            )
    }
}

private struct DisplayReorderLongPressGesture: UIGestureRecognizerRepresentable {
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var startLocation: CGPoint?
        var didBegin = false

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // A card tap can open details only if its long press failed.
            otherGestureRecognizer is UITapGestureRecognizer
        }
    }

    let onBegan: (CGPoint) -> Void
    let onChanged: (CGSize) -> Void
    let onEnded: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(
        context: Context
    ) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.35
        recognizer.allowableMovement = 10
        // Once a long press starts reordering, its release must not activate
        // the card's details button. Short taps still pass through normally.
        recognizer.cancelsTouchesInView = true
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(
        _ recognizer: UILongPressGestureRecognizer,
        context: Context
    ) {
        let location = context.converter.location(
            in: .named("displays-scroll")
        )
        let localLocation = context.converter.localLocation

        switch recognizer.state {
        case .began:
            context.coordinator.startLocation = location
            context.coordinator.didBegin = true
            onBegan(
                CGPoint(
                    x: location.x - localLocation.x,
                    y: location.y - localLocation.y
                )
            )
        case .changed:
            guard let startLocation = context.coordinator.startLocation else {
                return
            }
            onChanged(
                CGSize(
                    width: location.x - startLocation.x,
                    height: location.y - startLocation.y
                )
            )
        case .ended, .cancelled:
            guard context.coordinator.didBegin else { return }
            context.coordinator.startLocation = nil
            context.coordinator.didBegin = false
            onEnded()
        default:
            break
        }
    }
}

struct DisplayCardLayout<Details: View, Preview: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ViewBuilder let details: () -> Details
    @ViewBuilder let preview: (CGSize) -> Preview

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        let canvasSize = dynamicTypeSize.isAccessibilitySize
            ? CGSize(width: 224, height: 236)
            : CGSize(width: 112, height: 118)

        layout {
            details().frame(maxWidth: .infinity, alignment: .leading)
            preview(canvasSize)
        }
        .tesseraeCard()
    }
}

struct DisplayPreviewCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .tesseraeCard()
    }
}

struct DisplayDetailCard<Content: View>: View {
    let title: LocalizedStringKey
    let systemImage: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: systemImage).font(.headline)
            content
        }
        .tesseraeCard()
    }
}

struct DisplayDetailRow<Value: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let value: Value

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            value.multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity)
    }
}

struct DisplayCardDetails: View {
    let name: String
    let hardware: DisplayHardwarePresentation
    let panel: PanelProfile
    let local: DisplayBluetoothPresentation
    let metricsIdentifier: String
    let fallbackIcon: String
    var canonicalIcon: String?
    var freshness: DisplayFreshness?
    var lastSeenAt: Date?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 8) {
                identityIcon
                Text(name)
                    .font(.headline)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
            }

            DisplayHardwareBadge(presentation: hardware)

            let metrics = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 12))
            metrics {
                if !panel.isFullColour || local.hasBatteryReading {
                    Label(local.batteryText, systemImage: local.batterySymbolName)
                        .labelStyle(.titleAndIcon)
                }
                if local.isBluetooth {
                    BluetoothModeLabel(compact: true)
                } else if freshness != nil {
                    Label("Wi-Fi", systemImage: "wifi").labelStyle(.titleAndIcon)
                } else if let lastSeenAt {
                    Label {
                        Text(lastSeenAt, format: .relative(presentation: .numeric, unitsStyle: .abbreviated))
                    } icon: {
                        Image(systemName: "clock")
                    }
                    .labelStyle(.titleAndIcon)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier(metricsIdentifier)
        }
    }

    private var identityIcon: some View {
        let status = local.isBluetooth ? String(localized: "Bluetooth Mode") : freshness?.label
        let statusColor = local.isBluetooth ? TesseraeTheme.info : freshness?.color
        return ZStack(alignment: .bottomTrailing) {
            PhosphorIcon(name: canonicalIcon, size: 19, fallbackSystemName: fallbackIcon)
            if let statusColor {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                    .overlay { Circle().stroke(TesseraeTheme.surface, lineWidth: 1.5) }
                    .offset(x: 2, y: 2)
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status ?? "")
        .accessibilityHidden(status == nil)
    }
}

struct DisplayCardPreview<Artwork: View>: View {
    let displayID: String
    let panel: PanelProfile
    let canvasSize: CGSize
    let previewTransition: PreviewTransition?
    let previewData: Data?
    var isPending = false
    @ViewBuilder let artwork: () -> Artwork
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let size = panel.fittedPreviewSize(maxWidth: canvasSize.width, maxHeight: canvasSize.height)
        ZStack(alignment: .topTrailing) {
            if let previewTransition {
                artwork().previewSource(displayID, in: previewTransition, data: previewData)
            } else {
                artwork()
            }
            if isPending {
                PendingRenderGlyph()
                    .offset(x: 6, y: -6)
                    .transition(.scale(scale: 0.75).combined(with: .opacity))
                    .accessibilityElement()
                    .accessibilityLabel("Waiting for display refresh")
                    .accessibilityHint("A frame is queued. Device collection and screen appearance are not confirmed.")
                    .accessibilityIdentifier("display-pending-indicator-\(displayID)")
            }
        }
        .frame(width: CGFloat(size.width), height: CGFloat(size.height))
        .frame(width: canvasSize.width, height: canvasSize.height)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: isPending)
    }
}

private struct DisplayCard: View {
    @Environment(AppModel.self) private var model
    @Environment(NearbyDeviceManager.self) private var nearby
    let display: DisplaySummary
    let preview: PreviewImageState?
    var previewTransition: PreviewTransition?

    var body: some View {
        let local = nearby.displayRecords.presentation(for: display, serverID: model.activeStorageID)
        let panel = local.usesLocalPreview ? display.panel : display.previewPanel
        let isWaiting = display.isWaitingForFrame && !local.isBluetooth && !local.usesLocalPreview
        DisplayCardLayout {
            DisplayCardDetails(name: display.name, hardware: display.hardwarePresentation, panel: panel, local: local,
                metricsIdentifier: "display-metrics-\(display.id)", fallbackIcon: panel.cardPreviewSymbol,
                canonicalIcon: display.canonicalIconName, freshness: display.freshness)
        } preview: { canvasSize in
            DisplayCardPreview(displayID: display.id, panel: panel, canvasSize: canvasSize,
                               previewTransition: previewTransition, previewData: (local.preview ?? preview)?.data, isPending: isWaiting) {
                PreviewArtwork(
                    state: local.preview ?? preview,
                    placeholderSystemName: panel.cardPreviewSymbol,
                    placeholderLabel: panel.displayPlaceholderLabel,
                    imageLabel: local.usesLocalPreview ? String(localized: "Last Bluetooth Send") : String(localized: "Server preview for \(display.name)"),
                    accessibilityIdentifier: "display-preview-\(display.id)",
                    placeholderDetail: panel.resolutionLabel
                )
            }
        }
    }
}

private struct PendingRenderGlyph: View {
    var body: some View {
        Image(systemName: "clock.arrow.circlepath")
            .font(.caption2.weight(.bold))
            .foregroundStyle(TesseraeTheme.warning)
            .frame(width: 26, height: 26)
            .background(.regularMaterial, in: Circle())
            .overlay {
                Circle()
                    .stroke(TesseraeTheme.warning.opacity(0.45), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.14), radius: 4, y: 2)
    }
}

private struct LineupDestinationModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.navigationDestination(for: LineupRoute.self) { route in
            LineupRouteDestination(route: route)
        }
    }
}

private struct LineupRouteDestination: View {
    @Environment(AppModel.self) private var model
    let route: LineupRoute

    var body: some View {
        switch route {
        case let .lineup(id, displayID):
            LineupDetailView(lineupID: id, originatingDisplayID: displayID)
        case let .display(id):
            if let display = model.displays.first(where: { $0.id == id }) {
                DisplayDetailView(display: display)
            } else {
                ContentUnavailableView {
                    Label("Display Unavailable", systemImage: "display")
                } description: {
                    Text("This display is no longer returned by the server.")
                } actions: {
                    Button("Refresh") { Task { await model.refreshDisplays() } }
                }
                .tesseraeScreenBackground()
            }
        }
    }
}

extension View {
    func lineupDestinations() -> some View { modifier(LineupDestinationModifier()) }
}

struct DisplayDetailView: View {
    @Environment(NearbyDeviceManager.self) private var nearby
    private var local: DisplayBluetoothPresentation {
        nearby.displayRecords.presentation(for: currentDisplay, serverID: model.activeStorageID)
    }
    private struct UpdateAnchor: Equatable {
        let eventID: String
        let start: Date
        let end: Date
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var updateAnchor: UpdateAnchor?
    let display: DisplaySummary

    private var currentDisplay: DisplaySummary {
        model.displays.first(where: { $0.id == display.id }) ?? display
    }

    private var showsNativePanel: Bool {
        currentDisplay.nativePreview != nil && !local.usesLocalPreview
    }

    private var previewPanel: PanelProfile {
        local.usesLocalPreview ? currentDisplay.panel : currentDisplay.previewPanel
    }

    private var currentScreenTitle: String {
        if showsNativePanel { return String(localized: "Native Screen") }
        return local.isBluetooth && !local.usesLocalPreview
            ? String(localized: "Last Server Preview") : String(localized: "Current Screen")
    }

    private var currentImageLabel: String {
        if local.usesLocalPreview { return String(localized: "Last Bluetooth Send") }
        if showsNativePanel { return currentScreenTitle }
        return String(localized: "Last-served device preview for \(currentDisplay.name)")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                screenCarouselCard

                if model.supportsDeviceTimeline, !local.isBluetooth {
                    nextUpdateCard
                }

                DisplayConnectionPowerCard(
                    deviceID: currentDisplay.id, panel: currentDisplay.panel, bluetooth: local, freshness: currentDisplay.freshness,
                    lastSeenAt: currentDisplay.lastSeenAt, signal: currentDisplay.rssiDBM.map { "\($0) dBm" }
                )
                DisplayDeviceDetails(deviceID: currentDisplay.id, kind: currentDisplay.kind,
                    panel: currentDisplay.panel, firmwareVersion: local.firmwareVersion)
            }
            .padding(16)
        }
        .tesseraeAvoidFloatingSend()
        .navigationTitle(currentDisplay.name)
        .tesseraeMessageCenter()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            TesseraeRootToolbar {
                EmptyView()
            }
        }
        .task(
            id: currentDisplay.previewRefreshID(
                generation: model.displayPreviewGeneration
            )
        ) {
            await model.loadDisplayPreview(currentDisplay)
        }
        .task(id: currentDisplay.pendingScreen?.revision) {
            await model.loadPendingDisplayPreview(currentDisplay)
        }
        .task(id: "\(currentDisplay.id)|\(model.supportsDeviceTimeline)|\(model.connectionRevision)") {
            await model.refreshDeviceUpcoming(displayID: currentDisplay.id)
        }
        .task(id: nextUpcomingEvent?.id) {
            if let event = nextUpcomingEvent {
                let needsReanchor: Bool
                if let anchor = updateAnchor {
                    needsReanchor = abs(
                        anchor.end.timeIntervalSince(event.scheduledAt)
                    ) > 30
                } else {
                    needsReanchor = true
                }
                if needsReanchor {
                    updateAnchor = UpdateAnchor(
                        eventID: event.id,
                        start: Date(),
                        end: event.scheduledAt
                    )
                } else if let anchor = updateAnchor,
                          anchor.eventID != event.id
                {
                    updateAnchor = UpdateAnchor(
                        eventID: event.id,
                        start: anchor.start,
                        end: anchor.end
                    )
                }
            }
            guard let scheduledAt = nextUpcomingEvent?.scheduledAt else { return }
            let delay = scheduledAt.timeIntervalSinceNow
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay + 1))
            }
            while !Task.isCancelled {
                await model.refreshDeviceUpcoming(displayID: currentDisplay.id)
                guard
                    let event = model.deviceUpcomingResponses[currentDisplay.id]?
                        .events.first,
                    event.scheduledAt.timeIntervalSinceNow <= 10
                else {
                    break
                }
                try? await Task.sleep(for: .seconds(15))
            }
        }
        .onChange(of: currentDisplay.lastSeenAt) { _, _ in
            Task {
                await model.refreshDeviceUpcoming(displayID: currentDisplay.id)
            }
        }
        .refreshable {
            await model.refreshDisplays(showErrors: false)
            await model.refreshDeviceUpcoming(displayID: currentDisplay.id)
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            Task {
                await model.refreshDeviceUpcoming(displayID: currentDisplay.id)
            }
        }
        .tesseraeScreenBackground()
    }

    private var upcomingResponse: DeviceUpcomingResponse? {
        model.deviceUpcomingResponses[currentDisplay.id]
    }

    private var nextUpcomingEvent: DeviceUpcomingEvent? {
        upcomingResponse?.events.first
    }

    @ViewBuilder
    private var nextUpdateCard: some View {
        if let event = nextUpcomingEvent {
            DisplayNextInLineCard(displayID: currentDisplay.id) {
                DisplayNextUpdateContent(
                    name: upcomingTarget(event),
                    reason: upcomingReason(event),
                    scheduledAt: event.scheduledAt,
                    effect: event.effect,
                    certainty: event.certainty,
                    progress: updateAnchor.map { ($0.start, $0.end) }
                )

                if !upcomingQueue.isEmpty {
                    Divider()
                    upcomingQueueList
                }
            }
        } else if let error = model.deviceTimelineErrors[currentDisplay.id] {
            DisplayNextInLineCard(displayID: currentDisplay.id) {
                HStack(alignment: .center, spacing: 12) {
                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    Spacer(minLength: 8)

                    Button("Retry") {
                        Task {
                            await model.refreshDeviceUpcoming(
                                displayID: currentDisplay.id,
                                showErrors: true
                            )
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var upcomingQueue: [DeviceUpcomingEvent] {
        guard let response = upcomingResponse else { return [] }
        return Array(response.events.dropFirst().prefix(4))
    }

    private var upcomingQueueList: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(upcomingQueue.enumerated()), id: \.element.id) {
                index,
                event in
                HStack(spacing: 10) {
                    upcomingQueueIcon(for: event)
                        .frame(width: 18)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(upcomingTarget(event))
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        Text(upcomingReason(event))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    Text(
                        event.scheduledAt,
                        format: .dateTime.weekday(.abbreviated).hour().minute()
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                }

                if index < upcomingQueue.count - 1 {
                    Divider()
                }
            }
        }
        .accessibilityIdentifier("display-next-in-line-queue-\(currentDisplay.id)")
    }

    @ViewBuilder
    private func upcomingQueueIcon(for event: DeviceUpcomingEvent) -> some View {
        if let dashboardID = event.dashboardID,
           let dashboard = model.dashboards.first(where: { $0.id == dashboardID })
        {
            PhosphorIcon(
                name: dashboard.iconName,
                size: 15,
                color: TesseraeTheme.accent,
                fallbackSystemName: "rectangle.grid.2x2"
            )
        } else {
            Image(systemName: event.effect.displaySymbol)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func upcomingTarget(_ event: DeviceUpcomingEvent) -> String {
        event.dashboardName
            ?? event.lineupName
            ?? String(localized: "Lineup update")
    }

    private func upcomingReason(_ event: DeviceUpcomingEvent) -> String {
        switch event.cause {
        case .interval:
            String(localized: "Keep Fresh")
        case .cycle:
            String(localized: "Cycle")
        case .daily:
            String(localized: "Daily")
        case .homeReturn:
            String(localized: "Home Return")
        case .dashboardRefresh:
            String(localized: "Dashboard refresh")
        case .widgetRefresh:
            String(localized: "Widget refresh")
        }
    }

    private var screenCarouselCard: some View {
        DisplayPreviewCard {
            DisplayScreenCarousel(
                displayID: currentDisplay.id,
                currentTitle: currentScreenTitle,
                panelAspectRatio: previewPanel.displayAspectRatio,
                hasNext: currentDisplay.pendingScreen != nil && !local.isBluetooth && !local.usesLocalPreview,
                nextRenderedAt: currentDisplay.pendingScreen?.renderedAt
            ) {
                Label(currentScreenTitle, systemImage: "display").font(.headline)
            } current: {
                currentScreenPreview.previewDestination()
            } next: {
                nextScreenPreview
            }

            if !local.usesLocalPreview, model.displayPreviews[currentDisplay.id]?.phase == .unavailable {
                if showsNativePanel {
                    Text("Panel preview unavailable. Pull to refresh.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if previewPanel.isFullColour {
                    Text("No saved frame. On-device panels need a server that supports panel previews.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if currentDisplay.isWaitingForFrame, !local.isBluetooth, !local.usesLocalPreview,
               currentDisplay.pendingScreen == nil
            {
                pendingRefreshExplanation
                    .transition(
                        .move(edge: .top)
                            .combined(with: .opacity)
                    )
            }
        }
    }

    private var currentScreenPreview: some View {
        PreviewArtwork(
            state: local.preview ?? model.displayPreviews[currentDisplay.id],
            placeholderSystemName: previewPanel.cardPreviewSymbol,
            placeholderLabel: previewPanel.displayPlaceholderLabel,
            imageLabel: currentImageLabel,
            accessibilityIdentifier: "display-detail-preview-\(currentDisplay.id)",
            placeholderDetail: previewPanel.resolutionLabel
        )
    }

    private var nextScreenPreview: some View {
        PreviewArtwork(
            state: model.pendingDisplayPreview(for: currentDisplay),
            placeholderSystemName: previewPanel.cardPreviewSymbol,
            placeholderLabel: "Pending display preview, \(currentDisplay.panel.width) by \(currentDisplay.panel.height), \(currentDisplay.panel.orientation)",
            imageLabel: String(localized: "Next device preview for \(currentDisplay.name)"),
            accessibilityIdentifier: "display-detail-pending-preview-\(currentDisplay.id)",
            placeholderDetail: previewPanel.resolutionLabel
        )
    }

    private var pendingRefreshExplanation: some View {
        HStack(alignment: .top, spacing: 10) {
            PendingRenderGlyph()
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("Waiting for display refresh")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(TesseraeTheme.warning)

                Text(currentDisplay.panel.isFullColour
                    ? "The display hasn’t fetched the new frame yet."
                    : "The new frame will appear the next time this display wakes.")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            TesseraeTheme.warning.opacity(0.09),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(
            "display-pending-status-\(currentDisplay.id)"
        )
    }

}

struct DisplayConnectionPowerCard: View {
    let deviceID: String
    let panel: PanelProfile
    let bluetooth: DisplayBluetoothPresentation
    let freshness: DisplayFreshness
    let lastSeenAt: Date?
    let signal: String?

    var body: some View {
        DisplayDetailCard(title: "Connection & Power", systemImage: "antenna.radiowaves.left.and.right") {
            DisplayDetailRow(title: "Status") {
                if bluetooth.isBluetooth {
                    BluetoothModeLabel()
                } else {
                    Label(freshness.label, systemImage: freshness.symbol)
                        .foregroundStyle(freshness.color)
                }
            }
            DisplayDetailRow(title: "Last Seen") {
                if let date = bluetooth.lastSeenAt(fallback: lastSeenAt) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(date, style: .relative)
                        Text(date, format: .dateTime.year().month().day().hour().minute())
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Not reported")
                }
            }
            if !panel.isFullColour || bluetooth.hasBatteryReading || bluetooth.voltageText != nil {
                DisplayDetailRow(title: "Battery") {
                    VStack(alignment: .trailing, spacing: 3) {
                        Label(bluetooth.batteryText, systemImage: bluetooth.batterySymbolName)
                        if let voltage = bluetooth.voltageText, voltage != bluetooth.batteryText {
                            Text(voltage).font(.caption).foregroundStyle(.secondary)
                        }
                        if let date = bluetooth.batteryDate {
                            Text(date, format: .dateTime.month().day().hour().minute())
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if !bluetooth.isBluetooth {
                DisplayDetailRow(title: "Signal") {
                    Text(signal ?? String(localized: "Not reported"))
                        .accessibilityIdentifier("display-signal-\(deviceID)")
                }
            }
        }
    }
}

struct DisplayDeviceDetails: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let deviceID: String
    let kind: String
    let panel: PanelProfile
    let firmwareVersion: String?
    private var hardware: DisplayHardwarePresentation { .init(kind: kind) }
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerButton

            if isExpanded {
                Divider()

                detailRow("Manufacturer") {
                    Text(
                        hardware.brand?.displayName
                            ?? String(localized: "Not reported")
                    )
                }

                detailRow("Model") {
                    Text(
                        hardware.modelName
                            ?? String(localized: "Not reported")
                    )
                }

                detailRow("Firmware") {
                    Text(firmwareVersion ?? String(localized: "Not reported"))
                        .accessibilityIdentifier("display-firmware-\(deviceID)")
                }

                detailRow("Device Type") {
                    Text(kind)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }

                detailRow("Device ID") {
                    Text(deviceID)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }

                Divider()

                detailRow("Resolution") {
                    Text(panel.resolutionLabel)
                        .monospacedDigit()
                }

                detailRow("Orientation") {
                    Text(panel.detailsOrientationLabel)
                }

                detailRow("Colour Gamut") {
                    Text(panel.detailsGamutLabel)
                }

            }
        }
        .tesseraeCard()
    }

    private var headerButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                isExpanded.toggle()
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Device Details", systemImage: "cpu")
                        .font(.headline)
                        .foregroundStyle(Color.primary)

                    DisplayHardwareBadge(presentation: hardware)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.secondary)
                    .rotationEffect(.degrees(isExpanded ? 0 : -90))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
        .accessibilityIdentifier("display-device-details-\(deviceID)")
    }

    private func detailRow<Value: View>(
        _ title: LocalizedStringKey,
        @ViewBuilder value: () -> Value
    ) -> some View {
        LabeledContent {
            value()
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
        } label: {
            Text(title)
                .foregroundStyle(.secondary)
        }
        .font(.subheadline)
    }
}

private extension DisplaySummary {
    func previewRefreshID(generation: Int) -> DisplayPreviewRefreshID {
        DisplayPreviewRefreshID(
            generation: generation,
            hasPendingRender: hasPendingRender,
            nativePreview: nativePreview,
            lastSeenAt: lastSeenAt
        )
    }

    var freshnessLabel: String { freshness.label }
    var freshnessSymbol: String { freshness.symbol }
    var freshnessColor: Color { freshness.color }

}

private extension DisplayFreshness {
    var label: String {
        switch self {
        case .fresh: String(localized: "Recently seen")
        case .stale: String(localized: "Last seen earlier")
        case .unknown: String(localized: "Unknown")
        }
    }

    var symbol: String {
        switch self {
        case .fresh: "checkmark.circle.fill"
        case .stale: "clock.fill"
        case .unknown: "questionmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .fresh: TesseraeTheme.success
        case .stale: TesseraeTheme.warning
        case .unknown: .secondary
        }
    }
}

extension CloudDevice.Panel {
    var displayProfile: PanelProfile {
        let orientation = height > width ? "portrait" : width > height ? "landscape" : ""
        return .init(width: width, height: height, gamut: gamut ?? "", orientation: orientation)
    }
}

extension PanelProfile {
    var isFullColour: Bool {
        switch gamut.lowercased() {
        case "rgb16", "rgb24": true
        default: false
        }
    }

    var cardPreviewSymbol: String {
        if height == width { return "square.inset.filled" }
        return height > width ? "rectangle.portrait.inset.filled" : "rectangle.inset.filled"
    }

    var displayAspectRatio: CGFloat { CGFloat(max(1, width)) / CGFloat(max(1, height)) }
    var resolutionLabel: String { "\(width) × \(height)" }
    var displayPlaceholderLabel: String {
        String(localized: "Preview unavailable · \(resolutionLabel) · \(detailsOrientationLabel)")
    }

    var detailsOrientationLabel: String {
        if width == height, width > 0 { return String(localized: "Square") }
        return switch orientation.lowercased() {
        case "portrait":
            String(localized: "Portrait")
        case "landscape":
            String(localized: "Landscape")
        case "":
            String(localized: "Not reported")
        default:
            orientation.localizedCapitalized
        }
    }

    var detailsGamutLabel: String {
        switch gamut.lowercased() {
        case "rgb16":
            String(localized: "Full colour · 16-bit RGB")
        case "rgb24":
            String(localized: "Full colour · 24-bit RGB")
        case "mono":
            String(localized: "Black and white")
        case "spectra_6", "waveshare_e6", "e6":
            String(localized: "Spectra 6 · 6-color")
        case "":
            String(localized: "Not reported")
        default:
            gamut
                .replacingOccurrences(of: "_", with: " ")
                .localizedCapitalized
        }
    }
}
