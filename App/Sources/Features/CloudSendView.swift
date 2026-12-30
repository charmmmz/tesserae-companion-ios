import SwiftUI
import TesseraeKit

struct CloudPendingReview: Identifiable {
    let input: CloudPendingInput
    let data: Data
    let read: CloudEntryReadContext
    var id: UUID { input.id }
}

struct CloudPhotoSendDraft {
    let media: PreparedUploadImage
    let selectedIDs: Set<String>
    let fit: ImageFitMode
    let framings: [PanelAspectRatio: ImageFraming]
    let decision: UUID
}

struct CloudSendSheet: View {
    enum Mode {
        case compose(onSend: (CloudPhotoSendDraft) -> Void)
        case review(CloudPendingReview, onAccepted: (UUID) -> Void)
    }

    let model: CloudBrowseModel
    let context: CloudPresentationContext
    let mode: Mode
    @Environment(ConnectionHost.self) private var host
    @Environment(\.dismiss) private var dismiss
    @Environment(CompanionPresentation.self) private var presentation
    @Environment(TesseraeMessageCenter.self) private var messageCenter
    @Environment(NearbyDeviceManager.self) private var nearby
    @Environment(\.scenePhase) private var scenePhase
    @State private var bluetooth: BluetoothShareSession?
    @State private var bluetoothTargetID: String?
    @State private var hapticEvent = TesseraeHapticEvent()
    @State private var media = MediaFrameSession()
    @State private var previewImage: UIImage?
    @State private var framing = PhotoFramingSession()
    @State private var selection: MediaPickerSelection?
    @State private var pickerPresented = false
    @State private var livePhotosOnly = false
    @State private var appliedMediaSourceID: UUID?
    @State private var selectedIDs: Set<String> = []
    @State private var didLoadPreferences = false
    @State private var previewID: String?
    @State private var canvasHeight: CGFloat = 276
    @State private var fit: ImageFitMode = .fill
    @State private var decision = UUID()
    @State private var isPreparing = false
    @State private var isLoadingMedia = false
    @State private var savedDisplayWarning: String?
    @State private var error: String?
    @State private var recoveryOutcome: CloudEntryCompletion?
    @State private var recoveryExpired = false
    @State private var recoverySubmissionTask: Task<Void, Never>?
    private var recovery: CloudPendingReview? {
        if case .review(let review, _) = mode { return review }
        return nil
    }
    private var reviewHasExpired: Bool { recoveryExpired || recovery.map { $0.input.expiresAt <= Date() } == true }
    private var unavailableIDs: [String] { selectedIDs.subtracting(devices.map(\.id)).sorted() }

    private var devices: [CloudDevice] {
        (recovery?.read.devices ?? model.sortedDisplays).filter { $0.panel.compositionGeometry != nil }
    }
    private var targets: [ShareDisplayTarget] {
        ShareDisplayTarget.cloudCatalog(displays: devices, connectionID: context.fence.connectionID,
            records: recovery == nil ? nearby.displayRecords : nil, nearby: bluetooth?.devices ?? [])
            .filter { recovery != nil || $0.isBluetooth || model.canSendPhotos }
    }

    private var bluetoothTarget: ShareDisplayTarget? {
        guard let bluetoothTargetID else { return nil }
        return targets.first { $0.id == bluetoothTargetID && $0.isBluetooth }
    }

    private var cloudSelection: CloudShareSelection {
        CloudShareSelection(devices: devices, preferredIDs: [], targets: targets)
    }

    private var destinationReady: Bool {
        if bluetoothTargetID != nil {
            guard let bluetooth, let target = bluetoothTarget, let device = target.nearby else { return false }
            return selectedIDs.isEmpty && bluetooth.selectedDevice?.id == device.id && bluetooth.canSend
        }
        return !model.isServerOffline && cloudSelection.canSend(selectedIDs)
    }

