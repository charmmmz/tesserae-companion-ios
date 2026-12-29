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
    @State private var position = TesseraeTabSendPosition()

    func body(content: Content) -> some View {
        content
            // A Dashboard with Push hides the composer but still needs its submission status.
            .environment(position)
            .environment(\.reservesSendButtonSpace, isEnabled)
            .overlay {
                GeometryReader { geometry in
                    if let contentBottom = position.contentBottom {
                        TesseraeFloatingSendAction(showsComposerButton: isEnabled)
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
    var showsComposerButton = true

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            if let message = messages.sendButtonMessage {
                SendStatusButton(message: message)
                    .id(message.id)
            } else if showsComposerButton {
                TesseraeSendButton()
                    .buttonStyle(TesseraeFloatingSendButtonStyle())
            }
        }
        .padding(.horizontal, TesseraeFloatingSendMetrics.horizontalPadding)
        .padding(.bottom, TesseraeFloatingSendMetrics.bottomPadding)
    }
}

private struct SendStatusButton: View {
    let message: TesseraeMessage
    @Environment(TesseraeMessageCenter.self) private var messages
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isExpanded = false

    private var size: CGFloat { TesseraeFloatingSendMetrics.size }
    private var percent: Int? { message.kind.photoProgress?.percent }
    private var label: String { message.accessibilityText ?? message.text }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if isExpanded {
                details
                    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? 440 : 232, minHeight: size)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.85, anchor: .trailing)))
            }

            Button {
                isExpanded.toggle()
            } label: {
                indicator
                    .allowsHitTesting(false)
            }
            .buttonStyle(TesseraeFloatingSendButtonStyle(fill: fill))
            .accessibilityLabel(Text(label))
            .accessibilityHint(isExpanded ? "Hide transfer details" : "Show transfer details")
            .accessibilityIdentifier(message.accessibilityIdentifier ?? message.id)
            .layoutPriority(1)
        }
        .background {
            if isExpanded {
                RoundedRectangle(cornerRadius: size / 2, style: .continuous)
                    .fill(.regularMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: size / 2, style: .continuous)
                            .strokeBorder(.primary.opacity(0.1))
                    }
                    .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
            }
        }
        .animation(.easeOut(duration: reduceMotion ? 0.12 : 0.22), value: isExpanded)
        .onChange(of: message.kind, initial: true) { _, kind in
            // Acknowledgements change the percentage, never the user's disclosure choice.
            switch kind {
            case .progress: isExpanded = false
            case .photoTransfer(.preparing), .photoTransfer(.sending): break
            default: isExpanded = true
            }
        }
    }

    @ViewBuilder
    private var details: some View {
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
                isExpanded = false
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
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
                    let period = waiting ? 1.5 : 1.0
                    let turn = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
                    Circle()
                        .trim(from: 0, to: 0.27)
                        .stroke(style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(reduceMotion ? -90 : 360 * turn))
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
    func tesseraeTabSendChrome(isEnabled: Bool = true) -> some View {
        modifier(TesseraeTabSendChrome(isEnabled: isEnabled))
    }
}
