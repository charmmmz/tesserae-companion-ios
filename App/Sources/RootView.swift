import SwiftUI
import TesseraeKit

private struct RootConnectionContext: Hashable {
    let revision: UUID
    let instanceID: String?
}

private struct BluetoothAssociationContext: Hashable {
    let connection: RootConnectionContext
    let displays: [DisplaySummary]
    let macs: [String]
    let isActive: Bool
}

private struct CloudBluetoothAssociationContext: Hashable {
    let presentation: CloudPresentationContext
    let fetchedAt: Date
    let displayIDs: Set<String>
    let macs: [String]
}

private struct BluetoothModeSyncContext: Hashable {
    let connection: RootConnectionContext
    let reports: [BluetoothModeReport]
    let enabled: Bool
}

// Key the entrance to the workspace so the previous account disappears immediately.
private struct WorkspaceEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .opacity(appeared || reduceMotion ? 1 : 0)
            .tesseraeScreenBackground()
            .onAppear {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { appeared = true }
            }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(ConnectionHost.self) private var connectionHost
    @Environment(RemindersBridgeModel.self) private var remindersBridgeModel
    @Environment(HealthBridgeModel.self) private var healthBridgeModel
    @Environment(GalleryUploadCoordinator.self) private var galleryUploads
    @Environment(TesseraeMessageCenter.self) private var messageCenter
    @Environment(NearbyDeviceManager.self) private var nearbyDevices
    @Environment(\.scenePhase) private var scenePhase
    @State private var serversPresented = false
    @State private var nearbyPresented = false
    @State private var presentation = CompanionPresentation()

    private var connectionContext: RootConnectionContext {
        RootConnectionContext(revision: model.connectionRevision, instanceID: model.activeStorageID)
    }

    private var bluetoothAssociationContext: BluetoothAssociationContext {
        BluetoothAssociationContext(
            connection: connectionContext,
            displays: model.displays,
            macs: nearbyDevices.displayRecords.knownHardwareMACs,
            isActive: scenePhase == .active && connectionHost.cloud == nil
        )
    }

    private var cloudBluetoothAssociationContext: CloudBluetoothAssociationContext? {
        guard scenePhase == .active, !connectionHost.isSwitching, !connectionHost.isSigningIn,
              let cloud = connectionHost.cloud, !cloud.needsSignIn, !cloud.isRestricted,
              let presentation = connectionHost.cloudPresentationContext, let fetchedAt = cloud.fetchedAt,
              cloud.snapshot?.account.auth.scopes.contains("app:read") == true else { return nil }
        return CloudBluetoothAssociationContext(presentation: presentation, fetchedAt: fetchedAt,
            displayIDs: Set(cloud.devices.map(\.id)), macs: nearbyDevices.displayRecords.knownHardwareMACs)
    }

    private var bluetoothModeSyncContext: BluetoothModeSyncContext {
        BluetoothModeSyncContext(connection: connectionContext,
            reports: nearbyDevices.displayRecords.pendingModeReports(
                displayIDs: model.displays.map(\.id), serverID: model.activeStorageID,
                includeStatus: model.capabilities?.features.contains("device_status_observations") == true),
            enabled: scenePhase == .active && model.connectionMode == .live
                && model.capabilities?.features.contains("device_mode_observations") == true)
    }

    var body: some View {
        Group {
            if let cloud = connectionHost.cloud {
                CloudRootView(model: cloud)
                    .modifier(WorkspaceEntrance())
                    .id(cloud.fence)
                    .transition(.identity)
            } else if (connectionHost.isRestoring || model.isRestoringConnection) && model.activeInstance == nil {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Restoring Tesserae connection…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    connectionActions
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .tesseraeScreenBackground()
                .tesseraeMessageCenter()
            } else if model.activeInstance == nil {
                OnboardingView()
            } else {
                VStack(spacing: 0) {
                    if model.connectionHealth == .restoring || model.connectionHealth == .offline {
                        connectionRecovery
                    }
                    MainTabView()
                        .modifier(WorkspaceEntrance())
                        .id(model.connectionRevision)
                        .transition(.identity)
                }
            }
        }
        .fullScreenCover(isPresented: presentation.isPresented(.settings)) {
            SettingsView()
                .modifier(BluetoothPhotoPresentation())
        }
        .onChange(of: model.activeStorageID, initial: true) { _, id in
            if let instance = model.activeInstance, let legacy = model.legacyBinding(for: instance), let id {
                nearbyDevices.displayRecords.migrateServer(from: legacy, to: id)
            }
            nearbyDevices.displayRecords.activeServerID = id
            rememberServerDisplays()
        }
        .onChange(of: model.displays) { rememberServerDisplays() }
        .onChange(of: model.displayPreviews) { rememberServerDisplays() }
        .onChange(of: nearbyDevices.screenMode) { _, mode in
            guard mode == .wifi else { return }
            Task { await model.refreshDisplays(showErrors: false) }
        }
        .sheet(isPresented: $serversPresented) {
            OnboardingView(isChoosingServer: true)
                .modifier(BluetoothPhotoPresentation())
        }
        .sheet(isPresented: $nearbyPresented) {
            NavigationStack {
                NearbyDisplaysView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done", systemImage: "checkmark") { nearbyPresented = false }
                                .labelStyle(.iconOnly)
                                .accessibilityIdentifier("nearby-displays-done")
                        }
                    }
            }
            .modifier(BluetoothPhotoPresentation())
        }
        .task {
            await connectionHost.restore()
            model.openWebIfRequested()
            synchronizeConnectionMessage()
        }
        .task(id: bluetoothAssociationContext) {
            let context = bluetoothAssociationContext
            guard context.isActive, !context.macs.isEmpty,
                  let serverID = context.connection.instanceID else { return }
            var retrySeconds = 30
            while !Task.isCancelled {
                let matches = await model.resolveBluetoothDisplayAssociations(macs: context.macs)
                guard !Task.isCancelled, context == bluetoothAssociationContext else { return }
                if let matches {
                    rememberServerDisplays()
                    nearbyDevices.displayRecords.observeMACMatches(matches, serverID: serverID)
                    return
                }
                do { try await Task.sleep(for: .seconds(retrySeconds)) }
                catch { return }
                retrySeconds = min(retrySeconds * 2, 300)
            }
        }
        .task(id: cloudBluetoothAssociationContext) {
            await associateCloudBluetoothDisplays()
        }
        .task(id: bluetoothModeSyncContext) {
            let context = bluetoothModeSyncContext
            guard context.enabled, !context.reports.isEmpty else { return }
            var retrySeconds = 30
            while !Task.isCancelled {
                await model.synchronizeBluetoothModes(context.reports, store: nearbyDevices.displayRecords)
                guard !Task.isCancelled, context == bluetoothModeSyncContext else { return }
                do { try await Task.sleep(for: .seconds(retrySeconds)) }
                catch { return }
                retrySeconds = min(retrySeconds * 2, 300)
            }
        }
        .task(id: connectionContext) {
            await remindersBridgeModel.load(using: model)
            guard !Task.isCancelled else { return }
            remindersBridgeModel.startChangeMonitoring(
                using: model,
                applicationIsActive: scenePhase == .active
            )
            await healthBridgeModel.load(using: model)
            guard !Task.isCancelled else { return }
            if scenePhase == .active {
                await healthBridgeModel.foregroundCatchUp(using: model)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            nearbyDevices.updateApplicationActivity(newPhase == .active)
            presentation.sendSubmission.updateApplicationActivity(newPhase == .active)
            remindersBridgeModel.updateApplicationActivity(
                newPhase == .active,
                using: model
            )
            if newPhase == .active {
                model.openWebIfRequested()
                Task {
                    await model.synchronizeSharedActivity()
                    await healthBridgeModel.foregroundCatchUp(using: model)
                }
            }
        }
        .onAppear {
            nearbyDevices.updateApplicationActivity(scenePhase == .active)
        }
        .sheet(item: Binding(
            get: { presentation.isSendComposerPresented || presentation.sendSubmission.isSubmitting
                || presentation.sendSubmission.editingBluetoothPhoto != nil
                ? nil : nearbyDevices.suggestedDevice },
            set: { newDevice in
                if newDevice == nil, let suggestedDevice = nearbyDevices.suggestedDevice {
                    if !presentation.sendSubmission.ownsBluetoothSession(nearbyDevices) {
                        nearbyDevices.endSession(for: suggestedDevice)
                    }
                } else {
                    nearbyDevices.suggestedDevice = newDevice
                }
            }
        )) { device in
            NearbyDeviceSheet(device: device)
        }
        .modifier(BluetoothPhotoPresentation(
            isActive: presentation.sheet == nil && !nearbyPresented && !serversPresented,
            hasTabSendButton: connectionHost.cloud != nil || model.activeInstance != nil
        ))
        .environment(presentation)
        .onChange(of: connectionContext) { previous, _ in
            presentation.sheet = nil
            presentation.isSendComposerPresented = false
            presentation.sendSubmission.activityRequest = nil
            guard previous.instanceID != nil else { return }
            if !presentation.sendSubmission.isSendingBluetooth { messageCenter.dismiss(id: "send.submission") }
            galleryUploads.cancelAndClear()
            messageCenter.dismiss(id: "gallery.uploads")
        }
        .onChange(of: connectionHost.cloudContextRevision) { _, _ in
            presentation.sheet = nil
            presentation.isSendComposerPresented = false
        }
        .onChange(of: connectionMessageRevision) { _, _ in
            synchronizeConnectionMessage()
        }
        .onChange(of: connectionHost.loginError) { _, error in
            guard let error, model.activeInstance != nil || connectionHost.cloud != nil else {
                messageCenter.dismiss(id: "cloud.authorization")
                return
            }
            messageCenter.post(TesseraeMessage(id: "cloud.authorization", text: error, kind: .error,
                lifetime: .persistent, priority: .high, systemImage: "person.crop.circle.badge.exclamationmark",
                accessibilityIdentifier: "cloud-authorization-message",
                action: TesseraeMessageAction(title: String(localized: "Choose Connection")) { serversPresented = true }))
        }
        .onChange(of: connectionHost.unconfirmedSignOutID) { _, id in
            guard id != nil else { return }
            let explanation = String(localized: "Signed out on this device. The server couldn’t confirm sign-out.")
            messageCenter.post(TesseraeMessage(
                id: "connection.sign-out",
                text: String(localized: "Server sign-out unconfirmed"),
                kind: .warning,
                lifetime: .automatic(seconds: 6),
                survivesPresentationChange: true,
                accessibilityText: explanation
            ))
            AccessibilityNotification.Announcement(explanation).post()
        }
        .alert(
            "Something Went Wrong",
            isPresented: Binding(
                get: { model.lastError != nil && !presentation.isSendComposerPresented
                    && !presentation.sendSubmission.isSubmitting },
                set: { isPresented in
                    if !isPresented && !presentation.isSendComposerPresented
                        && !presentation.sendSubmission.isSubmitting {
                        model.lastError = nil
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) {
                model.lastError = nil
            }
        } message: {
            Text(model.lastError ?? "")
        }
    }

    private func rememberServerDisplays() {
        nearbyDevices.displayRecords.observeServer(displays: model.displays, previews: model.displayPreviews,
                                                   serverID: model.activeStorageID)
    }

    private func associateCloudBluetoothDisplays() async {
        guard let context = cloudBluetoothAssociationContext, let cloud = connectionHost.cloud else { return }
        let store = nearbyDevices.displayRecords
        let macs = context.displayIDs.isEmpty ? [] : context.macs
        do {
            let matches = try await BluetoothDisplayStore.resolveMACMatches(macs) { mac in
                guard context == cloudBluetoothAssociationContext else { throw CancellationError() }
                return try await cloud.client.lookupDisplay(mac: mac)
            }
            guard context == cloudBluetoothAssociationContext else { return }
            store.observeMACMatches(matches, serverID: context.presentation.fence.connectionID.rawValue,
                                    currentDisplayIDs: context.displayIDs, queriedMACs: Set(macs))
        } catch {
            // Keep confirmed associations until a later refresh can verify a new result.
        }
    }

    private var connectionMessageRevision: String {
        let health: String = switch model.connectionHealth {
        case .idle: "idle"
        case .restoring: "restoring"
        case .connected: "connected"
        case .offline: "offline"
        case .requiresPairing: "requires-pairing"
        }
        return [model.connectionNotice ?? "", health, model.activeStorageID ?? ""]
            .joined(separator: "|")
    }

    private func synchronizeConnectionMessage() {
        if model.activeInstance != nil,
            model.connectionHealth == .offline || model.connectionHealth == .restoring {
            messageCenter.dismiss(id: "connection.status")
            return
        }
        guard let notice = model.connectionNotice else {
            messageCenter.dismiss(id: "connection.status")
            return
        }

        let retryAction: TesseraeMessageAction? = if model.activeInstance != nil {
            TesseraeMessageAction(title: String(localized: "Retry")) {
                Task { await model.refresh() }
            }
        } else {
            nil
        }

        messageCenter.post(
            TesseraeMessage(
                id: "connection.status",
                text: connectionMessageText,
                kind: model.connectionHealth == .requiresPairing
                    ? .warning
                    : .error,
                lifetime: .persistent,
                priority: .high,
                systemImage: model.connectionHealth == .requiresPairing
                    ? "key.slash"
                    : "wifi.exclamationmark",
                accessibilityIdentifier: "connection-message-capsule",
                accessibilityText: notice,
                action: retryAction
            )
        )
    }

    private var connectionRecovery: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if model.connectionHealth == .restoring {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "wifi.exclamationmark")
                }
                Text(model.connectionHealth == .restoring
                     ? "Reconnecting…" : "Server unavailable")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                if model.connectionHealth == .offline {
                    Button("Retry") { Task { await model.refresh(showErrors: false) } }
                        .disabled(model.isRefreshing)
                }
            }
            connectionActions
        }
        .font(.subheadline)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.regularMaterial)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("connection-recovery")
    }

    private var connectionActions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) { connectionButtons }
            VStack(alignment: .leading, spacing: 12) { connectionButtons }
        }
    }

    @ViewBuilder
    private var connectionButtons: some View {
        Button("Other Servers", systemImage: "server.rack") { serversPresented = true }
            .accessibilityIdentifier("choose-server")
        Button("Bluetooth Maintenance", systemImage: "dot.radiowaves.left.and.right") { nearbyPresented = true }
            .accessibilityIdentifier("offline-nearby-devices")
    }

    private var connectionMessageText: String {
        switch model.connectionHealth {
        case .requiresPairing:
            String(localized: "Pair again to reconnect")
        case .offline:
            String(localized: "Unable to connect to Tesserae")
        case .connected:
            String(localized: "Couldn’t update Tesserae data")
        case .restoring:
            String(localized: "Restoring connection…")
        case .idle:
            String(localized: "Connection unavailable")
        }
    }
}
