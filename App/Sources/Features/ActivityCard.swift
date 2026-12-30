import SwiftUI

struct ActivityCard<Content: View>: View {
    var hasShadow = false
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tesseraeCard()
        .clipShape(shape)
        .shadow(color: hasShadow ? .black.opacity(0.05) : .clear, radius: 9, y: 4)
        .contentShape(shape)
    }
}

/// A queue-wide read can fail before there are any individual cards to annotate.
struct ActivityReadIssue: View {
    let title: LocalizedStringKey
    let reason: String

    var body: some View {
        ActivityCard {
            Label(title, systemImage: "exclamationmark.circle")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(TesseraeTheme.danger)
            Text(reason).font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

enum ActivityCardMetrics {
    static let previewSize = CGSize(width: 64, height: 64)
}

struct ActivitySummary {
    let title: String
    let targets: String?
    let createdAt: Date
    let status: String
    var compactStatus: String? = nil
    let symbol: String
    let color: Color
    let statusIdentifier: String
    var summaryIdentifier: String? = nil
    var allowsStatusWrap = false
}

struct ActivityCardRow<Artwork: View>: View {
    struct Truncation {
        var targets = false
        var status = false
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.calendar) private var calendar

    let summary: ActivitySummary
    let isExpanded: Bool?
    var truncated: Binding<Truncation> = .constant(.init())
    @ViewBuilder let artwork: Artwork

    private var showFullText: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))

        HStack(spacing: 10) {
            layout {
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary.title)
                        .font(.headline)
                        .lineLimit(nil)
                    if let targets = summary.targets, !targets.isEmpty {
                        Text(targets)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(showFullText ? nil : 1)
                            .reportTruncation(to: truncated.targets)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Label {
                            Text(showFullText ? summary.status : summary.compactStatus ?? summary.status)
                                .reportTruncation(to: truncated.status)
                        } icon: {
                            Image(systemName: summary.symbol)
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(summary.color)
                        .lineLimit(showFullText || summary.allowsStatusWrap ? nil : 1)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(summary.status))
                        .accessibilityAddTraits(.isStaticText)
                        .accessibilityIdentifier(summary.statusIdentifier)

                        separator
                        Group {
                            if let summaryIdentifier = summary.summaryIdentifier {
                                timestamp.accessibilityIdentifier(summaryIdentifier)
                            } else {
                                timestamp
                            }
                        }
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(showFullText ? nil : 1)
                        .layoutPriority(showFullText ? 0 : 1)
                    }
                    .font(.caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                artwork
            }
            Image(systemName: isExpanded == nil ? "chevron.right" : "chevron.down")
                .rotationEffect(.degrees(isExpanded == true ? 180 : 0))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }

    private var separator: some View {
        Text("·").foregroundStyle(.secondary).accessibilityHidden(true)
    }

    private var timestamp: Text {
        if showFullText {
            Text(summary.createdAt, format: .dateTime.year().month(.abbreviated).day().hour().minute())
        } else if calendar.isDateInToday(summary.createdAt) {
            Text(summary.createdAt, format: .dateTime.hour().minute())
        } else {
            Text(summary.createdAt, format: .dateTime.month(.abbreviated).day())
        }
    }
}

private extension View {
    func reportTruncation(to flag: Binding<Bool>) -> some View {
        onPreferenceChange(Text.LayoutKey.self) { layouts in
            let truncated = layouts.contains { $0.layout.isTruncated }
            if flag.wrappedValue != truncated { flag.wrappedValue = truncated }
        }
    }
}

struct ActivityDetailMetadata: View {
    let createdAt: Date
    let status: String?
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if !dynamicTypeSize.isAccessibilitySize {
            let date = Text(createdAt, format: calendar.isDateInToday(createdAt)
                ? .dateTime.year().month(.abbreviated).day()
                : .dateTime.year().month(.abbreviated).day().hour().minute())
            Group {
                if let status {
                    Text("\(status) · \(date)")
                } else {
                    date
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .accessibilityLabel(date)
        }
    }
}

struct ActivityDisclosureCard<Artwork: View, Details: View>: View {
    enum DetailKind {
        case actions, preview, perDisplay
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var truncated = ActivityCardRow<Artwork>.Truncation()

