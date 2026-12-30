import PhotosUI
import SwiftUI
import TesseraeKit
import UIKit
import UniformTypeIdentifiers

struct SendImageDraft: Identifiable {
    let id = UUID()
    let image: PreparedUploadImage
    let framing: PhotoFramingSession
}

extension AppModel {
    var imagePreparationMaxEdge: Int {
        let displayMaxEdge = displays
            .map { max($0.panel.width, $0.panel.height) }
            .max() ?? 2_048
        return min(
            displayMaxEdge,
            capabilities?.limits.imageMaxEdge ?? displayMaxEdge
        )
    }
}

extension TesseraeMessage {
    static func sending(id: String, targets: [String], identifier: String) -> Self {
        let text: String
        if targets.count == 1, let name = targets.first {
            text = String(localized: "Sending to \(name)")
        } else if targets.count > 1 {
            text = String(localized: "Sending to \(targets.count) displays")
        } else {
            text = String(localized: "Sending…")
        }
        return Self(id: id, text: text, kind: .progress(fraction: nil), lifetime: .persistent,
                    survivesPresentationChange: true, usesSendButton: true, accessibilityIdentifier: identifier)
    }
}

@MainActor @Observable
final class SendSubmissionSession {
    struct ActivityRequest: Identifiable {
        let id = UUID()
        let jobID: String?
    }
    var activityRequest: ActivityRequest?

    private(set) var isSubmitting = false
    private var task: Task<Void, Never>?
    private var bluetoothManager: NearbyDeviceManager?
    var isSendingBluetooth: Bool { bluetoothManager != nil }
    var editingBluetoothPhoto: BluetoothPhotoDraft?

    // The presentation owns this session; closing the composer does not cancel
    // its foreground send or release an active Bluetooth connection.
    @discardableResult
    func start(
        messageCenter: TesseraeMessageCenter,
        confirmation: String,
        operation: @escaping @MainActor () async -> String?
    ) -> Task<Void, Never>? {
        submit(messageCenter: messageCenter) {
            if let failure = await operation() { return .retry(failure) }
            return .ready(confirmation)
        }
    }

    @discardableResult
    func submit(
        messageCenter: TesseraeMessageCenter,
        targets: [String] = [],
        isCurrent: @escaping @MainActor () -> Bool = { true },
        operation: @escaping @MainActor () async -> SendOutcome
    ) -> Task<Void, Never>? {
        guard !isSubmitting, isCurrent() else { return nil }
        isSubmitting = true
        messageCenter.post(.sending(id: "send.submission", targets: targets, identifier: "send-progress-button"))
        let task = Task { @MainActor [self, messageCenter] in
            let outcome = await operation()
            self.isSubmitting = false
            self.task = nil
            guard isCurrent() else {
                messageCenter.dismiss(id: "send.submission")
                return
            }
            switch outcome {
            case .cancelled:
                messageCenter.dismiss(id: "send.submission")
            case let .review(text, jobID):
                messageCenter.post(TesseraeMessage(
                    id: "send.submission", text: text, kind: .warning, lifetime: .persistent,
                    survivesPresentationChange: true, usesSendButton: true, accessibilityIdentifier: "send-review-capsule",
                    action: TesseraeMessageAction(title: String(localized: "View")) {
                        [weak self, weak messageCenter] in
                        guard isCurrent() else { return }
                        self?.activityRequest = ActivityRequest(jobID: jobID)
                        messageCenter?.dismiss(id: "send.submission")
                    }
                ))
            case .rejected(let text):
                messageCenter.post(TesseraeMessage(
                    id: "send.submission", text: text, kind: .error, lifetime: .automatic(seconds: 8),
                    survivesPresentationChange: true, usesSendButton: true,
                    accessibilityIdentifier: "send-error-capsule", haptic: .error
                ))
            case .retry(let failure):
                messageCenter.post(TesseraeMessage(
                    id: "send.submission", text: failure,
                    kind: .error, lifetime: .persistent,
                    survivesPresentationChange: true, usesSendButton: true,
                    accessibilityIdentifier: "send-error-capsule", haptic: .error,
                    action: TesseraeMessageAction(title: String(localized: "Retry"), allowsDismissal: true) {
                        [weak self, weak messageCenter] in
                        guard let self, let messageCenter else { return }
                        self.submit(messageCenter: messageCenter, targets: targets, isCurrent: isCurrent, operation: operation)
                    }
                ))
            case .ready(let confirmation):
                messageCenter.post(TesseraeMessage(
                    id: "send.submission", text: confirmation,
                    kind: .success, lifetime: .automatic(seconds: 3),
                    survivesPresentationChange: true, usesSendButton: true,
                    accessibilityIdentifier: "send-success-banner", haptic: .success
                ))
            }
        }
        self.task = task
        return task
    }