    private var selected: [CloudDevice] { devices.filter { selectedIDs.contains($0.id) } }
    private var preview: CloudDevice? {
        guard bluetoothTargetID == nil, recovery != nil || model.canSendPhotos else { return nil }
        return selected.first { $0.id == previewID } ?? selected.first ?? devices.first
    }
    private var previewPanel: PanelProfile? {
        if let target = bluetoothTarget { return bluetooth?.panel(for: target) ?? target.panel }
        return preview?.panel.displayProfile
    }
    private var aspect: PanelAspectRatio? {
        if bluetoothTargetID != nil { return previewPanel.map(PanelAspectRatio.init(panel:)) }
        return preview?.panel.compositionGeometry.map { .init(width: $0.width, height: $0.height) }
    }
    private var image: UIImage? { media.scrubbingPreview ?? previewImage }
    private var framingBinding: Binding<ImageFraming>? {
        guard fit == .fill, media.output != nil, image != nil, let aspect else { return nil }
        return Binding(get: { framing.framing(for: aspect) }, set: { framing.setFraming($0, for: aspect) })
    }
    private var automaticContext: PhotoFramingSession.AutomaticContext {
        .init(imageID: framing.imageID, instanceID: context.fence.connectionID.rawValue,
            aspect: aspect, targetIDs: bluetoothTargetID.map { [$0] } ?? selectedIDs, maximumZoom: 4,
            isReady: fit == .fill && media.output != nil && !media.isBusy && !isPreparing && destinationReady)
    }
    private var canSubmit: Bool {
        media.output != nil && !media.isBusy && !media.isScrubbing && !isLoadingMedia && !isPreparing
            && !reviewHasExpired && !presentation.sendSubmission.isSubmitting && destinationReady
    }

    var body: some View {
        composer
            .tesseraeHapticFeedback(trigger: hapticEvent)
            .task {
                guard recovery == nil else { return }
                if bluetooth == nil {
                    bluetooth = BluetoothShareSession(nearby: NearbyDeviceManager(
                        displayRecords: nearby.displayRecords, photoSharingOnly: true))
                }
                bluetooth?.start()
                reconcileTargets()
            }
            .onChange(of: targets) { _, _ in reconcileTargets() }
            .onChange(of: scenePhase) { _, phase in
                if !presentation.sendSubmission.ownsBluetoothSession(bluetooth?.nearby) {
                    bluetooth?.nearby.updateApplicationActivity(phase == .active)
                }
            }
            .onDisappear {
                if !pickerPresented && !presentation.sendSubmission.ownsBluetoothSession(bluetooth?.nearby) {
                    bluetooth?.stop()
                }
            }
    }

