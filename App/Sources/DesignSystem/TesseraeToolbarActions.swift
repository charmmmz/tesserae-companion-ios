import SwiftUI

/// The shared trailing capsule for page actions. Keep native Back and modal
/// Cancel/Done placements separate; see DESIGN.md for the screen conventions.
struct TesseraeToolbarActions<Actions: View>: ToolbarContent {
    var identifier = "toolbar-actions"
    @ViewBuilder let actions: Actions

    var body: some ToolbarContent {
        ToolbarItem(id: "tesserae-page-actions", placement: .topBarTrailing) {
            // One item keeps all actions in the same native capsule.
            HStack(spacing: TesseraeActionMetrics.spacing) {
                actions
            }
            .labelStyle(.iconOnly)
            .menuStyle(.button)
            .buttonStyle(TesseraeToolbarButtonStyle())
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(identifier)
        }
    }
}

@Observable
private final class TesseraeTabSendPosition {
    var contentBottom: CGFloat?
}

private extension EnvironmentValues {
    @Entry var reservesSendButtonSpace = false
}

private enum TesseraeFloatingSendMetrics {
    static let size: CGFloat = 56
    static let horizontalPadding: CGFloat = 16
    static let bottomPadding: CGFloat = 12
    static let reservedHeight = size + bottomPadding
}

private struct TesseraeTabSendViewport: ViewModifier {
    @Environment(TesseraeTabSendPosition.self) private var position: TesseraeTabSendPosition?
    @Environment(\.reservesSendButtonSpace) private var reservesSpace
    let isSelected: Bool

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.bottom, reservesSpace ? TesseraeFloatingSendMetrics.reservedHeight : 0)
            .overlay(alignment: .bottom) {
                if isSelected, let position {
                    Color.clear.frame(height: 0)
                        .allowsHitTesting(false)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: {
                            position.contentBottom = $0
                        }
                }
            }
    }
}

private struct TesseraeTabSendChrome: ViewModifier {
    let isEnabled: Bool
    let serverOffline: Bool
    @State private var position = TesseraeTabSendPosition()