    // In-app Send and Nearby hand off the already authenticated connection.
    // The app-wide Nearby manager must keep scanning when the transfer finishes.
    func startBluetooth(
        nearby: NearbyDeviceManager, photo: BluetoothPhotoDraft, messageCenter: TesseraeMessageCenter
    ) -> Bool {
        guard !isSubmitting, nearby.connectionState == .ready, nearby.photoState == .idle,
              let info = nearby.deviceInfo, info.id == photo.deviceID,
              nearby.activeDevice?.suggestionSessionKey == photo.device.suggestionSessionKey else { return false }

        bluetoothManager = nearby
        isSubmitting = true
        nearby.dismissSuggestion(for: photo.device)
        messageCenter.post(BluetoothPhotoProgress.preparing(chroma: nearby.usesChroma16).message(for: photo.name))
        task = Task { @MainActor [self, messageCenter] in
            defer {
                if nearby.photoSharingOnly { nearby.updateApplicationActivity(false) }
                if nearby.deviceInfo == info { nearby.endSession(for: photo.device) }
                bluetoothManager = nil
                isSubmitting = false
                task = nil
            }

            do {
                guard nearby.deviceInfo == info else { throw BLESetupProtocolError.unexpectedDevice }
                try await nearby.sendPhoto(image: photo.image, fit: photo.fit, framing: photo.framing, to: photo.device)
                var lastProgress: BluetoothPhotoProgress?
                while nearby.deviceInfo == info, nearby.connectionState == .ready, nearby.photoState == .sending {
                    let progress = BluetoothPhotoProgress(acknowledged: nearby.photoProgress)
                    if progress != lastProgress {
                        messageCenter.post(progress.message(for: photo.name))
                        lastProgress = progress
                    }
                    try await Task.sleep(for: .milliseconds(100))
                }
                guard nearby.deviceInfo == info, nearby.photoState == .received else {
                    throw BLESetupProtocolError.unexpectedDevice
                }

                let receipt = String(localized: "\(photo.name) received the photo")
                let warning = nearby.displayRecords.storageError
                let text = warning.map { "\(receipt)\n\($0)" } ?? receipt
                messageCenter.post(TesseraeMessage(
                    id: "send.submission", text: text, kind: warning == nil ? .success : .warning,
                    lifetime: .automatic(seconds: warning == nil ? 3 : 8), survivesPresentationChange: true,
                    usesSendButton: true, priority: .high,
                    accessibilityIdentifier: nearby.photoSharingOnly ? "send-success-banner" : "ble-photo-sent",
                    haptic: .success
                ))
                AccessibilityNotification.Announcement(text).post()
            } catch is CancellationError {
                messageCenter.dismiss(id: "send.submission")
            } catch {
                var failed = photo
                if nearby.deviceInfo != info || nearby.photoProgress >= 1 {
                    failed.failure = String(localized: "The send could not be confirmed. Check the display before sending again.")
                } else if case let .failed(reason) = nearby.connectionState {
                    failed.failure = reason
                } else {
                    failed.failure = error.localizedDescription
                }
                let summary = nearby.photoProgress >= 1
                    ? String(localized: "Receipt not confirmed") : String(localized: "Bluetooth send failed")
                messageCenter.post(TesseraeMessage(
                    id: "send.submission", text: summary, kind: .error, lifetime: .persistent,
                    survivesPresentationChange: true, usesSendButton: true, priority: .high,
                    accessibilityIdentifier: "send-error-capsule", accessibilityText: failed.failure, haptic: .error,
                    action: TesseraeMessageAction(title: String(localized: "Edit Photo")) {
                        [weak self, weak messageCenter, failed] in
                        guard let self, !self.isSubmitting else { return }
                        self.editingBluetoothPhoto = failed
                        messageCenter?.dismiss(id: "send.submission")
                    }
                ))
            }
        }
        return true
    }

    func updateApplicationActivity(_ isActive: Bool) {
        if bluetoothManager?.photoSharingOnly == true {
            bluetoothManager?.updateApplicationActivity(isActive)
        }
    }

    func ownsBluetoothSession(_ manager: NearbyDeviceManager?) -> Bool {
        bluetoothManager != nil && bluetoothManager === manager
    }
}

extension BluetoothPhotoProgress {
    init(acknowledged fraction: Double) {
        self = fraction >= 1 ? .waitingForReceipt : .sending(percent: Int(fraction * 100))
    }

    func message(for name: String) -> TesseraeMessage {
        let text: String
        var accessibilityText: String?
        switch self {
        case let .preparing(chroma):
            text = chroma ? String(localized: "Preparing Chroma 16…") : String(localized: "Preparing photo…")
        case let .sending(percent):
            text = String(localized: "Sending to \(name)")
            accessibilityText = "\(text), \(percent)%"
        case .waitingForReceipt:
            text = String(localized: "Waiting for \(name) to confirm…")
        }
        return TesseraeMessage(
            id: "send.submission", text: text, kind: .photoTransfer(self), lifetime: .persistent,
            survivesPresentationChange: true, priority: .high,
            accessibilityIdentifier: "send-progress-button",
            accessibilityText: accessibilityText
        )
    }
}