    private var composer: some View {
        let enabled = canSubmit
        return SendComposerPanel(title: String(localized: recovery == nil ? "Send" : "Review Photo"),
            isSubmitting: isPreparing, close: { dismiss() }) {
            if reviewHasExpired {
                ContentUnavailableView("Item Expired", systemImage: "clock.badge.exclamationmark",
                    description: Text("This unsent photo is no longer available."))
            } else {
                AdaptiveComposerLayout {
                    VStack(alignment: .leading, spacing: TesseraeComposerLayout.contentCardSpacing) {
                        TesseraeComposerPreviewHeader(titleAccessibilityIdentifier: "send-preview-title",
                            changePhotoAccessibilityIdentifier: "send-change-photo", isLoading: isLoadingMedia,
                            onChoosePhoto: media.output != nil ? { livePhotosOnly = false; pickerPresented = true } : nil)
                        TesseraeComposerMediaPreview(session: media, canvasHeight: canvasHeight, isSending: isPreparing,
                            onChooseLivePhoto: { livePhotosOnly = true; pickerPresented = true }) {
                            canvas
                        } targets: { previewPicker }
                        if isPreparing { ProgressView("Preparing Send…").accessibilityIdentifier("cloud-send-preparing") }
                        if let error = error ?? bluetooth?.failure {
                            Text(error).foregroundStyle(TesseraeTheme.danger).accessibilityIdentifier("cloud-send-error")
                        }
                    }
                    .tesseraeCard()
                } controls: {
                    SendDisplayTargetsCard(serverOffline: model.isServerOffline) {
                        if let savedDisplayWarning {
                            Text(savedDisplayWarning)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("cloud-send-saved-displays-unavailable")
                        }
                        if !targets.isEmpty || !unavailableIDs.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(targets) { target in
                                    targetRow(target)
                                }
                                ForEach(unavailableIDs, id: \.self) { id in
                                    Button { selectedIDs.remove(id) } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            TesseraeDisplaySelectionRow(name: recovery?.read.devices.first { $0.id == id }?.name ?? id,
                                                resolution: "", isSelected: true, transport: nil, isAvailable: false)
                                            Text(recovery?.read.devices.contains { $0.id == id } == true
                                                ? "This display's panel configuration is not supported. Deselect it to continue."
                                                : "This display is no longer available. Deselect it to continue.")
                                                .font(.footnote).foregroundStyle(.secondary)
                                        }
                                    }
                                    .buttonStyle(.plain).accessibilityIdentifier("cloud-review-unavailable-\(id)")
                                }
                            }
                        }
                        if targets.isEmpty && !model.isServerOffline {
                            SendNoDisplays(refresh: recovery == nil ? { Task { await model.refresh() } } : nil)
                        }
                        if !model.isServerOffline && bluetoothTargetID == nil && (recovery != nil || model.canSendPhotos) {
                            Text("A generated frame appears on each display's next wake. Its dashboard binding stays unchanged.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(isPreparing)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { canvasHeight = composerCanvasHeight(in: $0) }
                .tesseraeScreenBackground()
                .toolbar {
                    TesseraeToolbarActions(identifier: "send-toolbar-actions") {
                        Button("Send to Displays", systemImage: "paperplane.fill") { send() }
                            .disabled(!enabled)
                            .accessibilityIdentifier("send-submit")
                    }
                }
            }
        }
        .mediaLibraryPicker(isPresented: $pickerPresented, selection: $selection, livePhotosOnly: livePhotosOnly)
        .task(id: selection?.id) { await loadSelection() }
        .task {
            if let recovery { await loadRecovery(recovery) }
            else { await loadPreferences() }
        }
        .sheet(isPresented: Binding(get: { recoveryOutcome != nil }, set: { if !$0 { recoveryOutcome = nil } })) {
            if let outcome = recoveryOutcome {
                NavigationStack {
                    CloudEntryOutcomeView(completion: outcome)
                        .toolbar { ToolbarItem(placement: .confirmationAction) {
                            Button("Done", systemImage: "checkmark") { recoveryOutcome = nil }
                                .labelStyle(.iconOnly)
                        } }
                }
            }
        }
        .onDisappear {
            if recovery != nil { recoverySubmissionTask?.cancel() }
            media.cancelWork(); framing.discardAnalysis()
        }
        .task(id: recovery?.input.expiresAt) {
            guard let deadline = recovery?.input.expiresAt else { return }
            do { if deadline > Date() { try await Task.sleep(for: .seconds(deadline.timeIntervalSinceNow)) } }
            catch { return }
            recoveryExpired = true; recoverySubmissionTask?.cancel()
            previewImage = nil; recoveryOutcome = nil; media.clear(); framing.discardAnalysis()
        }
        .onChange(of: media.outputRevision) { _, _ in
            guard !reviewHasExpired else { previewImage = nil; return }
            previewImage = media.output.flatMap { UIImage(data: $0.data) }
            if appliedMediaSourceID != media.source?.id { framing.replaceImage(); appliedMediaSourceID = media.source?.id }
            else { framing.discardAnalysis() }
            decision = UUID()
        }
        .onChange(of: selectedIDs) { _, _ in decision = UUID(); savePreferences() }
        .onChange(of: fit) { _, _ in decision = UUID(); savePreferences() }
        .onChange(of: framing.framings) { _, _ in decision = UUID() }
        .onChange(of: automaticContext, initial: true) { _, value in framing.updateAutomaticContext(value, data: media.output?.data) }
    }

    @ViewBuilder private var canvas: some View {
        if let panel = previewPanel {
            TesseraePanelImagePreview(image: image, panel: panel, contentInset: preview?.panel.underscan ?? 0,
                fit: fit, maximumCanvasHeight: canvasHeight - 14, emptyTitle: String(localized: "Choose a photo or video"),
                accessibilityIdentifier: "send-panel-preview", imageAccessibilityIdentifier: "selected-image-preview",
                framing: framingBinding, fitSelection: $fit, availableFitModes: [.fill, .fit],
                maximumFramingZoom: 4, onCanvasTap: media.output == nil ? { livePhotosOnly = false; pickerPresented = true } : nil,
                prioritizesFramingGesture: true, framingEditingEnabled: !isPreparing && !media.isBusy,
                onAutoFrame: fit == .fill && media.output != nil ? { autoFrame() } : nil,
                isAutoFraming: framing.isAnalyzing, autoFramingFeedback: framing.feedback,
                onFramingInteraction: { if let aspect { framing.userDidInteract(with: aspect) } })
        } else if bluetoothTargetID != nil && bluetooth?.failure == nil {
            ProgressView("Connecting").frame(maxWidth: .infinity, minHeight: 120)
        } else {
            ContentUnavailableView("No display selected", systemImage: "display")
        }
    }
    private var previewPicker: some View {
        let targets = selected.map { SendPreviewTarget(id: $0.id, name: $0.name, panel: $0.panel.displayProfile) }
        let hasDestination = bluetoothTargetID != nil || !selected.isEmpty
        let summary = hasDestination ? previewSummary : String(localized: "None selected")
        return SendPreviewTargetPicker(targets: targets, selectedID: preview?.id, summary: summary,
            hasDestination: hasDestination) { previewID = $0 }
    }

