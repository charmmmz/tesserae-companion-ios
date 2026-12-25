import SwiftUI
import TesseraeKit

extension BLESetupDeviceInfo {
    var supportsWiFiDisplaySettings: Bool {
        resolvedHardware == .seeedReTerminalE1003 || resolvedHardware == .seeedSticky
    }

    // A recent downgrade can be newer evidence than the server's last heartbeat.
    var predatesNativeScreen: Bool {
        guard resolvedHardware == .seeedReTerminalE1003 else { return false }
        let components = firmware.drop(while: { $0 == "v" }).split(separator: ".")
        guard components.count >= 2, let major = Int(components[0]), let minor = Int(components[1]) else {
            return false
        }
        return (major, minor) < (1, 69)
    }
}

enum MaintenanceDisplayMode {
    case unmatched
    case legacy(URL)
    case connected(DeviceDisplayMode, canWrite: Bool)

    static func matches(_ info: BLESetupDeviceInfo, id: String, displays: [DisplaySummary]) -> Bool {
        guard !id.isEmpty, id != ".", id != "..", !id.contains("/"), info.supportsWiFiDisplaySettings,
              let match = displays.first(where: { $0.id == id }) else { return false }
        return BLESetupHardware.resolve(code: info.hardware, model: match.kind) == info.resolvedHardware
    }
}

struct MaintenanceDisplayModeSection: View {
    @Environment(AppModel.self) private var model
    @Environment(NearbyDeviceManager.self) private var nearby
    let info: BLESetupDeviceInfo
    let session: CompanionConnectionSession?
    @Binding var isSaving: Bool

    @State private var status: MaintenanceDisplayMode?
    @State private var error: LocalizedStringKey?
    @State private var refresh = 0

    var body: some View {
        TesseraeSettingsSection {
            if session == nil {
                Text("Connect to this display’s self-hosted server to choose its Wi-Fi content.")
            } else if let status {
                switch status {
                case .unmatched:
                    Text("No unique match for this display on the connected server.")
                    retry
                case .legacy(let url):
                    Link("Manage Native Screen in Browser", destination: url)
                    Text("This server requires an administrator sign-in in the browser. Update the server to switch here.")
                        .font(.footnote).foregroundStyle(.secondary)
                case .connected(let setting, let canWrite):
                    controls(setting, canWrite: canWrite)
                }
            } else if let error {
                Text(error)
                retry
            } else {
                ProgressView("Checking display mode…")
            }
        } header: {
            Text("Wi-Fi Content")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if info.predatesNativeScreen {
                    Text("Native Screen requires E1003 firmware 1.69.0 or later.")
                }
                if session != nil, let instance = model.activeInstance {
                    Text("Server: \(instance.name)")
                    Text("Changes take effect when the display next checks in over Wi-Fi.")
                }
            }
        }
        .task(id: refresh) {
            if status == nil, error == nil { await load() }
        }
    }

    private var retry: some View {
        Button("Check Again") {
            status = nil
            error = nil
            refresh += 1
        }
    }

    @ViewBuilder
    private func controls(_ setting: DeviceDisplayMode, canWrite: Bool) -> some View {
        let canEnable = setting.canEnableNative && !info.predatesNativeScreen
        Picker("Display Mode", selection: Binding(
            get: { setting.mode },
            set: { selection in
                guard !isSaving, canWrite, selection != setting.mode,
                      selection == .frames || canEnable else { return }
                isSaving = true
                Task {
                    defer { isSaving = false }
                    await load(change: (setting.deviceID, selection))
                }
            }
        )) {
            Text("Photo Frame").tag(DeviceDisplayMode.Mode.frames)
            Text("Native Screen").tag(DeviceDisplayMode.Mode.native).disabled(!canEnable)
        }
        .accessibilityIdentifier("nearby-display-mode")
        .accessibilityValue(setting.mode == .frames ? Text("Photo Frame") : Text("Native Screen"))
        .disabled(!canWrite || isSaving || (setting.mode == .frames && !canEnable)
                  || nearby.isSavingScreenMode || nearby.screenModeNeedsReadback
                  || nearby.connectionState != .ready)
        if isSaving {
            ProgressView("Saving display mode…")
        }
        if let name = setting.panelName {
            LabeledContent("Saved Panel", value: name)
                .accessibilityIdentifier("nearby-native-panel")
                .accessibilityValue(name)
        }
        if !canWrite {
            Text("Allow device setup in the server’s Companion settings to change modes.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        if !setting.canEnableNative && !info.predatesNativeScreen {
            Text(unavailableMessage(setting.unavailableReason))
                .font(.footnote).foregroundStyle(.secondary)
        }
        if !canWrite || (!setting.canEnableNative && !info.predatesNativeScreen) {
            retry.disabled(isSaving)
        }
    }

    private func unavailableMessage(_ reason: String?) -> LocalizedStringKey {
        switch reason {
        case "no_panel": "Set up a Native Screen panel on the server first."
        case "unsupported_firmware": "This firmware does not support Native Screen."
        case "firmware_unknown": "Wait for the display to report its firmware over Wi-Fi."
        case "feature_disabled": "Native Screen is disabled on this server."
        default: "Native Screen is unavailable for this display."
        }
    }

    private func load(change: (id: String, mode: DeviceDisplayMode.Mode)? = nil) async {
        guard let session, nearby.deviceInfo == info, nearby.connectionState == .ready else { return }
        if change == nil {
            error = nil
            status = nil
        }
        do {
            let result = try await model.maintenanceDisplayMode(for: info, session: session, change: change)
            guard nearby.deviceInfo == info else { return }
            status = result
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, model.connectionSession == session, nearby.deviceInfo == info else { return }
            status = nil
            switch error {
            case TesseraeClientError.forbidden:
                self.error = "This pairing does not have permission. Check access on the server."
            case TesseraeClientError.unauthorized, TesseraeClientError.missingCredential:
                self.error = "Pair with the server again to manage display settings."
            default:
                self.error = change == nil
                    ? "Couldn’t read the display mode. Check the server connection."
                    : "The change wasn’t confirmed. Check the display mode before trying again."
            }
        }
    }
}
