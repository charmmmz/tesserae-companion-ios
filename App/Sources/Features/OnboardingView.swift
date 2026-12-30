import SwiftUI
import TesseraeKit
import UIKit

struct OnboardingActionsBounds: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

struct OnboardingView: View {
    private enum ConnectionType {
        case cloud, selfHosted
    }

    private enum WelcomeStep {
        case nearby, demo
        case manual(address: String?)
    }

    let isChoosingServer: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppModel.self) private var model
    @Environment(ConnectionHost.self) private var connectionHost
    @ScaledMetric(relativeTo: .subheadline) private var nearbyServerRowHeight: CGFloat = 44
    @State private var selectedConnectionType: ConnectionType?
    @State private var welcomeStep: WelcomeStep?
    @State private var manualSetupPresented = false
    @State private var manualServerAddress: String?
    @State private var savedConnectionsPresented = false
    @State private var addingConnection = false
    @State private var availableSavedConnectionIDs: Set<ConnectionID> = []

    init(isChoosingServer: Bool = false) {
        self.isChoosingServer = isChoosingServer
    }

    private var connectionType: ConnectionType {
        if let selectedConnectionType { return selectedConnectionType }
        if model.connectionHealth == .requiresPairing && connectionHost.cloud == nil { return .selfHosted }
        if isChoosingServer { return model.connectionMode == .live ? .selfHosted : .cloud }
        return availableSavedConnections(for: .cloud).isEmpty ? .selfHosted : .cloud
    }

    private var savedConnectionsTitle: LocalizedStringKey {
        switch connectionType {
        case .selfHosted: "Saved Servers"
        case .cloud: "Saved Workspaces"
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if showsSwitcher {
                    switcher
                } else {
                    GeometryReader { viewport in
                        connectionContent(viewport)
                    }
                }
            }
            .navigationDestination(isPresented: $addingConnection) {
                connectionOptions(horizontalPadding: 24)
                    .tesseraeScreenBackground()
                    .navigationTitle("Add Connection")
                    .navigationBarTitleDisplayMode(.inline)
                    .navigationBarBackButtonHidden(connectionHost.isSigningIn)
            }
            .tesseraeMessageCenter()
            .tesseraeScreenBackground(emphasizeGrid: !isChoosingServer)
            .sheet(isPresented: $manualSetupPresented) {
                ManualConnectionView(
                    initialServerAddress: manualServerAddress,
                    onClose: { manualSetupPresented = false },
                    onConnected: { dismiss() }
                )
            }
            .navigationDestination(isPresented: $savedConnectionsPresented) {
                savedConnections
            }
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarVisibility(.visible, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                if isChoosingServer {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", systemImage: "xmark", action: closeChooser)
                            .labelStyle(.iconOnly)
                            .disabled(connectionHost.loginPhase == .committing)
                    }
                } else if case .nearby = welcomeStep {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Back", systemImage: "chevron.backward") { welcomeStep = nil }
                            .labelStyle(.iconOnly)
                    }
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.26), value: welcomeStep != nil)
            .task {
                connectionHost.reloadSavedConnections()
            }
            .task(id: connectionHost.savedConnections.map(\.id)) {
                let available = await connectionHost.availableSavedConnectionIDs()
                guard !Task.isCancelled else { return }
                availableSavedConnectionIDs = available
            }
            .onChange(of: shouldShowServerDiscovery, initial: true) { _, visible in
                guard visible, model.discoveredInstances.isEmpty else { return }
                Task { await model.discoverNearby() }
            }
            .onChange(of: connectionHost.loginError) { _, error in
                if let error { AccessibilityNotification.Announcement(error).post() }
            }
            .onChange(of: model.connectionRevision) { _, _ in
                if isChoosingServer { dismiss() }
            }
        }
        .presentationDetents(isChoosingServer && !dynamicTypeSize.isAccessibilitySize ? [.medium, .large] : [.large])
        .presentationDragIndicator(isChoosingServer ? .visible : .automatic)
        .interactiveDismissDisabled(isChoosingServer && connectionHost.isSigningIn)
    }

    private var showsSwitcher: Bool {
        isChoosingServer && currentConnectionID != nil && !needsCloudConnection
    }

    private var shouldShowServerDiscovery: Bool {
        (!showsSwitcher || addingConnection) && connectionType == .selfHosted
            && welcomeStep == nil && !connectionHost.isSigningIn
    }

    private var navigationTitle: Text {
        switch welcomeStep {
        case .nearby: Text("Nearby Devices")
        case .manual: Text("Connect Manually")
        case .demo: Text("Demo Mode")
        case nil: isChoosingServer ? Text("Tesserae Connections") : Text("")
        }
    }

    private func connectionContent(_ viewport: GeometryProxy) -> some View {
        let isSigningIn = connectionHost.isSigningIn
        let compactBrand = isSigningIn || welcomeStep != nil
        let insets = viewport.safeAreaInsets
        let screenHeight = viewport.size.height + insets.top + insets.bottom
        let spacious = !dynamicTypeSize.isAccessibilitySize && viewport.size.height >= 550
        let brandHeight = spacious ? max(132, screenHeight * 0.43 - insets.top) : 104
        let brandSize: CGFloat = spacious ? (viewport.size.width > 360 ? 104 : 88) : 72
        let headerHeight = isChoosingServer ? 0 : (compactBrand ? TesseraeBrandMark.compactHeaderHeight : brandHeight)

        return VStack(spacing: 0) {
            if !isChoosingServer {
                TesseraeBrandMark(size: brandSize)
                    .scaleEffect(compactBrand ? TesseraeBrandMark.compactSize / brandSize : 1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Tesserae Companion")
                    .accessibilityAddTraits(.isImage)
                    .accessibilityIdentifier("onboarding-brand")
                    .frame(maxWidth: .infinity)
                    .frame(height: headerHeight)
                    .overlay {
                        if case .nearby = welcomeStep {
                            NearbyMaintenanceGuideBadge()
                        }
                    }
            }

            ZStack(alignment: .top) {
                switch welcomeStep {
                case .nearby:
                    NearbyDisplaysView(fromOnboarding: true)
                        .transition(.opacity)
                case .manual(let address):
                    ManualConnectionForm(initialServerAddress: address, onClose: { welcomeStep = nil })
                        .transition(.opacity)
                case .demo:
                    ProgressView()
                        .accessibilityLabel("Demo Mode")
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .transition(.opacity)
                case nil:
                    connectionOptions(horizontalPadding: viewport.size.width > 370 ? 24 : 16)
                        .transition(.opacity)
                }
            }
            .geometryGroup()
        }
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.26), value: isSigningIn)
    }

    private func connectionOptions(horizontalPadding: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                let isSigningIn = connectionHost.isSigningIn
                if !isSigningIn {
                    Picker("Connection Type", selection: Binding(
                        get: { connectionType },
                        set: { selectedConnectionType = $0 }
                    )) {
                        Text("Self-Hosted").tag(ConnectionType.selfHosted)
                        Text("Cloud").tag(ConnectionType.cloud)
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.large)
                    .frame(minHeight: 44)
                    .disabled(connectionHost.isSwitching)
                    .accessibilityIdentifier("connection-type")
                }

                VStack(spacing: 16) {
                    VStack(spacing: ConnectionOptionButtonStyle.rowSpacing) {
                        if isSigningIn || connectionType == .cloud {
                            CloudSignInView()
                                .transition(.opacity)
                        } else {
                            selfHostedConnection
                                .transition(.opacity)
                        }
                        if !showsSwitcher && !isSigningIn && !availableSavedConnections(for: connectionType).isEmpty {
                            Button(savedConnectionsTitle) { savedConnectionsPresented = true }
                                .buttonStyle(ConnectionOptionButtonStyle(option: .savedConnections))
                                .disabled(connectionHost.isSwitching)
                                .accessibilityIdentifier("open-saved-connections")
                        }
                    }
                    if shouldShowServerDiscovery {
                        nearbyServerDiscovery
                            .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: connectionType)

                if !isSigningIn, let error = connectionHost.loginError {
                    ConnectionLoginErrorMessage(message: error)
                }

            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, isChoosingServer ? 20 : 0)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !isChoosingServer && !connectionHost.isSigningIn {
                onboardingAlternatives
                    .anchorPreference(key: OnboardingActionsBounds.self, value: .bounds) { $0 }
                    .padding(.horizontal, horizontalPadding)
                    .padding(.bottom, 20)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
    }

    private var currentConnectionID: ConnectionID? {
        connectionHost.cloud?.fence.connectionID ?? model.activeConnectionFence?.connectionID
    }

    private var needsCloudConnection: Bool {
        connectionHost.cloud.map { $0.needsSignIn || $0.isRestricted } ?? false
    }

    private func availableSavedConnections(for type: ConnectionType) -> [SavedConnection] {
        connectionHost.savedConnections.filter { connection in
            guard availableSavedConnectionIDs.contains(connection.id) else { return false }
            switch (type, connection.identity) {
            case (.selfHosted, .selfHosted): return true
            case (.cloud, .cloud): return connection.id != currentConnectionID || !needsCloudConnection
            default: return false
            }
        }
    }

    private var switcher: some View {
        List {
            if !availableSavedConnections(for: .selfHosted).isEmpty {
                TesseraeSettingsSection("Saved Servers") { savedRows(for: .selfHosted) }
            }
            if !availableSavedConnections(for: .cloud).isEmpty {
                TesseraeSettingsSection("Saved Workspaces") { savedRows(for: .cloud) }
            }
            TesseraeSettingsSection {
                Button {
                    addingConnection = true
                } label: {
                    TesseraeSettingsLabel(title: "Add Connection", symbol: "plus")
                }
                .accessibilityIdentifier("add-connection")
                .disabled(connectionHost.pendingSwitch != nil || connectionHost.isSwitching || connectionHost.isSigningIn)
                if let error = connectionHost.loginError {
                    ConnectionLoginErrorMessage(message: error)
                }
            }
        }
        .tesseraeSettingsLayout()
    }

    private func savedRows(for type: ConnectionType) -> some View {
        let pending = connectionHost.pendingSwitch
        let checkedID = pending == nil ? currentConnectionID : pending?.from
        let busy = pending != nil || connectionHost.isSwitching || connectionHost.loginPhase == .committing
        return ForEach(availableSavedConnections(for: type)) { connection in
            let switching = connection.id == pending?.to
            let failed = connection.id == connectionHost.failedSwitchID
            let isCurrent = !failed && connection.id == checkedID
            let status: Text = if switching {
                Text("Switching…")
            } else if failed {
                Text("Couldn’t switch. Tap to retry.")
            } else {
                isCurrent ? Text("Current Connection") : Text("")
            }
            Button {
                if isCurrent {
                    if isChoosingServer { closeChooser() }
                    return
                }
                Task {
                    guard connectionHost.pendingSwitch == nil else { return }
                    await connectionHost.select(connection.id)
                }
            } label: {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                    : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    if !dynamicTypeSize.isAccessibilitySize {
                        Image(systemName: connection.localInstance == nil ? "cloud" : "server.rack")
                            .foregroundStyle(TesseraeTheme.accent)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(connection.name)
                            .font(.body.weight(.semibold))
                        Text(connectionAddress(connection.identity))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if switching && dynamicTypeSize.isAccessibilitySize {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                status
                            }
                            .font(.footnote)
                            .accessibilityHidden(true)
                        } else if failed {
                            Label { status } icon: { Image(systemName: "exclamationmark.circle") }
                                .font(.footnote)
                                .foregroundStyle(TesseraeTheme.danger)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityHidden(true)
                        } else if isCurrent && dynamicTypeSize.isAccessibilitySize {
                            Label { status } icon: { Image(systemName: "checkmark") }
                                .font(.footnote)
                                .foregroundStyle(TesseraeTheme.accent)
                                .accessibilityHidden(true)
                        }
                    }
                    if !dynamicTypeSize.isAccessibilitySize {
                        Spacer(minLength: 8)
                        if switching {
                            ProgressView().controlSize(.small)
                                .accessibilityHidden(true)
                        } else if isCurrent {
                            Image(systemName: "checkmark")
                                .fontWeight(.semibold)
                                .foregroundStyle(TesseraeTheme.accent)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(busy)
            .accessibilityValue(status)
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            .accessibilityIdentifier("saved-connection-\(connection.id.rawValue)")
        }
        .onChange(of: connectionHost.failedSwitchID) { _, failedID in
            guard let failedID, availableSavedConnections(for: type).contains(where: { $0.id == failedID }) else { return }
            AccessibilityNotification.Announcement(String(localized: "Couldn’t switch. Tap to retry.")).post()
        }
    }

    private var savedConnections: some View {
        List {
            TesseraeSettingsSection {
                savedRows(for: connectionType)
                if let error = connectionHost.loginError {
                    ConnectionLoginErrorMessage(message: error)
                }
            }
        }
        .tesseraeSettingsLayout()
        .tesseraeScreenBackground()
        .navigationTitle(savedConnectionsTitle)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var minimumNearbyServerRowHeight: CGFloat { max(44, nearbyServerRowHeight) }

    private var selfHostedConnection: some View {
        Button("Enter Server Address") {
            openManualSetup()
        }
        .buttonStyle(ConnectionOptionButtonStyle())
        .accessibilityIdentifier("self-hosted-manual-address")
    }

    private var nearbyServerDiscovery: some View {
        VStack(alignment: .leading, spacing: 4) {
            nearbyServersHeader
            if model.discoveredInstances.isEmpty {
                if model.isDiscovering {
                    nearbyServerPlaceholder
                } else if model.discoveryError != nil {
                    Text("Couldn’t search nearby. Check Local Network access in iOS Settings.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(minHeight: minimumNearbyServerRowHeight, alignment: .leading)
                } else {
                    nearbyServerEmptyState
                }
            } else {
                ForEach(model.discoveredInstances) { instance in
                    Button {
                        openManualSetup(address: instance.baseURL.absoluteString)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(instance.name).font(.subheadline.weight(.semibold))
                                Text(instance.baseURL.absoluteString)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.subheadline)
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: minimumNearbyServerRowHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var nearbyServersHeader: some View {
        HStack {
            Text("Nearby Tesserae")
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Group {
                if model.isDiscovering {
                    ProgressView()
                        .accessibilityLabel("Searching for nearby servers…")
                        .accessibilityHidden(model.discoveredInstances.isEmpty)
                } else {
                    Button {
                        Task { await model.discoverNearby() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.body)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Refresh nearby Tesserae servers")
                }
            }
            .frame(width: 44, height: 44)
        }
    }

    private var nearbyServerPlaceholder: some View {
        nearbyServerEmptyState
            .redacted(reason: .placeholder)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Searching for nearby servers…")
            .accessibilityIdentifier("self-hosted-discovery-loading")
    }

    private var nearbyServerEmptyState: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("No nearby servers found")
                    .font(.subheadline.weight(.medium))
                    .accessibilityIdentifier("self-hosted-discovery-empty")
                Text("Check that this device and your server are on the same network.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: minimumNearbyServerRowHeight, alignment: .leading)
    }

    private var onboardingAlternatives: some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                welcomeStep = .nearby
            } label: {
                Text("Nearby Devices")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("onboarding-nearby-devices")

            Button {
                welcomeStep = .demo
                Task {
                    await connectionHost.connectDemo()
                    welcomeStep = nil
                }
            } label: {
                Text("Demo Mode")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("onboarding-demo")
        }
        .buttonStyle(.plain)
        .foregroundStyle(TesseraeTheme.accent)
        .font(.subheadline.weight(.medium))
        .multilineTextAlignment(.center)
    }

    private func connectionAddress(_ identity: ConnectionIdentity) -> String {
        switch identity {
        case let .cloud(issuer, _, _): issuer.host ?? issuer.absoluteString
        case let .selfHosted(service, _): service.absoluteString
        }
    }

    private func openManualSetup(address: String? = nil) {
        if isChoosingServer {
            manualServerAddress = address
            manualSetupPresented = true
        } else {
            welcomeStep = .manual(address: address)
        }
    }

    private func closeChooser() {
        if connectionHost.canCancelLogin, !connectionHost.cancelCloudSignIn() { return }
        dismiss()
    }
}

private struct ManualConnectionView: View {
    let initialServerAddress: String?
    let onClose: () -> Void
    let onConnected: () -> Void

    var body: some View {
        NavigationStack {
            ManualConnectionForm(initialServerAddress: initialServerAddress, onClose: onClose,
                                 onConnected: onConnected)
                .tesseraeScreenBackground()
                .navigationTitle("Connect Manually")
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct ManualConnectionForm: View {
    @Environment(ConnectionHost.self) private var connectionHost
    @State private var serverAddress: String
    @State private var pairingCode: String
    @State private var connectionTask: Task<Void, Never>?
    @State private var connectionError: String?
    private let onClose: () -> Void
    private let onConnected: () -> Void

    init(
        initialServerAddress: String? = nil,
        onClose: @escaping () -> Void,
        onConnected: @escaping () -> Void = {}
    ) {
        self.onClose = onClose
        self.onConnected = onConnected
        _serverAddress = State(
            initialValue: initialServerAddress
                ?? ProcessInfo.processInfo.environment["TESSERAE_SERVER_URL"]
                ?? "http://tesserae.local:8765"
        )
        _pairingCode = State(
            initialValue: ProcessInfo.processInfo.environment["TESSERAE_PAIRING_CODE"] ?? ""
        )
    }

    var body: some View {
        Form {
            Section("Server") {
                TextField("http://host:port", text: $serverAddress)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                TextField("Pairing code", text: $pairingCode)
                    .keyboardType(.numberPad)
            }

            Section {
                Text("Pair with the one-time code shown by your server.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", systemImage: "xmark") {
                    connectionTask?.cancel()
                    onClose()
                }
                .labelStyle(.iconOnly)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Connect") {
                    guard let url = URL(string: serverAddress) else {
                        connectionError = String(
                            localized: "The server URL is invalid."
                        )
                        return
                    }
                    guard !pairingCode.isEmpty else {
                        connectionError = String(
                            localized: "Enter the one-time pairing code shown by Tesserae."
                        )
                        return
                    }
                    connectionTask = Task {
                        let connected = await connectionHost.connectLocal(
                            baseURL: url,
                            code: pairingCode,
                            clientName: UIDevice.current.name,
                            onFailure: { connectionError = $0 }
                        )
                        if connected {
                            onClose()
                            onConnected()
                        }
                        connectionTask = nil
                    }
                }
                .disabled(connectionTask != nil)
            }
            if connectionTask != nil {
                ToolbarItem(placement: .principal) { ProgressView() }
            }
        }
        .onDisappear { connectionTask?.cancel() }
        .alert("Unable to Connect", isPresented: Binding(
            get: { connectionError != nil },
            set: { if !$0 { connectionError = nil } }
        )) {
            Button("OK", role: .cancel) { connectionError = nil }
        } message: {
            Text(connectionError ?? "")
        }
    }
}
