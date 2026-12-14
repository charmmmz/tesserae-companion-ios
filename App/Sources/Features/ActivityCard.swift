import SwiftUI

struct ActivityCard<Header: View, Details: View>: View {
    var spacing: CGFloat = 12
    var hasShadow = false
    @ViewBuilder let header: Header
    @ViewBuilder let details: Details

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: spacing) {
            header
            details
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tesseraeCard()
        .clipShape(shape)
        .shadow(color: hasShadow ? .black.opacity(0.05) : .clear, radius: 9, y: 4)
        .contentShape(shape)
    }
}

enum ActivityCardMetrics {
    static let previewSize = CGSize(width: 64, height: 64)
}

struct ActivityCardRow<Artwork: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.calendar) private var calendar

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
    let isExpanded: Bool?
    @ViewBuilder let artwork: Artwork

    private var showFullText: Bool { isExpanded == true || dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))

        HStack(spacing: 10) {
            layout {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(title).font(.headline)
                        if let targets, !targets.isEmpty {
                            separator
                            Text(targets).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(showFullText ? nil : 1)

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Label {
                            Text(showFullText ? status : compactStatus ?? status)
                        } icon: {
                            Image(systemName: symbol)
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(color)
                        .lineLimit(showFullText || allowsStatusWrap ? nil : 1)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(status))
                        .accessibilityAddTraits(.isStaticText)
                        .accessibilityIdentifier(statusIdentifier)

                        separator
                        Group {
                            if let summaryIdentifier {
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
            Image(systemName: chevron)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }

    private var chevron: String {
        guard let isExpanded else { return "chevron.right" }
        return isExpanded ? "chevron.up" : "chevron.down"
    }

    private var separator: some View {
        Text("·").foregroundStyle(.secondary).accessibilityHidden(true)
    }

    private var timestamp: Text {
        if showFullText {
            Text(createdAt, format: .dateTime.year().month(.abbreviated).day().hour().minute())
        } else if calendar.isDateInToday(createdAt) {
            Text(createdAt, format: .dateTime.hour().minute())
        } else {
            Text(createdAt, format: .dateTime.month(.abbreviated).day())
        }
    }
}

struct ActivityDisclosureButton<Label: View>: View {
    let isExpanded: Bool
    let expandHint: LocalizedStringKey
    let collapseHint: LocalizedStringKey
    let onToggle: () -> Void
    @ViewBuilder let label: Label
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { onToggle() }
        } label: {
            label.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
        .accessibilityHint(Text(isExpanded ? collapseHint : expandHint))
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
