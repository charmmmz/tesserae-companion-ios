import SwiftUI
import TesseraeKit

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @Environment(ConnectionHost.self) private var host
    @Environment(SetupNetworkStore.self) private var networks
    @Environment(RemindersBridgeModel.self) private var reminders
    @Environment(HealthBridgeModel.self) private var health
    @State private var hapticFeedbackEnabled = TesseraeHapticSettings.isEnabled
    @State private var serversPresented = false
    @State private var detailsPresented = false
    @State private var loadedNetworks = false

    var body: some View {
        NavigationStack {
            Form {
                connection
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                TesseraeSettingsSection("Displays") {
                    if host.cloud != nil || model.connectionMode != .demo {
                        NavigationLink {
                            NearbyDisplaysView()
                        } label: {
                            TesseraeSettingsLabel(
                                title: "Nearby Setup & Maintenance",
                                symbol: "dot.radiowaves.left.and.right"
                            )
                        }
                    }
                    NavigationLink {
                        KnownNetworksView()
                    } label: {
                        TesseraeSettingsLabel(
                            title: "Known Networks", symbol: "wifi",
                            value: loadedNetworks ? networks.networks.count.formatted() : nil
                        )
                    }
                    .accessibilityIdentifier("settings-known-networks")
                }

                if host.cloud == nil { personalDataSection }

                TesseraeSettingsSection("General") {
                    Toggle(isOn: $hapticFeedbackEnabled) {
                        TesseraeSettingsLabel(title: "Haptic Feedback", symbol: "hand.tap")
                    }
                    .accessibilityIdentifier("settings-haptics")
                    NavigationLink {
                        AboutTesseraeView()
                    } label: {
                        TesseraeSettingsLabel(
                            title: "About Tesserae", symbol: "info.circle", value: AboutTesseraeView.version
                        )
                    }
                    .accessibilityIdentifier("settings-about")
                }
            }
            .tesseraeSettingsLayout()
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .tesseraeScreenBackground()
            .tesseraeMessageCenter()
            .task {
                // Leave the count blank on failure. Known Networks presents the error.
                do {
                    try await networks.load(aliases: host.setupNetworkAliases)
                    loadedNetworks = true
                } catch {
                    loadedNetworks = false
                }
            }
            .onChange(of: hapticFeedbackEnabled) { _, isEnabled in
                TesseraeHapticSettings.isEnabled = isEnabled
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(isPresented: $detailsPresented) {
                if let cloud = host.cloud {
                    CloudAccountSettings(model: cloud) { serversPresented = true }
                } else {
                    ServerDetailsView { serversPresented = true }
                }
            }
            .sheet(isPresented: $serversPresented) {
                OnboardingView(isChoosingServer: true)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .labelStyle(.iconOnly)
                }
            }
        }
        .interactiveDismissDisabled()
    }

    @ViewBuilder
    private var connection: some View {
        if let cloud = host.cloud {
            let account = cloud.snapshot?.account
            ConnectionSummary(
                name: account?.tenant.name ?? String(localized: "Cloud Account"),
                detail: cloud.connectionProblem ?? account.map {
                    let role = String(localized: $0.role == "owner" ? "Owner" : "Member")
                    return "Tesserae Cloud · \(role)"
                } ?? String(localized: "Loading Cloud…"),
                connected: account != nil && cloud.connectionProblem == nil,
                identifier: "cloud-account-settings",
                showDetails: { detailsPresented = true },
                choose: { serversPresented = true }
            )
        } else if let instance = model.activeInstance {
            let demo = model.connectionMode == .demo
            ConnectionSummary(
                name: demo ? String(localized: "Demo Mode") : instance.name,
                detail: demo ? String(localized: "Local data")
                    : "\(String(localized: "Self-Hosted")) · \(model.connectionHealth.displayName)",
                connected: !demo && model.connectionHealth == .connected,
                identifier: "local-server-details",
                showDetails: { detailsPresented = true },
                choose: { serversPresented = true }
            )
        } else {
            Button("Choose Connection", systemImage: "arrow.triangle.swap") { serversPresented = true }
                .accessibilityIdentifier("choose-connection")
        }
    }

    private var personalDataSection: some View {
        let remindersState = PersonalDataSyncState.reminders(
            isSupported: model.supportsRemindersPersonalData, model: reminders
        )
        let healthState = PersonalDataSyncState.health(
            isSupported: model.supportsHealthSummaryPersonalData, model: health
        )
        return TesseraeSettingsSection("Data & Privacy") {
            NavigationLink {
                RemindersBridgeView()
            } label: {
                TesseraeSettingsLabel(
                    title: "Reminders", symbol: "checklist",
                    value: reminders.settingsSummary(isSupported: model.supportsRemindersPersonalData),
                    valueColor: remindersState.tint
                )
            }
            .accessibilityIdentifier("settings-reminders")
            NavigationLink {
                HealthBridgeView()
            } label: {
                TesseraeSettingsLabel(
                    title: "Health", symbol: "heart", value: healthState.settingsLabel, valueColor: healthState.tint
                )
            }
            .accessibilityIdentifier("settings-health")
            NavigationLink {
                LocalActivitySettings()
            } label: {
                TesseraeSettingsLabel(title: "Local Activity", symbol: "clock.arrow.circlepath")
            }
            .accessibilityIdentifier("settings-local-activity")
        }
    }
}