    private var previewSummary: String {
        let name = bluetoothTarget?.name ?? preview?.name ?? String(localized: "Preview Display")
        guard let panel = previewPanel else { return name }
        return "\(name) · \(panel.width) × \(panel.height) · \(PanelAspectRatio(panel: panel).displayName)"
    }

    private func loadPreferences() async {
        guard !didLoadPreferences else { return }
        guard model.canSendPhotos else { didLoadPreferences = true; return }
        do {
            let preferences = try await host.cloudSendPreferences(context: context)
            guard !Task.isCancelled else { return }
            // Reordering the list must not silently change the default recipient.
            let selection = CloudShareSelection(devices: model.devices, preferredIDs: preferences?.deviceIDs ?? [],
                                                targets: targets)
            if !model.isServerOffline {
                selectedIDs = selection.initialIDs
                savedDisplayWarning = selection.selectionWarning
            }
            if let savedFit = preferences?.imageFitMode, [.fit, .fill].contains(savedFit) { fit = savedFit }
            previewID = selected.first?.id
        } catch {
            guard !Task.isCancelled else { return }
            savedDisplayWarning = String(localized: "Could not load your saved displays. Choose a display to send to.")
        }
        didLoadPreferences = true
    }
    private func loadRecovery(_ review: CloudPendingReview) async {
        guard !didLoadPreferences, !reviewHasExpired else { return }
        isLoadingMedia = true
        defer { isLoadingMedia = false }
        do {
            let bytes = review.data
            let image = try await Task.detached {
                try UploadImagePreparer.prepare(data: bytes, fallbackContentType: "image/jpeg", maximumPixelSize: 8192)
            }.value
            try Task.checkCancellation()
            guard host.cloudPresentationContext == context, !reviewHasExpired else { return }
            media.adopt(MediaFrameSource(kind: .photo, primaryImage: image, maximumPixelSize: 8192,
                loadMovie: { throw MediaFrameError.unavailable }))
            previewImage = UIImage(data: image.data)
            appliedMediaSourceID = media.source?.id
            framing.replaceImage()
            for (aspect, value) in review.input.recipe?.framings ?? [:] { framing.setFraming(value, for: aspect) }
            fit = review.input.recipe?.fit ?? .fill
            selectedIDs = Set(review.input.targets.deviceIDs)
            previewID = devices.first { selectedIDs.contains($0.id) }?.id
            didLoadPreferences = true
        } catch { self.error = error.localizedDescription }
    }
    private func savePreferences() {
        guard didLoadPreferences, recovery == nil, bluetoothTargetID == nil, !model.isServerOffline,
              savedDisplayWarning == nil, cloudSelection.canSend(selectedIDs) else { return }
        let selected = selectedIDs, fit = fit
        Task { try? await host.saveCloudSendPreferences(targetIDs: selected, fit: fit, context: context) }
    }
    private func autoFrame() {
        guard let aspect, let data = media.output?.data else { return }
        framing.request(data: data, aspect: aspect, maximumZoom: 4)
    }
    private func loadSelection() async {
        guard let selection else { return }
        let selectionID = selection.id
        isLoadingMedia = true
        defer { if self.selection?.id == selectionID { isLoadingMedia = false } }
        do {
            let source = try await selection.load(maximumPixelSize: 8192)
            try Task.checkCancellation()
            guard self.selection?.id == selectionID, !reviewHasExpired else { return }
            media.adopt(source); error = nil
        } catch is CancellationError { }
        catch { if self.selection?.id == selectionID { self.error = error.localizedDescription } }
    }
    private func canSelect(_ target: ShareDisplayTarget) -> Bool {
        target.canSelectForSend(serverOffline: model.isServerOffline,
            bluetoothAvailable: bluetooth?.nearby.bluetoothUnavailableMessage == nil)
    }