    func body(content: Content) -> some View {
        content
            // A Dashboard with Push hides the composer but still needs its submission status.
            .environment(position)
            .environment(\.reservesSendButtonSpace, isEnabled)
            .overlay {
                GeometryReader { geometry in
                    if let contentBottom = position.contentBottom {
                        TesseraeFloatingSendAction(showsComposerButton: isEnabled, serverOffline: serverOffline)
                            .padding(.bottom, max(0, geometry.frame(in: .global).maxY - contentBottom))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
            }
    }
}

private struct TesseraeFloatingSendClearance: ViewModifier {
    @Environment(\.reservesSendButtonSpace) private var reservesSpace

    func body(content: Content) -> some View {
        // A split-view detail can consume the tab's safe-area padding. Reserve
        // space at the end of its scroll content and keep the full viewport.
        content.contentMargins(
            .bottom, reservesSpace ? TesseraeFloatingSendMetrics.reservedHeight : nil, for: .scrollContent
        )
    }
}

struct TesseraeFloatingSendAction: View {
    @Environment(TesseraeMessageCenter.self) private var messages
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var expandedID: String?
    @State private var showsConnectionNotice = false
    var showsComposerButton = true
    var serverOffline = false
    var showsNotices = true

    var body: some View {
        let message = messages.sendButtonMessage
        let showNotice = showsConnectionNotice && showsComposerButton && message == nil
        let expanded = showNotice || (expandedID != nil && expandedID == message?.id)
        let hasButton = showsComposerButton || message != nil
        HStack(alignment: .bottom, spacing: 0) {
            if showsNotices, !messages.notices.isEmpty {
                TesseraeNoticeButton(canExpand: !expanded, standalone: !hasButton)
                    .padding(.trailing, hasButton ? 10 : 0)
                    .padding(.bottom, hasButton ? 4 : 0)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9)))
            }
            sendControl(message, expanded: expanded, showNotice: showNotice)
                .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.22), value: messages.notices.isEmpty)
        .animation(panelAnimation(expanded: expanded), value: expanded)
        .padding(.horizontal, TesseraeFloatingSendMetrics.horizontalPadding)
        .padding(.bottom, TesseraeFloatingSendMetrics.bottomPadding)
    }

    private func sendControl(_ message: TesseraeMessage?, expanded: Bool, showNotice: Bool) -> some View {
        let size = TesseraeFloatingSendMetrics.size
        let minimum = showsComposerButton || message != nil ? size : 0
        // The tab overlay outlives the message, so expiry and manual collapse
        // can use the same transition without retaining a dismissed action.
        return ZStack(alignment: .bottomTrailing) {
            if showNotice {
                Label {
                    Text(serverOffline ? String(localized: "Server connection issue") : String(localized: "Back online"))
                } icon: {
                    Image(systemName: serverOffline ? "icloud.slash" : "checkmark")
                        .foregroundStyle(serverOffline ? TesseraeTheme.warning : TesseraeTheme.success)
                }
                .font(.footnote.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .frame(minHeight: size)
                .padding(.trailing, size)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
                .transition(detailsTransition)
            } else if expanded, let message {
                SendStatusDetails(message: message) { expandedID = nil }
                    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? 440 : 232, minHeight: size)
                    .padding(.trailing, size)
                    .transition(detailsTransition)
            }

            if let message {
                SendStatusButton(message: message, isExpanded: expanded) {
                    expandedID = expanded ? nil : message.id
                }
                .onChange(of: message.kind, initial: true) { _, kind in
                    switch kind {
                    case .progress: expandedID = nil
                    case .photoTransfer(.preparing), .photoTransfer(.sending): break
                    default: expandedID = message.id
                    }
                }
                .id(message.id)
                .transition(.opacity.animation(.easeInOut(duration: reduceMotion ? 0.12 : 0.17)))
                .zIndex(1)
            } else if showsComposerButton {
                TesseraeSendButton(serverOffline: serverOffline)
                    .buttonStyle(TesseraeFloatingSendButtonStyle())
                    .transition(.identity)
            }
        }
        .frame(minWidth: minimum, minHeight: minimum, alignment: .bottomTrailing)
        .overlay(alignment: .bottomTrailing) {
            if serverOffline && !showNotice && (showsComposerButton || message != nil) {
                Image(systemName: "icloud.slash.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(width: 23, height: 23)
                    .background(.orange, in: Circle())
                    .overlay { Circle().strokeBorder(.background, lineWidth: 1.5) }
                    .frame(width: size, height: size, alignment: .topTrailing)
                    .offset(x: 3, y: -3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
        }
        .background {
            // Keep the material in the layout so it resizes around the fixed
            // button. With Reduce Motion, fade it at its full size instead.
            if !reduceMotion || expanded {
                let shape = RoundedRectangle(cornerRadius: size / 2, style: .continuous)
                shape.fill(.regularMaterial)
                    .overlay { shape.strokeBorder(.primary.opacity(0.1)) }
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                    .opacity(expanded ? 1 : 0)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        // Never put connection feedback into the send queue. A transfer keeps
        // its own controls, progress and dismissal timer through an outage.
        .onChange(of: serverOffline, initial: true) { previous, offline in
            showsConnectionNotice = (previous != offline || offline) && message == nil && showsComposerButton
        }
        .task(id: serverOffline) {
            do { try await Task.sleep(for: .milliseconds(2400)) } catch { return }
            showsConnectionNotice = false
        }
        .onChange(of: message?.id) { _, id in
            showsConnectionNotice = false
            if id == nil { expandedID = nil }
        }
    }

    private func panelAnimation(expanded: Bool) -> Animation {
        if reduceMotion { return .easeInOut(duration: 0.12) }
        return expanded
            ? .timingCurve(0.22, 0.78, 0.18, 1, duration: 0.30)
            : .timingCurve(0.45, 0.01, 0.23, 1, duration: 0.25).delay(0.05)
    }

    private var detailsTransition: AnyTransition {
        if reduceMotion { return .opacity }
        // Let the leading edge clear the label before it fades in. Fade it
        // out early on collapse so it never has to squeeze with the panel.
        let fade = AnyTransition.opacity.combined(with: .offset(x: 6, y: 0))
        return .asymmetric(
            insertion: fade.animation(.easeOut(duration: 0.16).delay(0.14)),
            removal: fade.animation(.easeIn(duration: 0.09))
        )
    }
}

private struct SendStatusDetails: View {
    let message: TesseraeMessage
    let collapse: () -> Void
    @Environment(TesseraeMessageCenter.self) private var messages
    private var size: CGFloat { TesseraeFloatingSendMetrics.size }
    private var percent: Int? { message.kind.photoProgress?.percent }
    private var label: String { message.accessibilityText ?? message.text }

    @ViewBuilder var body: some View {
        if let action = message.action {
            HStack(spacing: 0) {
                Button(action: action.perform) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(message.text).font(.caption)
                        Text(action.title).font(.subheadline.bold()).foregroundStyle(TesseraeTheme.accent)
                    }
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: size, alignment: .leading)
                    .padding(.leading, 20)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(Text(action.title))
                .accessibilityHint(Text(label))
                if action.allowsDismissal {
                    Button("Dismiss send status", systemImage: "xmark") {
                        messages.dismiss(id: message.id)
                    }
                    .tesseraeIconActionLabel()
                    .accessibilityIdentifier("send-dismiss-error")
                }
            }
            .buttonStyle(.plain)
            .padding(.trailing, 8)
        } else {
            Button {
                collapse()
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(message.text)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(message.kind == .warning ? nil : 3)
                        .minimumScaleFactor(0.7)
                        .fixedSize(horizontal: false, vertical: true)
                    if let percent {
                        ProgressView(value: Double(percent), total: 100)
                            .progressViewStyle(.linear)
                            .tint(TesseraeTheme.accent)
                    }
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: size, alignment: .leading)
                .padding(.leading, 20)
                .padding(.trailing, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(label))
            .accessibilityHint("Hide transfer details")
            .accessibilityIdentifier("send-progress-details")
        }
    }
}

private struct SendStatusButton: View {
    let message: TesseraeMessage
    let isExpanded: Bool
    let toggle: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var size: CGFloat { TesseraeFloatingSendMetrics.size }

    var body: some View {
        Button(action: toggle) {
            indicator.allowsHitTesting(false)
        }
        .buttonStyle(TesseraeFloatingSendButtonStyle(fill: fill))
        .accessibilityLabel(Text(message.accessibilityText ?? message.text))
        .accessibilityHint(isExpanded ? "Hide transfer details" : "Show transfer details")
        .accessibilityIdentifier(message.accessibilityIdentifier ?? message.id)
    }

    private var fill: Color {
        switch message.kind {
        case .success: TesseraeTheme.successFill
        case .warning: TesseraeTheme.warningFill
        default: TesseraeTheme.accentFill
        }
    }

    @ViewBuilder
    private var indicator: some View {
        switch message.kind {
        case let .photoTransfer(.sending(percent)):
            ZStack {
                Circle().stroke(.white.opacity(0.25), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: CGFloat(percent) / 100)
                    .stroke(style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .linear(duration: 0.1), value: percent)
                Text((Double(percent) / 100).formatted(.percent.precision(.fractionLength(0))))
                    .font(.subheadline.bold().monospacedDigit())
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 3)
            }
            .frame(width: size - 11, height: size - 11)
        case .progress, .photoTransfer(.preparing), .photoTransfer(.waitingForReceipt):
            let waiting = message.kind.photoProgress == .waitingForReceipt
            let diameter = waiting ? size - 11 : 30
            ZStack {
                Circle().stroke(.white.opacity(0.25), lineWidth: 3)
                let arc = Circle()
                    .trim(from: 0, to: 0.27)
                    .stroke(style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if reduceMotion {
                    arc
                } else {
                    arc.modifier(SendSpinnerRotation(secondsPerTurn: waiting ? 1.5 : 1))
                        .id(waiting)
                }
                if waiting { Image(systemName: "clock") }
            }
            .frame(width: diameter, height: diameter)
        case .success:
            Image(systemName: "checkmark")
        case .warning, .error:
            Image(systemName: "exclamationmark")
        case .info:
            Image(systemName: "info")
        }
    }
}

/// Keep the loop on the arc alone. Removing the modifier stops it immediately for Reduce Motion.
private struct SendSpinnerRotation: ViewModifier {
    let secondsPerTurn: TimeInterval
    @State private var spinning = false

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(spinning ? 360 : 0))
            .animation(spinning ? .linear(duration: secondsPerTurn).repeatForever(autoreverses: false) : nil,
                       value: spinning)
            .onAppear { spinning = true }
            .onDisappear { spinning = false }
    }
}