private struct ConnectionSummary: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let name: String
    let detail: String
    let connected: Bool
    let identifier: String
    let showDetails: () -> Void
    let choose: () -> Void

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Button(action: showDetails) {
                HStack(spacing: 12) {
                    TesseraeBrandMark(size: 48)
                        .overlay(alignment: .bottomTrailing) {
                            if connected {
                                Circle()
                                    .fill(TesseraeTheme.success)
                                    .stroke(TesseraeTheme.surface, lineWidth: 2)
                                    .frame(width: 12, height: 12)
                                    .accessibilityHidden(true)
                            }
                        }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name).font(.headline)
                        Text(detail).font(.footnote).foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .accessibilityHint("Show connection details")
            .accessibilityIdentifier(identifier)

            if typeSize.isAccessibilitySize { Divider() } else { Divider().frame(height: 30) }
            Button(action: choose) {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.left.arrow.right")
                    Text("Switch")
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(TesseraeTheme.accent)
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
            }
            .accessibilityLabel("Choose Connection")
            .accessibilityIdentifier("choose-connection")
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
        .tesseraeCard()
    }
}

private struct AboutTesseraeView: View {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    var body: some View {
        Form {
            TesseraeSettingsSection {
                TesseraeSettingsIdentity(
                    title: "Tesserae Companion", subtitle: String(localized: "Official Tesserae iOS app")
                )
            }
            TesseraeSettingsSection {
                let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
                LabeledContent("App Version", value: build.isEmpty ? Self.version : "\(Self.version) (\(build))")
                TesseraeSettingsWebLink(
                    title: "Source Code", symbol: "chevron.left.forwardslash.chevron.right",
                    destination: URL(string: "https://github.com/charmmmz/tesserae-companion-ios")!
                )
            }
        }
        .tesseraeSettingsLayout()
        .tesseraeScreenBackground()
        .navigationTitle("About Tesserae")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LocalActivitySettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var confirming = false

