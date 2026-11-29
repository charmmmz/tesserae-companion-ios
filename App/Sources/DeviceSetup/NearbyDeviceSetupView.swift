import SwiftUI
import TesseraeKit

struct NearbyDeviceSetupView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum Screen: Equatable {
        case introduction
        case authentication
        case connecting
        case server
        case wifi
        case maintenance
        case maintenanceAction
        case complete
    }

    private enum ServerTarget: Hashable {
        case connectedSelfHosted
        case saved(ConnectionID)
        case manual
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppModel.self) private var model
    @Environment(ConnectionHost.self) private var host
    @Environment(NearbyDeviceManager.self) private var nearby
    @Environment(SetupNetworkStore.self) private var setupNetworks

    let device: NearbyTesseraeDevice

    @State private var screen: Screen = .introduction
    @State private var scannerPresented = false
    @State private var selectedSSID = ""
    @State private var customSSID = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var savePassword = false
    @State private var localError: String?
    @State private var clearWiFiConfirmationPresented = false
    @State private var factoryResetConfirmationPresented = false
    @State private var recentEventsExpanded = false
    @State private var selectedDetent: PresentationDetent = .height(360)
    @State private var changingServer = false
    @State private var useDisplayWiFi = false
    @State private var isLoadingPassword = false
    @State private var passwordLoad: Task<Void, Never>?
    @State private var serverTarget: ServerTarget = .manual
    @State private var serverAddress = ""
    @State private var serverPairingCode = ""

    private var isPicPakMaintenance: Bool {
        nearby.resolvedHardware == .picPak42 && device.mode == .maintenance
    }

    private var hardwarePresentation: DisplayHardwarePresentation {
        nearby.hardwarePresentation(for: device)
    }

    private var manufacturerName: String {
        hardwarePresentation.brand?.displayName ?? String(localized: "Not reported")
    }

    private var modelName: String {
        hardwarePresentation.modelName
            ?? nearby.deviceInfo?.model
            ?? nearby.diagnostics?.model
            ?? String(localized: "Not reported")
    }

    @ViewBuilder
    private var displayIdentityRows: some View {
        LabeledContent("Manufacturer", value: manufacturerName)
        LabeledContent("Model", value: modelName)
    }

    var body: some View {
        NavigationStack {
            Group {
                switch screen {
                case .introduction: accessibleStep { introduction }
                case .authentication: accessibleStep { authentication }
                case .connecting: accessibleStep { connecting }
                case .server: serverSetup
                case .wifi: wifiSetup
                case .maintenance: maintenance
                case .maintenanceAction: accessibleStep { maintenanceAction }
                case .complete: accessibleStep { completion }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .tesseraeScreenBackground()
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if showsToolbarCloseButton {
                    ToolbarItem(placement: .cancellationAction) {
                        Group {
                            if device.mode == .maintenance && (screen == .wifi || screen == .server) {
                                Button("Cancel", systemImage: "xmark") {
                                    changingServer = false
                                    serverPairingCode = ""
                                    screen = .maintenance
                                }
                                .labelStyle(.iconOnly)
                            } else {
                                Button {
                                    closeSheet()
                                } label: {
                                    Label("Close", systemImage: "xmark")
                                        .labelStyle(.iconOnly)
                                }
                            }
                        }
                        .disabled(isSubmitting || nearby.isSavingScreenMode)
                    }
                }
            }
        }
        .presentationDetents(
            dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(360), .height(480), .large],
            selection: $selectedDetent
        )
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .interactiveDismissDisabled(isSubmitting || nearby.isSavingScreenMode)
        .fullScreenCover(isPresented: $scannerPresented) {
            NavigationStack {
                DeviceSetupQRScanner { value in
                    do {
                        let code = try nearby.parseQRCode(value)
                        scannerPresented = false
                        screen = .connecting
                        nearby.connect(to: device, qrCode: code)
                    } catch {
                        localError = error.localizedDescription
                    }
                } onError: { message in
                    scannerPresented = false
                    localError = message
                }
                .ignoresSafeArea()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", systemImage: "xmark") { scannerPresented = false }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .alert("Unable to Continue", isPresented: Binding(
            get: { localError != nil },
            set: { if !$0 { localError = nil } }
        )) {
            Button("OK", role: .cancel) { localError = nil }
        } message: {
            Text(localError ?? "")
        }
        .onChange(of: nearby.connectionState) { _, state in
            switch state {
            case .ready:
                if cloudTarget == nil {
                    screen = device.mode == .maintenance ? .maintenance : .wifi
                }
            case .configured:
                isSubmitting = false
                serverPairingCode = ""
                rememberConfiguredNetwork()
                if let cloudTarget, let cloud = host.cloud, cloudTarget.id == cloud.fence.connectionID {
                    Task { await cloud.refresh() }
                }
            case .performingMaintenanceAction:
                isSubmitting = true
                screen = .maintenanceAction
            case .restarting:
                isSubmitting = false
                screen = .maintenanceAction
            case .failed(let message):
                isSubmitting = false
                screen = .authentication
                localError = message
            default:
                break
            }
        }
        .onChange(of: dynamicTypeSize, initial: true) { _, _ in
            selectedDetent = preferredDetent(for: screen)
        }
        .onChange(of: screen) { _, newScreen in
            withAnimation(reduceMotion ? nil : .snappy) {
                selectedDetent = preferredDetent(for: newScreen)
            }
        }
        .onChange(of: nearby.cloudPairingError) { _, message in
            guard let message, cloudTarget != nil else { return }
            isSubmitting = false
            localError = message
        }
        .task {
            do { try await setupNetworks.load(aliases: host.setupNetworkAliases) }
            catch { localError = error.localizedDescription }
        }
    }

    @ViewBuilder
    private func accessibleStep<Content: View>(@ViewBuilder content: @escaping () -> Content) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            GeometryReader { geometry in
                ScrollView {
                    content().frame(minHeight: geometry.size.height)
                }
            }
        } else {
            content()
        }
    }

    private var introduction: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            TesseraeEInkDisplayArtwork(isMaintenance: device.mode == .maintenance)
            VStack(spacing: 5) {
                Text(device.mode == .setup
                     ? "Ready to Set Up"
                     : "Maintenance Mode")
                    .font(.title2.bold())
                DisplayHardwareBadge(presentation: hardwarePresentation, fallbackModelName: String(localized: "Nearby Display"))
            }
            Spacer(minLength: 0)
            if host.cloud != nil && device.mode == .setup {
                Label("Use the display’s setup hotspot, or enter Maintenance on the display.", systemImage: "wifi")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if host.cloud == nil && model.activeInstance == nil {
                Label(
                    device.mode == .setup
                        ? "Connect this app to a Tesserae Server first."
                        : "Bluetooth maintenance works without a server.",
                    systemImage: "server.rack"
                )
                .font(.footnote)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(.secondary)
            } else if !model.supportsDeviceSetup && device.mode == .setup {
                Label(
                    "Update your Tesserae Server to continue.",
                    systemImage: "arrow.down.app"
                )
                .font(.footnote)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(.secondary)
            }
            Button("Continue") { screen = .authentication }
                .buttonStyle(.borderedProminent)
                .tint(TesseraeTheme.accentFill)
                .foregroundStyle(.white)
                .controlSize(.large)
                .disabled(
                    device.mode == .setup
                        && (model.activeInstance == nil || !model.supportsDeviceSetup)
                )
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 18)
    }

    private var authentication: some View {
        let scan = Label("Scan Code", systemImage: "camera")
        let passkey = Label("Enter 6-Digit Code", systemImage: "circle.grid.3x3.fill")

        return VStack(spacing: 20) {
            Spacer()
            Image(systemName: "qrcode.viewfinder")
                .font(.system(size: 54))
                .foregroundStyle(.tint)
            Text("Use the QR code or 6-digit code on the display.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            VStack(spacing: 12) {
                Button {
                    scannerPresented = true
                } label: {
                    verificationLabel(scan, matching: passkey)
                }
                .buttonStyle(.borderedProminent)
                .tint(TesseraeTheme.accentFill)
                .foregroundStyle(.white)

                Button {
                    screen = .connecting
                    nearby.connect(to: device, qrCode: nil)
                } label: {
                    verificationLabel(passkey, matching: scan)
                }
                .buttonStyle(.bordered)
            }
            .buttonBorderShape(.capsule)
            .controlSize(.large)
        }
        .padding(28)
    }

    private func verificationLabel(_ label: Label<Text, Image>, matching other: Label<Text, Image>) -> some View {
        // Match the taller label after wrapping at the current width and Dynamic Type size.
        ZStack {
            other.hidden()
            label
        }
        .font(.body.weight(.semibold))
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }

    private var connecting: some View {
        VStack(spacing: 18) {
            ProgressView()
                .controlSize(.large)
            Text(nearby.statusMessage ?? "Connecting securely…")
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            Text("Keep your device close.")
                .foregroundStyle(.secondary)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var wifiSetup: some View {
        let knownNetworks = setupNetworks.networks
        let knownSSIDs = Set(knownNetworks.map(\.ssid))
        let otherNetworks = nearby.networks.filter { !knownSSIDs.contains($0.ssid) }

        return Form {
            Section("Display") {
                displayIdentityRows
            }

            if changingServer {
                Section("New Server") {
                    Text(cloudTarget?.name ?? targetServerURL?.absoluteString ?? "")
                        .font(.callout)
                        .textSelection(.enabled)
                    if !isPicPakMaintenance {
                        Button("Edit Server") { screen = .server }
                    }
                }
            }

            if cloudTarget != nil, let ssid = nearby.diagnostics?.ssid {
                Section {
                    Toggle("Use Display’s Wi-Fi", isOn: $useDisplayWiFi)
                        .onChange(of: useDisplayWiFi) { _, useSaved in
                            if !useSaved { nearby.scanWiFi() }
                        }
                } footer: {
                    Text(ssid)
                }
            }

            if !useDisplayWiFi && !knownNetworks.isEmpty {
                Section {
                    ForEach(knownNetworks) { knownNetwork in
                        Button {
                            selectNetwork(knownNetwork.ssid)
                        } label: {
                            HStack {
                                if let scanned = nearby.networks.first(where: {
                                    $0.ssid == knownNetwork.ssid
                                }) {
                                    Image(systemName: wifiSymbol(for: scanned.rssi))
                                } else {
                                    Image(systemName: "wifi")
                                        .foregroundStyle(.secondary)
                                }
                                Text(knownNetwork.ssid)
                                Spacer()
                                if knownNetwork.hasSavedPassword {
                                    Image(systemName: "key.fill")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if selectedSSID == knownNetwork.ssid {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                } header: {
                    Text("Known Networks")
                } footer: {
                    Text("Saved by Tesserae on this device.")
                }
            }

            if !useDisplayWiFi {
                Section {
                    if otherNetworks.isEmpty {
                        HStack {
                            ProgressView()
                            Text(nearby.statusMessage ?? "Scanning…")
                                .foregroundStyle(.secondary)
                        }
                        Button("Scan Again") { nearby.scanWiFi() }
                    } else {
                        ForEach(otherNetworks) { network in
                            Button {
                                selectNetwork(network.ssid)
                            } label: {
                                HStack {
                                    Image(systemName: wifiSymbol(for: network.rssi))
                                    Text(network.ssid)
                                    Spacer()
                                    if network.isSecure {
                                        Image(systemName: "lock.fill")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    if selectedSSID == network.ssid {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(.tint)
                                    }
                                }
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                    TextField("Other network name", text: $customSSID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: customSSID) { _, newValue in
                            guard !newValue.trimmingCharacters(
                                in: .whitespacesAndNewlines
                            ).isEmpty else { return }
                            selectedSSID = ""
                            passwordLoad?.cancel()
                            isLoadingPassword = false
                            password = ""
                            savePassword = false
                        }
                } header: {
                    Text(knownNetworks.isEmpty ? "Wi-Fi Networks" : "Other Networks")
                }
            }

            if !useDisplayWiFi && requiresWiFiPassword {
                Section("Password") {
                    SecureField("Wi-Fi password", text: $password)
                        .textContentType(.password)
                        .disabled(isLoadingPassword)
                    Toggle("Save on this device", isOn: $savePassword)
                        .disabled(isLoadingPassword)
                }
            }

            Section {
                Button(configurationButtonTitle) { submitConfiguration() }
                    .disabled(
                        isSubmitting || (!useDisplayWiFi && (chosenSSID.isEmpty || isLoadingPassword))
                            || (cloudTarget != nil && !useDisplayWiFi && requiresWiFiPassword && password.isEmpty)
                            || (changingServer && !canContinueServerChange)
                    )
            } footer: {
                if cloudTarget != nil {
                    Text(nearby.statusMessage ?? String(localized: "The display connects to Wi-Fi, then registers with Tesserae Cloud."))
                } else {
                    Text(isPicPakMaintenance
                         ? "Saved after Wi-Fi connects. Server settings stay unchanged."
                         : "Saved only after Wi-Fi and server checks pass.")
                }
            }
        }
        .disabled(isSubmitting)
        .scrollContentBackground(.hidden)
    }

    private var configurationButtonTitle: LocalizedStringKey {
        if isSubmitting { return "Connecting…" }
        if cloudTarget != nil { return "Add to Tesserae Cloud" }
        if changingServer { return "Change Server" }
        return isPicPakMaintenance ? "Save Wi-Fi" : "Connect Display"
    }

    private var selectedSavedConnection: SavedConnection? {
        guard case let .saved(id) = serverTarget else { return nil }
        return host.savedConnections.first { $0.id == id }
    }

    private var cloudTarget: SavedConnection? {
        guard changingServer, let selected = selectedSavedConnection, case .cloud = selected.identity else { return nil }
        return selected
    }

    private var currentCloudRegistration: String? {
        guard let cloud = host.cloud, let info = nearby.deviceInfo,
              let account = cloud.snapshot?.account else { return nil }
        let registered = cloud.devices.contains { device in
            if device.id == info.id { return true }
            guard let mac = info.hardwareMAC else { return false }
            return nearby.displayRecords.serverRecord(displayID: device.id,
                serverID: cloud.fence.connectionID.rawValue)?.associationMAC == mac
        }
        return registered ? account.tenant.name : nil
    }

    private var savedPairingConnections: [SavedConnection] {
        host.savedConnections.filter { connection in
            switch connection.identity {
            case .selfHosted:
                guard let instance = connection.localInstance else { return false }
                return !model.supportsDeviceSetup || model.activeInstance != instance
            case let .cloud(issuer, _, _):
                guard nearby.deviceInfo?.cloudPairingURL == issuer, nearby.deviceInfo?.hardwareMAC != nil,
                      nearby.screenMode != .bluetooth else { return false }
                if let cloud = host.cloud, cloud.fence.connectionID == connection.id {
                    return currentCloudRegistration == nil
                }
                return true
            }
        }
    }

    private var targetServerURL: URL? {
        let address: String? = switch serverTarget {
        case .connectedSelfHosted: model.activeInstance?.baseURL.absoluteString
        case .saved: selectedSavedConnection?.localInstance?.baseURL.absoluteString
        case .manual: serverAddress
        }
        return address.flatMap(BLESetupConfiguration.serverURL(from:))
    }

    private var canContinueServerChange: Bool {
        if let cloudTarget {
            return savedPairingConnections.contains { $0.id == cloudTarget.id }
        }
        guard targetServerURL != nil else { return false }
        return switch serverTarget {
        case .connectedSelfHosted: model.supportsDeviceSetup
        case .saved: true
        case .manual: BLESetupConfiguration.isValidPairingCode(serverPairingCode)
        }
    }

    private func startServerChange() {
        changingServer = true
        serverAddress = ""
        serverPairingCode = ""
        let selfHosted = savedPairingConnections.filter { $0.localInstance != nil }
        serverTarget = if model.supportsDeviceSetup {
            .connectedSelfHosted
        } else if selfHosted.count == 1, let connection = selfHosted.first {
            .saved(connection.id)
        } else {
            .manual
        }
        screen = .server
    }

    private func continueServerChange() {
        passwordLoad?.cancel()
        isLoadingPassword = false
        selectedSSID = ""
        customSSID = ""
        password = ""
        savePassword = false
        useDisplayWiFi = cloudTarget != nil && nearby.diagnostics?.isWiFiConfigured == true
            && nearby.diagnostics?.ssid != nil
        screen = .wifi
        if !useDisplayWiFi {
            if let ssid = nearby.diagnostics?.ssid { selectNetwork(ssid) }
            nearby.scanWiFi()
        }
    }

    private var serverSetup: some View {
        Form {
            Section("New Server") {
                Picker("Server", selection: $serverTarget) {
                    if model.supportsDeviceSetup, let instance = model.activeInstance {
                        Text("Self-Hosted: \(instance.name)").tag(ServerTarget.connectedSelfHosted)
                    }
                    ForEach(savedPairingConnections) { connection in
                        if connection.localInstance != nil {
                            Text("Self-Hosted: \(connection.name)").tag(ServerTarget.saved(connection.id))
                        } else {
                            Text("Cloud: \(connection.name)").tag(ServerTarget.saved(connection.id))
                        }
                    }
                    Text("Self-Hosted: Enter Manually").tag(ServerTarget.manual)
                }
                .accessibilityIdentifier("nearby-server-target")
                if let name = currentCloudRegistration {
                    Label("Already registered in \(name)", systemImage: "checkmark.icloud")
                        .foregroundStyle(.secondary)
                }
            }

            if serverTarget == .manual {
                Section {
                    TextField("Server URL", text: $serverAddress, prompt: Text(verbatim: "https://tesserae.example.com"))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Server URL")
                        .accessibilityIdentifier("nearby-server-url")
                    SecureField("Device Pairing Code", text: $serverPairingCode)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .accessibilityLabel("Device Pairing Code")
                        .accessibilityIdentifier("nearby-server-pairing-code")
                } footer: {
                    Text("Enter a six-digit device pairing code from the new server, not the Bluetooth code on the display.")
                }
            } else if let targetServerURL {
                Section {
                    Text(targetServerURL.absoluteString)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                } footer: {
                    Text("A one-time device pairing code will be requested when you submit.")
                }
            }

            Section {
                Button("Continue to Wi-Fi") { continueServerChange() }
                    .disabled(!canContinueServerChange)
                    .accessibilityIdentifier("nearby-server-continue")
            } footer: {
                Text("Confirm Wi-Fi next. The display saves the new server after connection checks pass, then restarts to register there.")
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var maintenance: some View {
        Form {
            if let error = nearby.displayRecords.storageError {
                Section {
                    Text(error).font(.footnote).foregroundStyle(TesseraeTheme.warning)
                }
            }
            if let diagnostics = nearby.diagnostics {
                Section {
                    displayIdentityRows
                    LabeledContent("Firmware", value: diagnostics.firmware)
                    LabeledContent(
                        "Battery",
                        value: diagnostics.batteryPercent.map { "\($0)%" } ?? "—"
                    )
                    if diagnostics.batteryMillivolts > 0 {
                        LabeledContent("Voltage", value: String(format: "%.2f V", Double(diagnostics.batteryMillivolts) / 1000))
                    }
                    if isPicPakMaintenance,
                       let speed = nearby.refreshSpeedSetting.confirmedValue {
                        Picker(selection: Binding(
                            get: { nearby.refreshSpeedSetting.confirmedValue ?? speed },
                            set: { nearby.setRefreshSpeed($0) }
                        )) {
                            ForEach(BLERefreshSpeed.allCases, id: \.self) { option in
                                Text(option.displayName).tag(option)
                            }
                        } label: {
                            HStack {
                                Text("Refresh Speed")
                                if nearby.refreshSpeedSetting.isSaving {
                                    ProgressView()
                                        .accessibilityLabel("Saving refresh speed")
                                }
                            }
                        }
                        .disabled(
                            nearby.isSavingScreenMode
                                || nearby.refreshSpeedSetting.isSaving
                                || nearby.refreshSpeedSetting.needsReadback
                                || nearby.connectionState != .ready
                        )
                        .accessibilityIdentifier("nearby-refresh-speed")
                        .accessibilityValue(nearby.refreshSpeedSetting.confirmedValue?.displayName ?? "")

                        if let message = nearby.refreshSpeedSetting.errorMessage {
                            Text(message)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            if nearby.refreshSpeedSetting.needsReadback {
                                Button("Check Again") { nearby.requestDiagnostics() }
                            }
                        }
                    }
                } header: {
                    Text("Display")
                } footer: {
                    if isPicPakMaintenance,
                       nearby.refreshSpeedSetting.confirmedValue != nil {
                        Text("Faster refresh may leave ghosting. Applies next refresh.")
                    }
                }
                if nearby.supportsScreenMode, let mode = nearby.screenMode {
                    Section {
                        Picker("Screen Mode", selection: Binding(
                            get: { nearby.screenMode ?? mode },
                            set: { nearby.setScreenMode($0) }
                        )) {
                            ForEach(BLEScreenMode.allCases, id: \.self) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .accessibilityIdentifier("nearby-screen-mode")
                        .accessibilityValue((nearby.screenMode ?? mode).title)
                        .disabled(nearby.isSavingScreenMode || nearby.screenModeNeedsReadback
                                  || nearby.refreshSpeedSetting.isSaving || nearby.refreshSpeedSetting.needsReadback
                                  || nearby.connectionState != .ready)
                        if nearby.isSavingScreenMode {
                            HStack { ProgressView(); Text("Saving screen mode…") }
                        } else if mode == .bluetooth, !nearby.photoAuthorized {
                            Button("Allow This Device") { nearby.setScreenMode(.bluetooth) }
                                .disabled(nearby.screenModeNeedsReadback || nearby.connectionState != .ready)
                        }
                        if let message = nearby.screenModeError {
                            Text(message).font(.footnote).foregroundStyle(.secondary)
                        }
                        if nearby.screenModeNeedsReadback {
                            Button("Check Again") { nearby.requestDiagnostics() }
                        }
                    } footer: {
                        Text(mode == .bluetooth
                             ? (isPicPakMaintenance
                                ? String(localized: "After leaving Maintenance, press PicPak's button once with this app open to send a photo. Automatic updates and Wi-Fi heartbeats are paused.")
                                : String(localized: "Leave Maintenance and wait for the display to restart. Then press its button with this app open to send a photo. Automatic updates and Wi-Fi heartbeats are paused."))
                             : String(localized: "Automatic updates use the saved Wi-Fi and server settings."))
                    }
                }
                if nearby.screenModeUnavailable {
                    Section {
                        Text("The display's screen mode settings could not be read. Restore Automatic to use its saved Wi-Fi and server settings.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Restore Automatic (Wi-Fi)") { nearby.setScreenMode(.wifi) }
                            .accessibilityIdentifier("nearby-restore-automatic")
                            .disabled(nearby.isSavingScreenMode || nearby.screenModeNeedsReadback
                                      || nearby.refreshSpeedSetting.isSaving || nearby.refreshSpeedSetting.needsReadback
                                      || nearby.connectionState != .ready)
                        if nearby.isSavingScreenMode { ProgressView("Saving screen mode…") }
                        if let message = nearby.screenModeError {
                            Text(message).font(.footnote).foregroundStyle(.secondary)
                        }
                        if nearby.screenModeNeedsReadback {
                            Button("Check Again") { nearby.requestDiagnostics() }
                        }
                    }
                }
                Section("Current Network") {
                    LabeledContent("Wi-Fi", value: diagnostics.ssid ?? "Not configured")
                    LabeledContent("IP Address", value: diagnostics.ipAddress ?? "—")
                    LabeledContent(
                        "Signal",
                        value: diagnostics.rssi == 0 ? "—" : "\(diagnostics.rssi) dBm"
                    )
                    if !diagnostics.isServerConfigured {
                        LabeledContent("Server", value: "Not configured")
                    }
                }
                if !diagnostics.logs.isEmpty {
                    Section {
                        DisclosureGroup(
                            "Recent Events",
                            isExpanded: $recentEventsExpanded
                        ) {
                            ForEach(
                                Array(diagnostics.logs.enumerated()),
                                id: \.offset
                            ) { _, log in
                                Text(log).font(.caption.monospaced())
                            }
                        }
                    }
                }
            } else {
                Section {
                    HStack { ProgressView(); Text("Reading diagnostics…") }
                    Button("Try Again") { nearby.requestDiagnostics() }
                }
            }

            if let name = currentCloudRegistration {
                Section("Tesserae Cloud") {
                    Label("Already registered in \(name)", systemImage: "checkmark.icloud")
                }
            } else if isPicPakMaintenance, let cloud = host.cloud,
                      let account = cloud.snapshot?.account, account.role == "owner",
                      host.savedConnections.contains(where: { $0.id == cloud.fence.connectionID }) {
                Section("Tesserae Cloud") {
                    if nearby.deviceInfo?.cloudPairingURL == cloud.client.issuer,
                       nearby.deviceInfo?.hardwareMAC != nil {
                        if nearby.screenMode == .bluetooth {
                            Text("Switch the display to Automatic before adding it to Cloud.")
                                .foregroundStyle(.secondary)
                        } else if account.auth.scopes.contains(CloudTokenResponse.devicePairingScope) {
                            Button("Add to \(account.tenant.name)", systemImage: "icloud.and.arrow.up") {
                                changingServer = true
                                serverTarget = .saved(cloud.fence.connectionID)
                                continueServerChange()
                            }
                            .disabled(nearby.connectionState != .ready || nearby.isSavingScreenMode)
                            .accessibilityIdentifier("nearby-add-to-cloud")
                        } else {
                            Text("Sign in to Cloud again from Choose Connection to allow display pairing.")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Use the display’s setup hotspot to pair with Cloud, or update the display firmware for Bluetooth pairing.")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Actions") {
                Button("Repair or Change Wi-Fi", systemImage: "wifi") {
                    changingServer = false
                    useDisplayWiFi = false
                    screen = .wifi
                    nearby.scanWiFi()
                }
                if !isPicPakMaintenance {
                    Button("Change Server", systemImage: "server.rack") { startServerChange() }
                    .accessibilityIdentifier("nearby-change-server")
                }
                Button("Restart Display", systemImage: "arrow.clockwise") {
                    nearby.reboot()
                }
            }
            .disabled(nearby.isSavingScreenMode || nearby.screenModeNeedsReadback || nearby.refreshSpeedSetting.isSaving || nearby.refreshSpeedSetting.needsReadback)

            Section("Reset") {
                Button(role: .destructive) {
                    clearWiFiConfirmationPresented = true
                } label: {
                    Label("Clear Wi-Fi Settings", systemImage: "wifi.slash")
                        .foregroundStyle(TesseraeTheme.danger)
                }
                .confirmationDialog(
                    "Clear this display's Wi-Fi settings?",
                    isPresented: $clearWiFiConfirmationPresented,
                    titleVisibility: .visible
                ) {
                    Button("Clear Wi-Fi Settings", role: .destructive) {
                        nearby.clearWiFi()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Forgets Wi-Fi and restarts. Tesserae server settings stay saved.")
                }

                Button(role: .destructive) {
                    factoryResetConfirmationPresented = true
                } label: {
                    Label("Factory Reset", systemImage: "trash")
                        .foregroundStyle(TesseraeTheme.danger)
                }
                .confirmationDialog(
                    "Factory reset this display?",
                    isPresented: $factoryResetConfirmationPresented,
                    titleVisibility: .visible
                ) {
                    Button("Factory Reset Display", role: .destructive) {
                        nearby.factoryReset()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Erases Wi-Fi, server, and display settings, then restarts as a new display.")
                }
            }
            .disabled(nearby.isSavingScreenMode || nearby.screenModeNeedsReadback || nearby.refreshSpeedSetting.isSaving || nearby.refreshSpeedSetting.needsReadback)

            if let status = nearby.statusMessage {
                Section { Text(status).foregroundStyle(.secondary) }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var completion: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 68))
                .foregroundStyle(TesseraeTheme.success)
            Text(cloudTarget != nil ? "Added to Tesserae Cloud"
                 : changingServer ? "Server Saved" : isPicPakMaintenance ? "Wi-Fi Saved" : "Display Connected")
                .font(.title2.bold())
            Text(cloudTarget != nil
                 ? "The display is restarting. You can find it in Displays."
                 : changingServer ? "The display is restarting to register with the new server."
                 : isPicPakMaintenance
                 ? "Wi-Fi settings are saved. The display is restarting."
                 : "Wi-Fi and Tesserae are connected. The display is restarting.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Done", systemImage: "checkmark") {
                nearby.dismissSuggestion(for: device)
                nearby.disconnect()
                dismiss()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderedProminent)
            .tint(TesseraeTheme.accentFill)
            .foregroundStyle(.white)
            .controlSize(.large)
        }
        .padding(28)
    }

    private var maintenanceAction: some View {
        VStack(spacing: 20) {
            Spacer()
            if nearby.connectionState == .restarting {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 68))
                    .foregroundStyle(TesseraeTheme.success)
            } else {
                ProgressView()
                    .controlSize(.large)
            }
            Text(nearby.connectionState == .restarting
                 ? "Command Received"
                 : "Updating Display")
                .font(.title2.bold())
            Text(nearby.statusMessage ?? "Sending command to the display…")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            if nearby.connectionState == .restarting {
                Spacer()
                Button("Done", systemImage: "checkmark") {
                    closeSheet()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderedProminent)
                .tint(TesseraeTheme.accentFill)
                .foregroundStyle(.white)
                .controlSize(.large)
            } else {
                Spacer()
            }
        }
        .padding(28)
    }

    private var navigationTitle: LocalizedStringKey {
        switch screen {
        case .introduction: "Nearby Display"
        case .authentication: "Verify Display"
        case .connecting: "Connecting"
        case .server: "Change Server"
        case .wifi: "Choose Wi-Fi"
        case .maintenance: "Maintenance"
        case .maintenanceAction: "Maintenance"
        case .complete: "Complete"
        }
    }

    private var showsToolbarCloseButton: Bool {
        screen != .maintenanceAction && screen != .complete
    }

    private var chosenSSID: String {
        customSSID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? selectedSSID
            : customSSID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var requiresWiFiPassword: Bool {
        guard !chosenSSID.isEmpty else { return false }
        guard customSSID.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty else { return true }
        return nearby.networks.first(where: { $0.ssid == selectedSSID })?
            .isSecure ?? true
    }

    private func submitConfiguration() {
        let info = nearby.deviceInfo
        let target = serverTarget
        let targetCloud = cloudTarget
        isSubmitting = true
        Task {
            do {
                if let targetCloud, let info {
                    let code = try await host.createCloudDevicePairing(for: targetCloud.id, info: info)
                    guard serverTarget == target,
                          nearby.applyCloudPairing(code: code, ssid: useDisplayWiFi ? nil : chosenSSID,
                                                   password: password, info: info) else {
                        throw NearbyDeviceSetupError.serverConnectionChanged
                    }
                    return
                }
                if targetCloud != nil { throw NearbyDeviceSetupError.serverConnectionChanged }

                let pairingCode: String
                let serverURL: URL?
                if changingServer && target == .manual {
                    guard let url = targetServerURL,
                          BLESetupConfiguration.isValidPairingCode(serverPairingCode) else {
                        throw NearbyDeviceSetupError.invalidServerConfiguration
                    }
                    serverURL = url
                    pairingCode = serverPairingCode
                } else if changingServer, case let .saved(id) = target {
                    guard let instance = selectedSavedConnection?.localInstance,
                          let url = targetServerURL else { throw NearbyDeviceSetupError.invalidServerConfiguration }
                    serverURL = url
                    pairingCode = try await host.createSavedFirmwareDevicePairing(for: id, instance: instance)
                } else if device.mode == .maintenance && !changingServer {
                    // A Wi-Fi-only repair preserves the exact saved server URL and token.
                    pairingCode = ""
                    serverURL = nil
                } else if model.supportsDeviceSetup {
                    guard let instance = model.activeInstance else {
                        throw NearbyDeviceSetupError.noServer
                    }
                    let pairing = try await model.createFirmwareDevicePairing()
                    guard model.activeStorageID == model.storageID(for: instance),
                          model.activeInstance?.baseURL == instance.baseURL else {
                        throw NearbyDeviceSetupError.serverConnectionChanged
                    }
                    pairingCode = pairing.code
                    guard let url = BLESetupConfiguration.serverURL(from: instance.baseURL.absoluteString) else {
                        throw NearbyDeviceSetupError.invalidServerConfiguration
                    }
                    serverURL = url
                } else {
                    throw NearbyDeviceSetupError.serverUpdateRequired
                }
                guard serverTarget == target, nearby.activeDevice?.id == device.id,
                      nearby.deviceInfo == info, nearby.connectionState == .ready else {
                    throw NearbyDeviceSetupError.serverConnectionChanged
                }
                nearby.applyConfiguration(ssid: chosenSSID, password: password,
                                          serverURL: serverURL, pairingCode: pairingCode)
            } catch {
                isSubmitting = false
                localError = error.localizedDescription
            }
        }
    }

    private func preferredDetent(for screen: Screen) -> PresentationDetent {
        if dynamicTypeSize.isAccessibilitySize { return .large }
        return switch screen {
        case .authentication:
            .height(480)
        case .server, .wifi, .maintenance:
            .large
        case .introduction, .connecting, .maintenanceAction, .complete:
            .height(360)
        }
    }

    private func closeSheet() {
        nearby.dismissSuggestion(for: device)
        nearby.disconnect()
        dismiss()
    }

    private func selectNetwork(_ ssid: String) {
        selectedSSID = ssid
        customSSID = ""
        loadSavedPassword(for: ssid)
    }

    private func loadSavedPassword(for ssid: String) {
        passwordLoad?.cancel()
        password = ""
        savePassword = false
        isLoadingPassword = true
        passwordLoad = Task {
            let saved = try? await setupNetworks.savedPassword(ssid: ssid)
            guard !Task.isCancelled else { return }
            password = saved ?? ""
            savePassword = saved != nil
            isLoadingPassword = false
        }
    }

    private func rememberConfiguredNetwork() {
        let configuredSSID = chosenSSID
        let configuredPassword = password
        let shouldSavePassword = savePassword && requiresWiFiPassword
        password = ""
        screen = .complete
        guard !useDisplayWiFi, !configuredSSID.isEmpty else { return }
        Task {
            do {
                try await setupNetworks.record(ssid: configuredSSID, password: configuredPassword,
                                               savePassword: shouldSavePassword)
            } catch { localError = error.localizedDescription }
        }
    }

    private func wifiSymbol(for rssi: Int) -> String {
        if rssi >= -55 { return "wifi" }
        if rssi >= -70 { return "wifi" }
        return "wifi.exclamationmark"
    }
}

struct TesseraeEInkDisplayArtwork: View {
    let isMaintenance: Bool

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.primary.opacity(0.78))
                    .shadow(color: .black.opacity(0.14), radius: 7, y: 4)
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color(red: 0.94, green: 0.93, blue: 0.88))
                    .padding(.horizontal, 6)
                    .padding(.top, 6)
                    .padding(.bottom, 14)
                VStack(spacing: 4) {
                    Image("TesseraeLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 34, height: 34)
                    Text("TESSERAE")
                        .font(.system(size: 6, weight: .bold, design: .rounded))
                        .tracking(1.1)
                        .foregroundStyle(.black.opacity(0.68))
                }
                .padding(.bottom, 22)
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle()
                            .fill(.white.opacity(0.72))
                            .frame(width: 3.5, height: 3.5)
                    }
                }
                .padding(.bottom, 5)
            }
            .frame(width: 72, height: 88)

            Image(systemName: isMaintenance ? "wrench.fill" : "sparkles")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(7)
                .background(Circle().fill(.tint))
                .overlay(Circle().stroke(.white.opacity(0.9), lineWidth: 2))
                .offset(x: 7, y: 5)
        }
        .frame(width: 94, height: 94)
        .accessibilityHidden(true)
    }
}

private let nearbyUtilityRowHeight: CGFloat = 44

struct NearbyDisplaysView: View {
    var fromOnboarding = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(NearbyDeviceManager.self) private var nearby
    @Environment(ConnectionHost.self) private var host
    @Environment(SetupNetworkStore.self) private var setupNetworks
    @Environment(TesseraeMessageCenter.self) private var messageCenter
    @State private var selectedDevice: NearbyTesseraeDevice?
    @State private var photoConfirmation: TesseraeMessage?
    @State private var networkError: String?

    var body: some View {
        VStack(spacing: 0) {
            if !fromOnboarding {
                TesseraeBrandMark(size: TesseraeBrandMark.compactSize)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Tesserae Companion")
                    .accessibilityAddTraits(.isImage)
                    .accessibilityIdentifier("nearby-brand")
                    .frame(maxWidth: .infinity)
                    .frame(height: TesseraeBrandMark.compactHeaderHeight)
            }

            GeometryReader { viewport in
                if #available(iOS 27, *) {
                    nearbyContent(height: viewport.size.height)
                        .swipeActionsContainer()
                } else {
                    nearbyContent(height: viewport.size.height)
                }
            }
        }
        .background {
            if !fromOnboarding {
                Color.clear.tesseraeScreenBackground(emphasizeGrid: true)
            }
        }
        .navigationTitle(fromOnboarding ? Text("Nearby Devices") : Text("Nearby Displays"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .navigationBar)
        .tesseraeMessageCenter()
        .onAppear { nearby.startScanning() }
        .task {
            do { try await setupNetworks.load(aliases: host.setupNetworkAliases) }
            catch { networkError = error.localizedDescription }
        }
        .alert("Unable to Update Known Networks", isPresented: Binding(
            get: { networkError != nil }, set: { if !$0 { networkError = nil } }
        )) {
            Button("OK", role: .cancel) { networkError = nil }
        } message: {
            Text(networkError ?? "")
        }
        .sheet(item: Binding(
            get: { selectedDevice },
            set: { newDevice in
                if newDevice == nil, let selectedDevice {
                    nearby.endSession(for: selectedDevice)
                }
                selectedDevice = newDevice
            }
        ), onDismiss: showPhotoConfirmation) { device in
            NearbyDeviceSheet(device: device) { photoConfirmation = $0 }
        }
    }

    private func nearbyContent(height: CGFloat) -> some View {
        let devices = nearby.nearbyDevices
        return ScrollView {
            NearbyContentLayout(viewportHeight: max(0, height - 8), isEmpty: devices.isEmpty) {
                if devices.isEmpty {
                    emptyState
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(devices) { device in
                            deviceRow(device)
                        }
                    }
                }
                utilityRows
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityIdentifier("nearby-displays-content")
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.title2.weight(.medium))
                .foregroundStyle(TesseraeTheme.accent)
                .accessibilityHidden(true)

            Text("No displays found")
                .font(.headline)
                .padding(.top, 4)

            Text("Keep the display close to your phone.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func deviceRow(_ device: NearbyTesseraeDevice) -> some View {
        Button {
            selectedDevice = device
        } label: {
            let presentation = nearby.hardwarePresentation(for: device)

            HStack(spacing: 13) {
                Image(
                    systemName: device.mode == .photo ? "photo" : device.mode == .setup
                        ? "display.badge.checkmark"
                        : "wrench.and.screwdriver"
                )
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(TesseraeTheme.accent)
                .frame(width: 44, height: 44)
                .background(
                    TesseraeTheme.accent.opacity(0.12),
                    in: RoundedRectangle(
                        cornerRadius: 12,
                        style: .continuous
                    )
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(device.name)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(hardwareSummary(presentation))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                        .fixedSize(horizontal: false, vertical: true)

                    Label(
                        device.mode == .photo ? "Ready to receive a photo" : device.mode == .setup
                            ? "Ready to set up"
                            : "Maintenance mode",
                        systemImage: device.mode == .photo ? "photo" : device.mode == .setup
                            ? "sparkles"
                            : "wrench.fill"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(TesseraeTheme.accent)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var utilityRows: some View {
        VStack(spacing: 0) {
            NearbyUtilityDisclosure(
                title: "Maintenance Mode", symbol: "info.circle", identifier: "nearby-maintenance-guide"
            ) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Hold Refresh for 3 s or PicPak for 10 s.")
                        .foregroundStyle(.secondary)
                    Text("Release before 20 s.")
                        .foregroundStyle(TesseraeTheme.warning)
                }
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2)
                .padding(.bottom, 8)
            }

            NearbyUtilityDisclosure(
                title: "Known Networks", symbol: "wifi", identifier: "nearby-known-networks"
            ) {
                if setupNetworks.networks.isEmpty {
                    Text("No known networks")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(setupNetworks.networks) { network in
                            knownNetworkRow(network)
                        }
                    }
                    .clipped()
                }
            }
        }
    }

    @ViewBuilder
    private func knownNetworkRow(_ network: SetupKnownNetwork) -> some View {
        let row = HStack {
            Text(network.ssid)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(minHeight: nearbyUtilityRowHeight)
        .contentShape(Rectangle())

        if #available(iOS 27, *) {
            row.swipeActions {
                forgetNetworkButton(network)
            }
        } else {
            row.contextMenu {
                forgetNetworkButton(network)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: Text("Forget")) { forgetNetwork(network) }
        }
    }

    private func forgetNetworkButton(_ network: SetupKnownNetwork) -> some View {
        Button("Forget", systemImage: "trash", role: .destructive) {
            forgetNetwork(network)
        }
        .accessibilityLabel("Forget")
    }

    private func forgetNetwork(_ network: SetupKnownNetwork) {
        Task {
            do { try await setupNetworks.remove(ssid: network.ssid) }
            catch { networkError = error.localizedDescription }
        }
    }

    private func showPhotoConfirmation() {
        guard let message = photoConfirmation else { return }
        photoConfirmation = nil
        messageCenter.post(message)
        AccessibilityNotification.Announcement(message.text).post()
    }

    private func hardwareSummary(_ presentation: DisplayHardwarePresentation) -> String {
        let components = [presentation.brand?.displayName, presentation.modelName]
            .compactMap { $0 }
        return components.isEmpty
            ? String(localized: "Tesserae Display")
            : components.joined(separator: " · ")
    }
}

private struct NearbyContentLayout: Layout {
    let viewportHeight: CGFloat
    let isEmpty: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let rowProposal = ProposedViewSize(width: width, height: nil)
        let devicesHeight = subviews[0].sizeThatFits(rowProposal).height
        let footerHeight = subviews[1].sizeThatFits(rowProposal).height
        let minimumHeight = devicesTop(for: devicesHeight) + devicesHeight + 24 + footerHeight
        return CGSize(width: width, height: max(viewportHeight, minimumHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rowProposal = ProposedViewSize(width: bounds.width, height: nil)
        let devicesHeight = subviews[0].sizeThatFits(rowProposal).height
        subviews[0].place(
            at: CGPoint(x: bounds.midX, y: bounds.minY + devicesTop(for: devicesHeight)),
            anchor: .top,
            proposal: rowProposal
        )
        subviews[1].place(at: CGPoint(x: bounds.midX, y: bounds.maxY), anchor: .bottom, proposal: rowProposal)
    }

    private func devicesTop(for devicesHeight: CGFloat) -> CGFloat {
        guard isEmpty else { return 12 }
        // Keep the empty state above the two collapsed rows even when their details open.
        return max(12, (viewportHeight - 2 * nearbyUtilityRowHeight - devicesHeight) / 2)
    }
}

private struct NearbyUtilityDisclosure<Content: View>: View {
    let title: LocalizedStringKey
    let symbol: String
    let identifier: String
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var isExpanded = false

    private var animation: Animation? { reduceMotion ? nil : .easeOut(duration: 0.18) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                isExpanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    Label {
                        Text(title)
                    } icon: {
                        Image(systemName: symbol)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .animation(animation) {
                            $0.rotationEffect(.degrees(isExpanded ? 0 : collapsedChevronAngle))
                        }
                        .accessibilityHidden(true)
                }
                .font(.subheadline)
                .frame(minHeight: nearbyUtilityRowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
            .accessibilityIdentifier(identifier)

            VStack(spacing: 0) {
                if isExpanded {
                    content().transition(.opacity)
                }
            }
            .animation(animation, value: isExpanded)
        }
    }

    private var collapsedChevronAngle: Double { layoutDirection == .rightToLeft ? 90 : -90 }
}