    private func targetRow(_ target: ShareDisplayTarget) -> some View {
        let panel = bluetooth?.panel(for: target) ?? target.panel
        let available = canSelect(target)
        return Button {
            select(target)
        } label: {
            TesseraeDisplaySelectionRow(name: target.name,
                resolution: panel.map { "\($0.width)×\($0.height)" } ?? "—",
                isSelected: target.isBluetooth ? bluetoothTargetID == target.id : selectedIDs.contains(target.resourceID),
                transport: target.isBluetooth ? String(localized: "Bluetooth") : nil, isAvailable: available)
        }
        .buttonStyle(.plain)
        .disabled(!didLoadPreferences || !available)
        .accessibilityIdentifier("send-display-\(target.resourceID)")
    }

    private func select(_ target: ShareDisplayTarget) {
        guard !isPreparing, didLoadPreferences, canSelect(target) else { return }
        hapticEvent.trigger(.selection)
        error = nil
        savedDisplayWarning = nil
        if target.isBluetooth {
            guard recovery == nil, let bluetooth, let device = target.nearby else { return }
            selectedIDs.removeAll()
            if bluetoothTargetID == target.id && bluetooth.failure == nil {
                bluetoothTargetID = nil
                bluetooth.changeDisplay()
            } else {
                bluetoothTargetID = target.id
                bluetooth.select(device)
            }
        } else {
            if bluetoothTargetID != nil { bluetooth?.changeDisplay() }
            bluetoothTargetID = nil
            if !selectedIDs.insert(target.resourceID).inserted { selectedIDs.remove(target.resourceID) }
            else { previewID = target.resourceID }
        }
    }

    private func reconcileTargets() {
        guard recovery == nil, !presentation.sendSubmission.isSubmitting else { return }
        selectedIDs.subtract(targets.filter(\.isBluetooth).compactMap(\.cloudDeviceID))
        for device in bluetooth?.devices ?? [] { nearby.dismissSuggestion(for: device) }
        if bluetoothTargetID != nil, let id = bluetooth?.selectedDevice?.id {
            bluetoothTargetID = targets.first { $0.nearby?.id == id }?.id
        }
    }

    private func send() {
        guard canSubmit, host.cloudPresentationContext == context, let still = media.output else { return }
        if bluetoothTargetID != nil {
            guard recovery == nil, let bluetooth, let target = bluetoothTarget,
                  let device = bluetooth.selectedDevice, let deviceID = bluetooth.nearby.deviceInfo?.id,
                  let panel = bluetooth.connectedPanel, let image = UIImage(data: still.data) else { return }
            let photo = BluetoothPhotoDraft(device: device, deviceID: deviceID, name: target.name, panel: panel,
                image: image, data: still.data, fit: fit, framing: framing.framing(for: PanelAspectRatio(panel: panel)))
            guard presentation.sendSubmission.startBluetooth(nearby: bluetooth.nearby, photo: photo,
                messageCenter: messageCenter) else { return }
            framing.freeze()
            nearby.dismissSuggestion(for: device)
            dismiss()
            return
        }
        let draft = CloudPhotoSendDraft(media: still, selectedIDs: selectedIDs, fit: fit,
                                      framings: framing.framings, decision: decision)
        switch mode {
        case .compose(let onSend):
            onSend(draft)
        case .review(let recovery, let onAccepted):
            sendRecovery(draft, recovery: recovery, onAccepted: onAccepted)
        }
    }

    private func sendRecovery(_ draft: CloudPhotoSendDraft, recovery: CloudPendingReview,
                              onAccepted: @escaping (UUID) -> Void) {
        framing.freeze(); isPreparing = true; error = nil
        recoverySubmissionTask = Task {
            defer { isPreparing = false }
            do {
                let result = try await host.replaceCloudPending(recovery, media: draft.media, selectedIDs: draft.selectedIDs,
                    fit: draft.fit, framings: draft.framings, decision: draft.decision, context: context)
                host.withCurrentCloudPresentation(context) {
                    if case .finished(let batch) = result { onAccepted(batch.id) }
                    else if !reviewHasExpired { recoveryOutcome = result }
                }
            } catch {
                guard !reviewHasExpired else { return }
                self.error = error.localizedDescription
                framing.resumeEditing()
            }
        }
    }
}