    var body: some View {
        Form {
            TesseraeSettingsSection {
                Button("Clear Activity on This Device", systemImage: "trash", role: .destructive) {
                    confirming = true
                }
                .disabled(model.isClearingLocalActivity || model.activeInstance == nil)
                .accessibilityIdentifier("clear-local-activity")
            } header: {
                if let instance = model.activeInstance { Text(instance.name) }
            }
        }
        .tesseraeSettingsLayout()
        .tesseraeScreenBackground()
        .navigationTitle("Local Activity")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Clear Local Activity?", isPresented: $confirming) {
            Button("Clear Local Activity", role: .destructive) {
                Task {
                    if await model.clearLocalActivity() { dismiss() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Clears local activity for this connection. Server history is hidden here and kept on the server.")
        }
    }
}

extension RemindersBridgeModel {
    func settingsSummary(isSupported: Bool) -> String {
        let status = PersonalDataSyncState.reminders(isSupported: isSupported, model: self).settingsLabel
        guard isSupported, authorizationState == .fullAccess, isEnabled || !selectedListIDs.isEmpty else {
            return status
        }
        let count = selectedListIDs.count
        let selection = count == 1
            ? String(localized: "1 list")
            : String.localizedStringWithFormat(String(localized: "%lld lists"), count)
        return "\(selection) · \(status)"
    }
}

private struct ServerDetailsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @Environment(ConnectionHost.self) private var connectionHost
    @State private var confirmsUnpair = false
    @State private var unpairingSession: CompanionConnectionSession?
    let onChooseConnection: () -> Void

    var body: some View {
        Form {
            if let instance = model.activeInstance {
                TesseraeSettingsSection {
                    TesseraeSettingsIdentity(title: instance.name, subtitle: instance.baseURL.absoluteString)
                }
                TesseraeSettingsSection("Connection") {
                    TesseraeSettingsLabel(
                        title: "Status", symbol: model.connectionHealth == .connected
                            ? "checkmark.circle" : "antenna.radiowaves.left.and.right.slash",
                        value: statusValue,
                        valueColor: model.connectionHealth == .connected ? TesseraeTheme.success : .secondary
                    )
                    Button(action: onChooseConnection) {
                        ConnectionActionLabel(title: "Choose Connection", icon: "arrows-left-right")
                    }
                    .buttonStyle(.plain)
                    .disabled(connectionHost.isSwitching)
                    if model.connectionMode == .live {
                        TesseraeSettingsWebLink(
                            title: "Open Tesserae Web", symbol: "safari",
                            destination: URL(string: instance.webURL) ?? instance.baseURL
                        )
                    }
                }

                TesseraeSettingsSection("Server Information") {
                    LabeledContent("Tesserae Version", value: model.capabilities?.serverVersion ?? instance.serverVersion)
                    if let capabilities = model.capabilities {
                        LabeledContent("Companion API", value: "v\(capabilities.api.version)")
                    }
                }

                ConnectionActions { connectionActions }
                    .disabled(actionsDisabled)
            }
        }
        .tesseraeSettingsLayout()
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        .tesseraeScreenBackground()
        .navigationTitle("Server Details")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Unpair This Server?", isPresented: $confirmsUnpair, presenting: unpairingSession) { session in
            Button("Cancel", role: .cancel) { }
            Button("Unpair", role: .destructive) { signOut(session) }
        } message: { _ in
            Text("You’ll need a new pairing code to connect again.")
        }
    }

    @ViewBuilder
    private var connectionActions: some View {
        if model.connectionMode == .demo {
            Button(role: .destructive) {
                if let session = model.connectionSession { signOut(session) }
            } label: {
                ConnectionActionLabel(title: "Exit Demo", icon: "x")
            }
        } else {
            if model.activeConnectionFence != nil {
                Button {
                    guard let session = model.connectionSession else { return }
                    Task {
                        await connectionHost.disconnectLocal(expected: session)
                        if model.activeInstance == nil { dismiss() }
                    }
                } label: {
                    ConnectionActionLabel(title: "Disconnect", icon: "x")
                }
                .accessibilityHint("Keep this pairing so you can reconnect later.")
                .accessibilityIdentifier("disconnect-local-server")
            }
            Button(role: .destructive) {
                guard let session = model.connectionSession else { return }
                unpairingSession = session
                confirmsUnpair = true
            } label: {
                ConnectionActionLabel(title: "Unpair", icon: "link-break")
            }
            .accessibilityHint("You’ll need a new pairing code to connect again.")
            .accessibilityIdentifier("unpair-local-server")
        }
    }

    private var actionsDisabled: Bool {
        connectionHost.isSwitching || model.connectionSession == nil
    }

    private func signOut(_ session: CompanionConnectionSession) {
        Task {
            await connectionHost.signOut(expectedLocal: session)
            if model.activeInstance == nil { dismiss() }
        }
    }

    private var statusValue: String {
        model.connectionMode == .demo
            ? String(localized: "Demo Mode")
            : model.connectionHealth.displayName
    }
}

private extension AppModel.ConnectionHealth {
    var displayName: String {
        switch self {
        case .idle:
            String(localized: "Not connected")
        case .restoring:
            String(localized: "Restoring")
        case .connected:
            String(localized: "Connected")
        case .offline:
            String(localized: "Server connection issue")
        case .requiresPairing:
            String(localized: "Pair again")
        }
    }
}
