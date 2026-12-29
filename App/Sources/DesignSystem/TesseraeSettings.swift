import SwiftUI

/// Keep the system section, so pickers, disclosures, swipe actions and reordering
/// still behave like native Form and List rows.
struct TesseraeSettingsSection<Content: View, Header: View, Footer: View>: View {
    private let content: Content
    private let header: Header
    private let footer: Footer

    init(
        @ViewBuilder content: () -> Content,
        @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder footer: () -> Footer = { EmptyView() }
    ) {
        self.content = content()
        self.header = header()
        self.footer = footer()
    }

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content)
    where Header == Text, Footer == EmptyView {
        self.init(content: content, header: { Text(title) })
    }

    var body: some View {
        Section {
            content
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 5, leading: 8, bottom: 5, trailing: 8))
        } header: {
            if Header.self != EmptyView.self {
                HStack(spacing: 12) {
                    header
                        .layoutPriority(1)
                    Rectangle()
                        .fill(.primary.opacity(0.13))
                        .frame(height: 1)
                        .accessibilityHidden(true)
                }
                .font(.footnote.weight(.semibold))
                .textCase(nil)
                .foregroundStyle(.secondary)
                .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 2, trailing: 8))
            }
        } footer: {
            footer
                .font(.footnote)
                .foregroundStyle(.secondary)
                .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 0, trailing: 8))
        }
    }
}

extension View {
    func tesseraeSettingsPrimaryButton() -> some View {
        buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(TesseraeTheme.accentFill)
            .frame(maxWidth: 820)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(.bar)
    }

    func tesseraeSettingsLayout() -> some View {
        scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 52)
            .listSectionSpacing(18)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
    }
}

struct TesseraeSettingsLabel: View {
    let title: LocalizedStringKey
    let symbol: String
    var value: String?
    var valueColor: Color = .secondary

    @ScaledMetric(relativeTo: .body) private var iconWidth: CGFloat = 22

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 13) {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            if let value, !value.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(title).fixedSize()
                        Spacer(minLength: 0)
                        detail(value).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title)
                        detail(value)
                    }
                }
            } else {
                Text(title)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    private func detail(_ value: String) -> some View {
        Text(value)
            .font(.subheadline)
            .foregroundStyle(valueColor)
    }
}

struct ConnectionActionLabel: View {
    let title: LocalizedStringKey
    let icon: String
    @ScaledMetric(relativeTo: .body) private var actionIconSize: CGFloat = 22

    var body: some View {
        HStack(spacing: 13) {
            PhosphorIcon(name: icon, size: actionIconSize, color: TesseraeTheme.accent)
            Text(title).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(TesseraeTheme.accent)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(.rect)
    }
}

struct ConnectionActions<Actions: View>: View {
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        TesseraeSettingsSection {
            VStack(spacing: 8) {
                Divider()
                actions()
            }
            .buttonStyle(.plain)
        }
    }
}

struct TesseraeSettingsIdentity: View {
    let title: String
    let subtitle: String
    var titleID = ""
    var subtitleID = ""

    var body: some View {
        VStack(spacing: 6) {
            TesseraeBrandMark(size: 64)
                .padding(.bottom, 6)
            Text(title)
                .font(.title2.bold())
                .accessibilityIdentifier(titleID)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .accessibilityIdentifier(subtitleID)
        }
        .multilineTextAlignment(.center)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
    }
}

struct TesseraeSettingsWebLink: View {
    let title: LocalizedStringKey
    let symbol: String
    let destination: URL

    var body: some View {
        Link(destination: destination) {
            HStack {
                TesseraeSettingsLabel(title: title, symbol: symbol)
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.primary)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct TesseraeSettingsCheckmark: View {
    let selected: Bool

    var body: some View {
        Image(systemName: selected ? "checkmark.square.fill" : "square")
            .font(.title2)
            .foregroundStyle(selected ? TesseraeTheme.accent : Color.secondary)
            .accessibilityHidden(true)
    }
}

struct TesseraeSettingsSelectionStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 12) {
                TesseraeSettingsCheckmark(selected: configuration.isOn)
                configuration.label
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}