private struct TesseraeFloatingSendButtonStyle: ButtonStyle {
    var fill = TesseraeTheme.accentFill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: TesseraeFloatingSendMetrics.size, height: TesseraeFloatingSendMetrics.size)
            .background {
                Circle()
                    .fill(fill)
                    .overlay {
                        Circle().fill(.black.opacity(configuration.isPressed ? 0.14 : 0))
                    }
            }
            .shadow(
                color: .black.opacity(0.18),
                radius: configuration.isPressed ? 3 : 8,
                y: configuration.isPressed ? 1 : 4
            )
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.92 : 1)
            .animation(
                reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.72),
                value: configuration.isPressed
            )
            .frame(width: TesseraeFloatingSendMetrics.size, height: TesseraeFloatingSendMetrics.size)
            .contentShape(Circle())
    }
}

extension View {
    func tesseraeAvoidFloatingSend() -> some View {
        modifier(TesseraeFloatingSendClearance())
    }

    /// Reserve room in the tab's navigation container and report the edge above its tab bar.
    func tesseraeTabSendViewport(isSelected: Bool) -> some View {
        modifier(TesseraeTabSendViewport(isSelected: isSelected))
    }

    /// Keep one Send action above the tab content throughout navigation transitions.
    func tesseraeTabSendChrome(isEnabled: Bool = true, serverOffline: Bool = false) -> some View {
        modifier(TesseraeTabSendChrome(isEnabled: isEnabled, serverOffline: serverOffline))
    }
}