    let summary: ActivitySummary
    let identifier: String
    var dataError: String? = nil
    let isExpanded: Bool
    let kind: DetailKind
    let onToggle: () -> Void
    @ViewBuilder let artwork: Artwork
    @ViewBuilder let details: (ActivityDetailMetadata) -> Details

    var body: some View {
        ActivityCard(hasShadow: kind != .actions) {
            Button {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { onToggle() }
            } label: {
                VStack(alignment: .leading, spacing: 12) {
                    ActivityCardRow(summary: summary, isExpanded: isExpanded, truncated: $truncated) {
                        artwork
                    }
                    // A preview can collapse on tap. Keep other controls outside the button.
                    if kind == .preview { panel }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
            .accessibilityHint(isExpanded ? Text("Collapse activity details") : Text("Expand activity details"))
            .accessibilityIdentifier(identifier)

            if let dataError {
                Label(dataError, systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(TesseraeTheme.danger)
                    .accessibilityIdentifier("\(identifier)-error")
            }
            if kind != .preview { panel }
        }
    }

    private var detailStatus: String? {
        guard kind != .perDisplay else { return nil }
        let shortened = summary.compactStatus.map { $0 != summary.status } ?? false
        return shortened || truncated.status ? summary.status : nil
    }

    @ViewBuilder private var panel: some View {
        if isExpanded {
            VStack(alignment: .leading, spacing: 10) {
                Divider()
                if truncated.targets, kind != .perDisplay, let targets = summary.targets {
                    Text(targets).font(.subheadline)
                        .accessibilityIdentifier("\(identifier)-targets")
                }
                details(ActivityDetailMetadata(createdAt: summary.createdAt, status: detailStatus))
            }
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            .transition(reduceMotion ? .identity : .asymmetric(
                insertion: .opacity.animation(.easeInOut(duration: 0.13).delay(0.13)),
                removal: .opacity.animation(.easeOut(duration: 0.065))
            ))
        }
    }
}

struct ActivityFilterMenu: View {
    @Binding var filter: ActivityFilter

    var body: some View {
        Menu {
            Picker("Activity Filter", selection: $filter) {
                Text("All").tag(ActivityFilter.all)
                    .accessibilityIdentifier("activity-filter-all")
                Text("Needs Attention").tag(ActivityFilter.needsAttention)
                    .accessibilityIdentifier("activity-filter-needs-attention")
            }
        } label: {
            Label("Filter Activity", systemImage: filter == .all
                  ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .accessibilityValue(filter.label)
        .accessibilityIdentifier("activity-filter")
    }
}

struct ActivityEmptyState: View {
    @Binding var filter: ActivityFilter
    let description: LocalizedStringKey
    var identifier = "activity-empty"

    var body: some View {
        if filter == .needsAttention {
            ContentUnavailableView {
                Label("No Matching Activity", systemImage: "line.3.horizontal.decrease.circle")
                    .accessibilityIdentifier("activity-attention-empty")
            } description: {
                Text("No items need attention in the activity loaded so far.")
            } actions: {
                Button {
                    filter = .all
                } label: {
                    Text("Show All")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("activity-show-all")
            }
        } else {
            ContentUnavailableView("No Activity Yet", systemImage: "clock.arrow.circlepath",
                                   description: Text(description))
                .accessibilityIdentifier(identifier)
        }
    }
}

struct ActivityResultStatus: View {
    let label: String
    let color: Color
    var symbol: String?
    var explanation: String?
    var explanationColor: Color = .secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol).accessibilityHidden(true)
                }
                Text(label).fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            if let explanation {
                Text(explanation)
                    .font(.caption)
                    .foregroundStyle(explanationColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ActivityRepeatButton: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: LocalizedStringKey
    let accessibilityTitle: Text
    var isWorking = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if isWorking {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
                Text(title)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(TesseraeTheme.accentFill, in: Capsule())
            .opacity(isEnabled || isWorking ? 1 : 0.55)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isWorking)
        .accessibilityLabel(accessibilityTitle)
    }
}

struct ActivityExpandedPhoto: View {
    let image: UIImage
    var maximumHeight: CGFloat = 420

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        FittedPreviewLayout(aspectRatio: image.size.width / image.size.height, maximumHeight: maximumHeight) {
            Image(uiImage: image).resizable().scaledToFit()
        }
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(0.055), in: shape)
        .clipShape(shape)
    }
}