struct SendView: View {
    @Environment(AppModel.self) private var model
    @Environment(TesseraeMessageCenter.self) private var messageCenter
    @Environment(NearbyDeviceManager.self) private var nearbyDevices
    @Environment(\.scenePhase) private var scenePhase
    @State private var bluetoothSession: BluetoothShareSession?
    @State private var bluetoothTargetID: String?
    @Environment(\.dismiss) private var dismiss
    @State private var previewHeight: CGFloat = 276
    @State private var source: SendSource = .photo
    @State private var pickerItem: MediaPickerSelection?
    @State private var loadedPickerItem: MediaPickerSelection?
    @State private var mediaFrames = MediaFrameSession()
    @State private var appliedMediaSourceID: UUID?
    @State private var appliedMediaRevision: UUID?
    @State private var isPhotoPickerPresented = false
    @State private var imageData: Data?
    @State private var previewImage: UIImage?
    @State private var imageContentType = "image/jpeg"
    @State private var linkText = ""
    @State private var linkKind: LinkPushKind = .webpage
    @State private var fitMode: ImageFitMode = .fill
    @State private var framingSession: PhotoFramingSession
    @State private var imageLoadRevision = UUID()
    @State private var isPreparingImage = false
    private let submission: SendSubmissionSession
    @State private var selectedDeviceIDs: Set<String> = []
    @State private var previewDeviceID: String?
    @State private var didLoadSendPreferences = false
    @State private var hapticEvent = TesseraeHapticEvent()
    @FocusState private var linkFieldIsFocused: Bool
    private let prioritizesFramingGesture: Bool

    init(
        initialImage: SendImageDraft? = nil,
        prioritizesFramingGesture: Bool = false,
        submission: SendSubmissionSession = SendSubmissionSession()
    ) {
        self.submission = submission
        self.prioritizesFramingGesture = prioritizesFramingGesture
        _framingSession = State(initialValue: initialImage?.framing ?? PhotoFramingSession())
        if let initialImage {
            _imageData = State(initialValue: initialImage.image.data)
            _imageContentType = State(initialValue: initialImage.image.contentType)
            _previewImage = State(initialValue: UIImage(data: initialImage.image.data))
        }
    }

