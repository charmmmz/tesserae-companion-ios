import SwiftUI

/// The secondary control never takes over Send, including during a transfer.
struct TesseraeNoticeButton: View {
    @Environment(TesseraeMessageCenter.self) private var center
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var previewing = false
    let canExpand: Bool
    let standalone: Bool

    private var diameter: CGFloat { standalone ? 56 : 48 }

    var body: some View {
        let notices = center.notices
        let expanded = canExpand && previewing
        Group {
            if let first = notices.first {
                if notices.count == 1 {
                    Button { open(first) } label: {
                        label(first, count: 1, expanded: expanded)
                    }
                    .accessibilityLabel(Text(first.accessibilityText ?? first.text))
                    .accessibilityHint(Text(first.accessibilityHint ?? first.action?.title ?? ""))
                    .accessibilityIdentifier(first.accessibilityIdentifier ?? first.id)
                } else {
                    Menu {
                        ForEach(notices) { notice in
                            Button { open(notice) } label: {
                                Label(notice.text, systemImage: notice.systemImage ?? "bell")
                            }
                        }
                    } label: {
                        label(first, count: notices.count, expanded: expanded)
                    }
                    .menuIndicator(.hidden)
                    .accessibilityLabel(Text("\(notices.count) notifications"))
                    .accessibilityIdentifier("workspace-notifications")
                }
            }
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? .easeInOut(duration: 0.12) : .smooth(duration: 0.3), value: expanded)
        .task(id: notices.map(PreviewKey.init)) {
            // A new phase can peek once. Individual progress ticks must not
            // restart the timer or push aside an expanded Send result.
            previewing = canExpand
            guard previewing, let first = notices.first else { return }
            if case .automatic = first.lifetime, notices.count == 1 { return }
            do { try await Task.sleep(for: .milliseconds(2600)) } catch { return }
            previewing = false
        }
        .onChange(of: canExpand) { _, allowed in
            if !allowed { previewing = false }
        }
    }

    private func open(_ notice: TesseraeMessage) {
        guard let current = center.notices.first(where: { $0.id == notice.id }) else { return }
        previewing = false
        if let action = current.tapAction ?? current.action?.perform {
            action()
        } else {
            center.dismiss(id: current.id)
        }
    }

    private func label(_ notice: TesseraeMessage, count: Int, expanded: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: diameter / 2, style: .continuous)
        return HStack(spacing: 0) {
            if expanded {
                VStack(alignment: .leading, spacing: 5) {
                    if count > 1 {
                        Text("\(count) notifications")
                    } else {
                        Text(notice.text)
                        if case let .progress(fraction) = notice.kind, let fraction {
                            ProgressView(value: fraction).progressViewStyle(.linear).tint(TesseraeTheme.accent)
                        } else if let title = notice.action?.title {
                            Text(title).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .font(.footnote.weight(.semibold))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: dynamicType.isAccessibilitySize ? 320 : 176, alignment: .leading)
                .padding(.leading, 18)
                .padding(.vertical, 8)
                .transition(.opacity)
            }
            indicator(notice, count: count)
                .frame(width: diameter, height: diameter)
        }
        .foregroundStyle(.primary)
        .background(.regularMaterial, in: shape)
        .overlay { shape.strokeBorder(.primary.opacity(0.12)) }
        .shadow(color: .black.opacity(0.16), radius: 6, y: 3)
        .contentShape(shape)
    }

    @ViewBuilder private func indicator(_ notice: TesseraeMessage, count: Int) -> some View {
        if count > 1 {
            Text(count.formatted()).font(.headline.monospacedDigit())
                .frame(width: 26, height: 25)
                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(lineWidth: 1.6) }
                .foregroundStyle(TesseraeTheme.warning)
                .dynamicTypeSize(...DynamicTypeSize.large)
        } else if case let .progress(fraction) = notice.kind {
            ZStack {
                Circle().stroke(.primary.opacity(0.14), lineWidth: 2.5)
                if let fraction {
                    Circle().trim(from: 0, to: fraction)
                        .stroke(style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(reduceMotion ? nil : .linear(duration: 0.15), value: fraction)
                }
                Image(systemName: "tray.and.arrow.up")
                    .font(.system(size: 17, weight: .semibold))
            }
            .foregroundStyle(TesseraeTheme.accent)
            .frame(width: diameter - 12, height: diameter - 12)
        } else {
            Image(systemName: notice.systemImage ?? "bell.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(notice.kind == .success ? TesseraeTheme.success
                    : notice.kind == .error ? TesseraeTheme.danger : TesseraeTheme.warning)
        }
    }

    private struct PreviewKey: Equatable {
        let id: String
        let kind: TesseraeMessageKind

        init(_ message: TesseraeMessage) {
            id = message.id
            if case .progress = message.kind { kind = .progress(fraction: nil) }
            else { kind = message.kind }
        }
    }
}