    private var composerPage: some View {
        // Read readiness in this view's observation scope, before the layout's
        // deferred builders capture it. BLE authentication can finish on its own.
        let destinationReady = destinationIsReady
        let canSubmit = sourceIsReady && destinationReady && !isSending && !submission.isSubmitting
        return AdaptiveComposerLayout {
            Group {
                if supportsLinks { sourceCard }
                if source == .photo { imagePickerCard } else { linkCard }
            }
            .disabled(submission.isSubmitting)
        } controls: {
            Group {
                targetCard
            }
            .disabled(submission.isSubmitting)
        }
        .toolbar {
            TesseraeToolbarActions(identifier: "send-toolbar-actions") {
                submitButton(isEnabled: canSubmit)
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            previewHeight = composerCanvasHeight(in: size)
        }
        .interactiveDismissDisabled(submission.isSubmitting)
        .task(id: sendPreferenceContextID) {
            await loadSendPreferences()
        }
        .task(id: supportedLinkKindsID) {
            normalizeLinkSelection()
        }
        .onChange(of: sendPreferenceSelection) { _, selection in
            guard didLoadSendPreferences, bluetoothTargetID == nil, !model.isServerOffline else { return }
            Task {
                await model.saveSendPreferences(
                    deviceIDs: selection.deviceIDs,
                    fit: selection.fit
                )
            }
        }
        .task(id: pickerItem) {
            if let pickerItem, pickerItem != loadedPickerItem { await load(pickerItem) }
        }
        .onChange(of: mediaFrames.outputRevision) { _, _ in applyMediaFrame() }
        .onDisappear { mediaFrames.cancelWork() }
        .onAppear { mediaFrames.loadTimeline() }
        #if DEBUG
        .task {
            if let value = ProcessInfo.processInfo.environment["TESSERAE_UI_TEST_MEDIA"] {
                do {
                    let source = try await MediaFrameFixtures.source(kind: value == "live" ? .livePhoto : .video)
                    try Task.checkCancellation()
                    mediaFrames.adopt(source)
                    applyMediaFrame()
                } catch { if !Task.isCancelled { model.lastError = error.localizedDescription } }
            }
        }
        #endif
        .onChange(of: automaticFramingContext, initial: true) { _, context in
            framingSession.updateAutomaticContext(context, data: imageData)
        }
        .onChange(of: model.activeStorageID) { framingSession.discardAnalysis() }
        .mediaLibraryPicker(
            isPresented: $isPhotoPickerPresented,
            selection: $pickerItem
        )
        .tesseraeScreenBackground()
        .tesseraeHapticFeedback(trigger: hapticEvent)
    }

    var body: some View {
        composerPage
            .task { startBluetoothDiscovery() }
            .onDisappear {
                if !submission.ownsBluetoothSession(bluetoothSession?.nearby) { bluetoothSession?.stop() }
            }
            .onChange(of: scenePhase) { _, phase in
                if !submission.ownsBluetoothSession(bluetoothSession?.nearby) {
                    bluetoothSession?.nearby.updateApplicationActivity(phase == .active)
                }
            }
            .onChange(of: sendTargets) { _, _ in reconcileBluetoothSelection() }
            .onChange(of: bluetoothSession?.failure) { _, failure in
                guard let failure, !submission.isSubmitting, !framingSession.isFrozen else { return }
                model.lastError = failure
            }
            .onChange(of: source) { _, source in
                if source != .photo, bluetoothTargetID != nil {
                    bluetoothSession?.changeDisplay()
                    bluetoothTargetID = nil
                }
            }
    }

    private var sendTargets: [ShareDisplayTarget] {
        ShareDisplayTarget.catalog(displays: model.sortedDisplays, serverID: model.activeStorageID,
            records: nearbyDevices.displayRecords, nearby: bluetoothSession?.devices ?? [])
    }

    private var bluetoothTarget: ShareDisplayTarget? { sendTargets.first { $0.id == bluetoothTargetID } }
    private var hasSelectedDestination: Bool { bluetoothTargetID != nil || !selectedDeviceIDs.isEmpty }
    private var destinationIsReady: Bool {
        if bluetoothTargetID != nil {
            return bluetoothTarget?.isAvailable == true && bluetoothSession?.canSend == true
        }
        return !model.isServerOffline && !selectedDeviceIDs.isEmpty
            && selectedDeviceIDs.isSubset(of: Set(sendTargets.filter { !$0.isBluetooth }.map(\.id)))
    }

    private func canSelect(_ target: ShareDisplayTarget) -> Bool {
        target.canSelectForSend(serverOffline: model.isServerOffline,
            bluetoothAvailable: source == .photo && bluetoothSession?.nearby.bluetoothUnavailableMessage == nil)
    }

    private func startBluetoothDiscovery() {
        guard bluetoothSession == nil else { return }
        let nearby = NearbyDeviceManager(displayRecords: nearbyDevices.displayRecords, photoSharingOnly: true)
#if DEBUG
        if ProcessInfo.processInfo.environment["TESSERAE_UI_TEST_SEND_BLUETOOTH"] == "1",
           let device = nearby.nearbyDevices.first, let serverID = model.activeStorageID {
            let records = nearbyDevices.displayRecords
            records.activeServerID = serverID
            records.observe(deviceID: "picpak-f85b1ba1b2c3", name: "Kitchen", mode: .bluetooth,
                batteryMillivolts: nil, peripheralID: device.id)
            records.link("picpak-f85b1ba1b2c3", to: "picpak-kitchen", serverID: serverID)
        }
#endif
        let session = BluetoothShareSession(nearby: nearby)
        bluetoothSession = session
        session.start()
        reconcileBluetoothSelection()
    }

    private func select(_ target: ShareDisplayTarget) {
        guard canSelect(target), !submission.isSubmitting else { return }
        model.lastError = nil
        if target.isBluetooth {
            selectedDeviceIDs = []
            if bluetoothTargetID == target.id, bluetoothSession?.failure == nil {
                bluetoothTargetID = nil
                bluetoothSession?.changeDisplay()
            } else if let device = target.nearby {
                bluetoothTargetID = target.id
                bluetoothSession?.select(device)
            }
        } else {
            if bluetoothTargetID != nil { bluetoothSession?.changeDisplay() }
            bluetoothTargetID = nil
            if selectedDeviceIDs.contains(target.id) { selectedDeviceIDs.remove(target.id) }
            else { selectedDeviceIDs.insert(target.id); previewDeviceID = target.id }
        }
        if !availableFitModes.contains(fitMode) {
            fitMode = availableFitModes.contains(.fill) ? .fill : availableFitModes.first ?? .fill
        }
    }

    private func reconcileBluetoothSelection() {
        selectedDeviceIDs.subtract(sendTargets.filter(\.isBluetooth).map(\.id))
        for device in bluetoothSession?.devices ?? [] { nearbyDevices.dismissSuggestion(for: device) }
        if let session = bluetoothSession, bluetoothTargetID != nil, bluetoothTarget == nil,
           let id = session.selectedDevice?.id,
           let resolved = sendTargets.first(where: { $0.nearby?.id == id }) {
            bluetoothTargetID = resolved.id
        }
    }

    private func sendBluetooth() {
        guard sourceIsReady, destinationIsReady, let session = bluetoothSession,
              let device = session.selectedDevice, let id = session.nearby.deviceInfo?.id,
              let target = bluetoothTarget, let image = previewImage, let panel = previewPanel else { return }
        let photo = BluetoothPhotoDraft(
            device: device, deviceID: id, name: target.name, panel: panel,
            image: image, data: imageData, fit: fitMode,
            framing: framingSession.framing(for: PanelAspectRatio(panel: panel))
        )
        guard submission.startBluetooth(nearby: session.nearby, photo: photo, messageCenter: messageCenter) else { return }
        framingSession.freeze()
        nearbyDevices.dismissSuggestion(for: device)
        dismiss()
    }

    private func submitButton(isEnabled: Bool) -> some View {
        Button {
            guard !submission.isSubmitting, sourceIsReady, destinationIsReady, !isSending else { return }
            if bluetoothTargetID != nil {
                sendBluetooth()
                return
            }
            framingSession.freeze()
            let submittedSource = source
            let submittedData = imageData
            let submittedFit = fitMode
            let submittedContentType = imageContentType
            let targetGroups = outgoingImageTargetGroups
            let submittedURL = linkURL
            let submittedLinkKind = linkKind
            let submittedIDs = Array(selectedDeviceIDs)
            let submittedConnection = model.connectionSession
            submission.submit(messageCenter: messageCenter, targets: selectedDisplays.map(\.name), isCurrent: { [model] in
                submittedConnection != nil && model.connectionSession == submittedConnection
            }) { [model] in
                let outcome: SendOutcome
                switch submittedSource {
                case .photo:
                    guard let submittedData else { return .cancelled }
                    // A confirmed failure can be retried as a fresh operation. Reusing
                    // a terminal job's key would only replay the same failed result.
                    let keys = Dictionary(uniqueKeysWithValues: targetGroups.map { ($0.id, UUID().uuidString) })
                    outcome = await model.sendImage(
                        data: submittedData, fit: submittedFit, targetGroups: targetGroups,
                        idempotencyKeys: keys, contentType: submittedContentType
                    )
                case .link:
                    guard let submittedURL else { return .cancelled }
                    outcome = await model.sendLink(
                        url: submittedURL, kind: submittedLinkKind, fit: submittedFit, deviceIDs: submittedIDs
                    )
                }
                guard model.connectionSession == submittedConnection else { return .cancelled }
                model.lastError = nil
                return outcome
            }
            linkFieldIsFocused = false
            dismiss()
        } label: {
            TesseraeSendActionLabel(
                title: "Send to Displays",
                isSending: submission.isSubmitting
            )
        }
        .disabled(!isEnabled)
        .accessibilityIdentifier("send-submit")
    }

    private var sourceCard: some View {
        VStack(
            alignment: .leading,
            spacing: TesseraeComposerLayout.controlCardSpacing
        ) {
            Text("Source")
                .font(.headline)
            Picker("Source", selection: $source) {
                Label("Photo", systemImage: "photo")
                    .tag(SendSource.photo)
                Label("Link", systemImage: "link")
                    .tag(SendSource.link)
            }
            .tesseraeAdaptivePickerStyle()
            .accessibilityIdentifier("send-source-picker")
        }
        .tesseraeCard()
    }

    private var linkCard: some View {
        VStack(
            alignment: .leading,
            spacing: TesseraeComposerLayout.contentCardSpacing
        ) {
            Text("Link")
                .font(.headline)

            TextField("https://example.com", text: $linkText)
                .focused($linkFieldIsFocused)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .submitLabel(.done)
                .onSubmit { linkFieldIsFocused = false }
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("send-link-url")

            if supportedLinkKinds.count > 1 {
                Picker("Link Action", selection: $linkKind) {
                    ForEach(supportedLinkKinds, id: \.self) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .tesseraeAdaptivePickerStyle()
                .accessibilityIdentifier("send-link-action-picker")
            } else if let onlyKind = supportedLinkKinds.first {
                Label(onlyKind.displayName, systemImage: onlyKind.systemImage)
                    .font(.subheadline.weight(.semibold))
            }

            Text(linkKind.helpText)
                .font(.footnote)
                .foregroundStyle(.secondary)

            Text(
                "Tesserae fetches the public link without Safari cookies. Private and local addresses are blocked."
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            if !linkText.isEmpty, linkURL == nil {
                Label(
                    "Enter a valid public HTTP or HTTPS URL.",
                    systemImage: "exclamationmark.triangle"
                )
                .font(.footnote)
                .foregroundStyle(TesseraeTheme.danger)
            }
        }
        .tesseraeCard()
    }

    private var imagePickerCard: some View {
        VStack(
            alignment: .leading,
            spacing: TesseraeComposerLayout.contentCardSpacing
        ) {
            previewHeader

            simulatedPanel

            if model.connectionMode == .demo {
                Button("Use Sample") {
                    mediaFrames.clear()
                    appliedMediaSourceID = nil
                    imageLoadRevision = UUID()
                    isPreparingImage = false
                    let renderer = UIGraphicsImageRenderer(
                        size: CGSize(width: 800, height: 600)
                    )
                    let sample = renderer.image { context in
                        // Demo artwork is fixed paper/ink, independent of the
                        // interface appearance, just like a real photo.
                        UIColor(red: 255 / 255, green: 253 / 255, blue: 248 / 255, alpha: 1)
                            .setFill()
                        context.fill(
                            CGRect(x: 0, y: 0, width: 800, height: 600)
                        )
                        UIImage(named: "TesseraeLogo")?.draw(
                            in: CGRect(x: 240, y: 140, width: 320, height: 320)
                        )
                    }
                    imageData = sample.jpegData(compressionQuality: 0.9)
                    previewImage = sample
                    imageContentType = "image/jpeg"
                    resetImageFramingState()
                }
                .buttonStyle(.bordered)
            }
        }
        .tesseraeCard()
    }

    private var previewHeader: some View {
        TesseraeComposerPreviewHeader(
            titleAccessibilityIdentifier: "send-preview-title",
            changePhotoAccessibilityIdentifier: "send-change-photo",
            isLoading: isPreparingImage,
            onChoosePhoto: imageData != nil ? { isPhotoPickerPresented = true } : nil
        )
    }

    private var simulatedPanel: some View {
        TesseraeComposerMediaPreview(
            session: mediaFrames,
            canvasHeight: previewHeight,
            isSending: submission.isSubmitting || isPreparingImage
        ) {
            if let panel = previewPanel {
                TesseraePanelImagePreview(
                    image: mediaFrames.scrubbingPreview ?? previewImage,
                    panel: panel,
                    fit: fitMode,
                    maximumCanvasHeight: max(1, previewHeight - 2 * TesseraePanelImagePreview.canvasPadding),
                    emptyTitle: imageSelectionLabel,
                    accessibilityIdentifier: "send-panel-preview",
                    imageAccessibilityIdentifier: "selected-image-preview",
                    framing: previewImageFramingBinding,
                    fitSelection: $fitMode,
                    availableFitModes: availableFitModes,
                    maximumFramingZoom: maximumFramingZoom,
                    onCanvasTap: choosePhotoFromPreview,
                    prioritizesFramingGesture: prioritizesFramingGesture,
                    framingEditingEnabled: !framingSession.isFrozen && !mediaFrames.isBusy && !isPreparingImage,
                    onAutoFrame: canAutoFrame ? { autoFrame() } : nil,
                    isAutoFraming: framingSession.isAnalyzing,
                    autoFramingFeedback: framingSession.feedback,
                    onFramingInteraction: { framingInteractionStarted() }
                )
                .accessibilityValue(
                    previewAccessibilityValue(
                        panel: panel
                    )
                )
                .accessibilityAddTraits(
                    framingEditorIsActive ? AccessibilityTraits() : .isButton
                )
                .accessibilityHint(
                    framingEditorIsActive
                        ? "Drag to reposition the photo and pinch to zoom."
                        : "Tap to choose a photo."
                )
                .accessibilityAction {
                    choosePhotoFromPreview()
                }
                .frame(maxWidth: .infinity)
            } else if let previewImage = mediaFrames.scrubbingPreview ?? previewImage {
                Image(uiImage: previewImage)
                    .resizable().scaledToFit()
                    .frame(maxWidth: .infinity)
                    .frame(maxHeight: previewHeight)
                    .accessibilityLabel("Shared photo")
            } else {
                ContentUnavailableView {
                    Label("No display selected", systemImage: "rectangle.slash")
                } description: {
                    Text("Connect a display to preview its panel shape.")
                }
                .frame(maxWidth: .infinity)
            }
        } targets: {
            previewFooter
        }
    }

    private var previewFooter: some View {
        previewTargetPicker
            .frame(maxWidth: .infinity, alignment: .center)
            .accessibilityElement(children: .contain)
    }

    private func choosePhotoFromPreview() {
        guard !framingEditorIsActive else { return }
        isPhotoPickerPresented = true
    }

    private var previewTargetPicker: some View {
        SendPreviewTargetPicker(targets: selectedDisplays.map { .init(id: $0.id, name: $0.name, panel: $0.panel) },
            selectedID: previewDisplay?.id, summary: previewTargetSummary, hasDestination: hasSelectedDestination) {
            previewDeviceID = $0
        }
    }

    private var previewTargetName: String {
        if let bluetoothTarget { return bluetoothTarget.name }
        if selectedDisplays.isEmpty {
            return String(localized: "None selected")
        }
        return previewDisplay?.name ?? String(localized: "Preview Display")
    }

    private var previewTargetSummary: String {
        guard hasSelectedDestination, let panel = previewPanel else {
            return previewTargetName
        }
        let aspect = PanelAspectRatio(panel: panel).displayName
        return "\(previewTargetName) · \(panel.width) × \(panel.height) · \(aspect)"
    }


    private var targetCard: some View {
        SendDisplayTargetsCard(serverOffline: model.isServerOffline) {
            if sendTargets.isEmpty && !model.isServerOffline {
                SendNoDisplays {
                    Task { await model.refresh() }
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(sendTargets) { target in
                        let panel = bluetoothSession?.panel(for: target) ?? target.panel
                        Button {
                            select(target)
                            hapticEvent.trigger(.selection)
                        } label: {
                            TesseraeDisplaySelectionRow(
                                name: target.name,
                                resolution: panel.map { "\($0.width)×\($0.height)" } ?? "—",
                                isSelected: target.isBluetooth ? bluetoothTargetID == target.id
                                    : selectedDeviceIDs.contains(target.id),
                                transport: target.isBluetooth ? String(localized: "Bluetooth") : nil,
                                isAvailable: canSelect(target)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSelect(target))
                        .accessibilityIdentifier("send-display-\(target.id)")
                    }
                }
            }
        }
    }

    private var imageSelectionLabel: String {
        if isPreparingImage { return String(localized: "Loading photo or video…") }
        return imageData == nil
            ? String(localized: "Choose a photo or video")
            : String(localized: "Image ready")
    }

    private var isSending: Bool {
        bluetoothSession?.isBusy == true || model.activeOperationIDs.contains(
            source == .photo ? "image" : "link"
        )
    }

    private var sourceIsReady: Bool {
        switch source {
        case .photo:
            imageData != nil && !isPreparingImage && !mediaFrames.isBusy
                && (mediaFrames.source == nil || appliedMediaRevision == mediaFrames.outputRevision)
        case .link:
            linkURL != nil && supportedLinkKinds.contains(linkKind)
        }
    }

    private var linkURL: URL? {
        let trimmed = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            let url = URL(string: trimmed),
            let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https",
            url.host() != nil,
            url.user() == nil,
            url.password() == nil
        else {
            return nil
        }
        return url
    }

    private var supportsLinks: Bool {
        !supportedLinkKinds.isEmpty
    }

    private var supportedLinkKinds: [LinkPushKind] {
        model.supportedLinkPushKinds
    }

    private var supportedLinkKindsID: String {
        supportedLinkKinds.map(\.capability).joined(separator: ",")
    }

    private var previewDisplay: DisplaySummary? {
        if let previewDeviceID,
           selectedDeviceIDs.contains(previewDeviceID),
           let preview = model.displays.first(
               where: { $0.id == previewDeviceID }
           ) {
            return preview
        }
        return model.sortedDisplays.first {
            selectedDeviceIDs.contains($0.id)
        } ?? model.sortedDisplays.first
    }

    private var previewPanel: PanelProfile? {
        if let bluetoothTarget {
            return bluetoothSession?.panel(for: bluetoothTarget) ?? bluetoothTarget.panel
        }
        return previewDisplay?.panel
    }

    private var selectedDisplays: [DisplaySummary] {
        model.sortedDisplays.filter { selectedDeviceIDs.contains($0.id) }
    }

    private var supportsImageFraming: Bool {
        bluetoothTargetID != nil || model.capabilities?.supportsImageFraming == true
    }

    private var maximumFramingZoom: Double {
        bluetoothTargetID != nil ? 4 : max(model.capabilities?.limits.imageFramingMaxZoom ?? 1, 1)
    }

    private var framingEditorIsActive: Bool {
        source == .photo
            && fitMode == .fill
            && previewImage != nil
            && supportsImageFraming
    }

    private var canAutoFrame: Bool {
        framingEditorIsActive && hasSelectedDestination && !isPreparingImage && !mediaFrames.isBusy
    }

    private var automaticFramingContext: PhotoFramingSession.AutomaticContext {
        .init(
            imageID: framingSession.imageID, instanceID: model.activeStorageID,
            aspect: previewAspectRatio, targetIDs: bluetoothTargetID.map { [$0] } ?? selectedDeviceIDs, maximumZoom: maximumFramingZoom,
            isReady: canAutoFrame && didLoadSendPreferences && !submission.isSubmitting
        )
    }

    private func framingInteractionStarted() {
        guard let previewAspectRatio else { return }
        framingSession.userDidInteract(with: previewAspectRatio)
    }

    private func autoFrame() {
        guard canAutoFrame, let imageData, let previewAspectRatio else { return }
        framingSession.request(data: imageData, aspect: previewAspectRatio, maximumZoom: maximumFramingZoom)
    }

    private var previewAspectRatio: PanelAspectRatio? {
        previewPanel.map(PanelAspectRatio.init(panel:))
    }

    private var previewImageFraming: ImageFraming {
        guard let previewAspectRatio else { return .centeredFill }
        return framingSession.framing(for: previewAspectRatio)
    }

    private var previewImageFramingBinding: Binding<ImageFraming>? {
        guard framingEditorIsActive, let previewAspectRatio else { return nil }
        return Binding(
            get: {
                framingSession.framing(for: previewAspectRatio)
            },
            set: { framing in
                framingSession.setFraming(framing, for: previewAspectRatio)
            }
        )
    }

    private var outgoingImageTargetGroups: [ImageSendTargetGroup] {
        imageSendTargetGroups(
            displays: model.sortedDisplays,
            selectedDeviceIDs: selectedDeviceIDs,
            framingsByAspect: framingSession.framings,
            separatesByAspect: framingEditorIsActive,
            maximumZoom: maximumFramingZoom
        )
    }

    private func previewAccessibilityValue(panel: PanelProfile) -> String {
        if framingEditorIsActive {
            return "fill, \(panel.width) by \(panel.height), \(previewImageFraming.zoom.formatted(.number.precision(.fractionLength(1...2)))) times zoom"
        }
        return "\(fitMode.rawValue), \(panel.width) by \(panel.height)"
    }

    private var availableFitModes: [ImageFitMode] {
        if bluetoothTargetID != nil { return [.fill, .fit] }
        let advertised = model.capabilities?.limits.imageFitModes
            ?? ImageFitMode.legacyModes
        let modes = ImageFitMode.allCases.filter(advertised.contains)
        return modes.isEmpty ? ImageFitMode.legacyModes : modes
    }

    private var sendPreferenceContextID: String {
        [
            model.activeStorageID ?? "none",
            model.displays.map(\.id).sorted().joined(separator: ","),
            (model.capabilities?.limits.imageFitModes ?? ImageFitMode.legacyModes)
                .map(\.rawValue).joined(separator: ","),
        ].joined(separator: "|")
    }

    private var sendPreferenceSelection: SendPreferenceSelection {
        SendPreferenceSelection(
            deviceIDs: Array(selectedDeviceIDs).sorted(),
            fit: fitMode
        )
    }

    private func loadSendPreferences() async {
        guard bluetoothTargetID == nil else { return }
        didLoadSendPreferences = false
        defer { if !Task.isCancelled { didLoadSendPreferences = true } }
        let preferences = await model.savedSendPreferences()
        let availableIDs = Set(sendTargets.filter { !$0.isBluetooth }.map(\.id))
        let preferredIDs = Set(preferences?.deviceIDs ?? [])
            .intersection(availableIDs)

        guard !Task.isCancelled, bluetoothTargetID == nil else { return }
        if model.isServerOffline {
            selectedDeviceIDs = []
        } else if !preferredIDs.isEmpty {
            selectedDeviceIDs = preferredIDs
        } else {
            selectedDeviceIDs = Set(sendTargets.filter { !$0.isBluetooth }.prefix(1).map(\.id))
        }

        if let preferredFit = preferences?.imageFitMode,
           [.fill, .fit].contains(preferredFit),
           availableFitModes.contains(preferredFit)
        {
            fitMode = preferredFit
        } else if !availableFitModes.contains(fitMode) {
            fitMode = availableFitModes.contains(.fill)
                ? .fill
                : availableFitModes.first ?? .fill
        }

        previewDeviceID = model.sortedDisplays.first {
            selectedDeviceIDs.contains($0.id)
        }?.id ?? model.sortedDisplays.first?.id
        didLoadSendPreferences = true
    }

    private func normalizeLinkSelection() {
        guard supportsLinks else {
            source = .photo
            return
        }
        if !supportedLinkKinds.contains(linkKind) {
            linkKind = supportedLinkKinds.first ?? .webpage
        }
    }

    private func load(_ item: MediaPickerSelection?) async {
        guard let item else { return }
        let revision = UUID()
        imageLoadRevision = revision
        isPreparingImage = true
        defer { if imageLoadRevision == revision { isPreparingImage = false } }
        do {
            let source = try await item.load(maximumPixelSize: model.imagePreparationMaxEdge)
            guard imageLoadRevision == revision, !Task.isCancelled else { return }
            mediaFrames.adopt(source)
            applyMediaFrame()
            loadedPickerItem = item
        } catch {
            guard imageLoadRevision == revision, !Task.isCancelled else { return }
            model.lastError = error.localizedDescription
        }
    }

    private func applyMediaFrame() {
        guard appliedMediaRevision != mediaFrames.outputRevision else { return }
        guard let prepared = mediaFrames.output, let source = mediaFrames.source else { return }
        appliedMediaRevision = mediaFrames.outputRevision
        imageData = prepared.data
        imageContentType = prepared.contentType
        previewImage = UIImage(data: prepared.data)
        if appliedMediaSourceID != source.id {
            resetImageFramingState()
            appliedMediaSourceID = source.id
        } else {
            framingSession.discardAnalysis()
        }
    }

    private func resetImageFramingState() {
        framingSession.replaceImage()
    }
}

struct SendPreviewTarget: Identifiable {
    let id: String
    let name: String
    let panel: PanelProfile
}

struct SendPreviewTargetPicker: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let targets: [SendPreviewTarget]
    let selectedID: String?
    let summary: String
    let hasDestination: Bool
    let select: (String) -> Void

    var body: some View {
        if targets.count > 1 {
            Menu {
                ForEach(targets) { target in
                    Button {
                        select(target.id)
                    } label: {
                        Label("\(target.name) · \(PanelAspectRatio(panel: target.panel).displayName)",
                            systemImage: selectedID == target.id ? "checkmark.circle.fill" : "circle")
                    }
                    .accessibilityIdentifier("send-preview-display-\(target.id)")
                }
            } label: {
                label(showsChevron: true)
            }
            .menuIndicator(.hidden)
            .accessibilityIdentifier("send-preview-display-picker")
        } else {
            label(showsChevron: false)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(summary)
                .accessibilityIdentifier("send-preview-display-picker")
        }
    }

    private func label(showsChevron: Bool) -> some View {
        HStack(spacing: 5) {
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: hasDestination ? "rectangle.on.rectangle" : "rectangle.slash")
                    .accessibilityHidden(true)
            }
            Text(summary)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .fixedSize()
                    .layoutPriority(2)
                    .accessibilityHidden(true)
            }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(TesseraeTheme.accent)
        .padding(.horizontal, 2)
        .padding(.vertical, 7)
        .frame(height: dynamicTypeSize.isAccessibilitySize ? nil : 44)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .layoutPriority(1)
    }
}

struct SendDisplayTargetsCard<Content: View>: View {
    var serverOffline = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: TesseraeComposerLayout.selectionCardSpacing) {
            ViewThatFits(in: .horizontal) {
                HStack { heading }
                VStack(alignment: .leading) { heading }
            }
            content()
        }
        .tesseraeCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("send-displays-card")
    }

    @ViewBuilder private var heading: some View {
        Text("Displays").font(.headline)
        if serverOffline {
            Spacer(minLength: 4)
            Label("Server connection issue", systemImage: "icloud.slash")
                .font(.footnote.weight(.medium))
                .foregroundStyle(TesseraeTheme.warning)
                .accessibilityIdentifier("send-server-offline")
        }
    }
}

struct SendNoDisplays: View {
    let refresh: (() -> Void)?

    var body: some View {
        ContentUnavailableView {
            Label("No Displays", systemImage: "rectangle.slash")
        } description: {
            Text("Refresh Displays before sending an image.")
        } actions: {
            if let refresh {
                Button("Refresh", action: refresh).buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private enum SendSource: Hashable {
    case photo
    case link
}

private extension LinkPushKind {
    var displayName: String {
        switch self {
        case .imageURL:
            String(localized: "Image URL")
        case .webpage:
            String(localized: "Webpage Snapshot")
        }
    }

    var systemImage: String {
        switch self {
        case .imageURL:
            "photo.badge.arrow.down"
        case .webpage:
            "safari"
        }
    }

    var helpText: String {
        switch self {
        case .imageURL:
            String(
                localized: "Fetch the link as an image, then apply the selected layout."
            )
        case .webpage:
            String(
                localized: "Render a desktop-width webpage snapshot, then apply the selected layout."
            )
        }
    }
}

private struct SendPreferenceSelection: Equatable {
    let deviceIDs: [String]
    let fit: ImageFitMode
}
