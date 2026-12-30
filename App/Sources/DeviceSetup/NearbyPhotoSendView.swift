import PhotosUI
import SwiftUI
import TesseraeKit

/// Keep the selected still and its crop in memory only until receipt or explicit recovery.
struct BluetoothPhotoDraft: Identifiable {
    let id = UUID()
    let device: NearbyTesseraeDevice
    let deviceID: String
    let name: String
    let panel: PanelProfile
    let image: UIImage
    let data: Data?
    let fit: ImageFitMode
    let framing: ImageFraming
    var failure: String?
}

/// Workspaces without the tab bar have their own bottom safe area for transfer feedback.
struct BluetoothPhotoPresentation: ViewModifier {
    @Environment(CompanionPresentation.self) private var presentation
    @Environment(NearbyDeviceManager.self) private var nearby
    var isActive = true
    var hasTabSendButton = false
    var showsNotices = false

    func body(content: Content) -> some View {
        let submission = presentation.sendSubmission
        content
            .overlayPreferenceValue(OnboardingActionsBounds.self) { actions in
                if isActive && !hasTabSendButton {
                    GeometryReader { geometry in
                        // Keep both onboarding shortcuts accessible, including with larger text.
                        let bottom = actions.map { geometry[$0].minY } ?? geometry.size.height
                        TesseraeFloatingSendAction(showsComposerButton: false, showsNotices: showsNotices)
                            .frame(maxHeight: max(0, bottom), alignment: .bottom)
                    }
                }
            }
            .sheet(item: Binding(
                get: { isActive && !presentation.isSendComposerPresented ? submission.editingBluetoothPhoto : nil },
                set: { draft in
                    if draft == nil, let current = submission.editingBluetoothPhoto,
                       !submission.ownsBluetoothSession(nearby) {
                        nearby.endSession(for: current.device)
                    }
                    submission.editingBluetoothPhoto = draft
                }
            )) { draft in
                NearbyPhotoSendView(device: draft.device, recovery: draft)
            }
    }
}

struct NearbyDeviceSheet: View {
    let device: NearbyTesseraeDevice
    var body: some View {
        if device.mode == .photo {
            NearbyPhotoSendView(device: device)
        } else {
            NearbyDeviceSetupView(device: device)
        }
    }
}

struct NearbyPhotoSendView: View {
    private enum Phase: Equatable {
        case invitation, connecting, editing, failed
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(NearbyDeviceManager.self) private var nearby
    @Environment(CompanionPresentation.self) private var presentation
    @Environment(TesseraeMessageCenter.self) private var messageCenter
    let device: NearbyTesseraeDevice
    var recovery: BluetoothPhotoDraft?
    private var submission: SendSubmissionSession { presentation.sendSubmission }
    private var isUnifiedPhoto: Bool { device.photoProtocol == .tesseraeV2 }
    @State private var hasStarted = false
    @State private var didConnect = false
    @State private var loadedSelection: MediaPickerSelection?
    @State private var mediaFrames = MediaFrameSession()
    @State private var appliedMediaSourceID: UUID?
    @State private var appliedMediaRevision: UUID?
    @State private var deviceDetailsExpanded = false
    @State private var photoPickerPresented = false
    @State private var selection: MediaPickerSelection?
    @State private var previewHeight: CGFloat = 250
    @State private var image: UIImage?
    @State private var imageData: Data?
    @State private var fit: ImageFitMode = .fill
    @State private var framing = PhotoFramingSession()
    @State private var preparing = false
    @State private var localError: String?
    private var panel: PanelProfile {
        nearby.photoCapabilities?.panel ?? recovery?.panel
            ?? PanelProfile(width: 400, height: 300, gamut: "bwry_4", orientation: "landscape")
    }
    private var sendTitle: String {
        isUnifiedPhoto ? String(localized: "Send Photo over Bluetooth") : String(localized: "Send to PicPak")
    }
    private var aspect: PanelAspectRatio { PanelAspectRatio(panel: panel) }
    private var busy: Bool {
        preparing || mediaFrames.isBusy || submission.isSubmitting
            || (mediaFrames.source != nil && appliedMediaRevision != mediaFrames.outputRevision)
    }
    private var canEditFraming: Bool { image != nil && fit == .fill }
    private var phase: Phase {
        if recovery != nil { return .editing }
        guard hasStarted else { return .invitation }
        if case .failed = nearby.connectionState { return .failed }
        return nearby.connectionState == .ready ? .editing : .connecting
    }
    private var preferredDetent: PresentationDetent {
        phase == .editing || dynamicTypeSize.isAccessibilitySize ? .large : .height(360)
    }

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .invitation: introduction
                case .editing: composer
                case .connecting, .failed: centeredStatus
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .tesseraeScreenBackground()
            .navigationTitle(phase == .editing ? sendTitle : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { close() }.labelStyle(.iconOnly)
                }
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            previewHeight = composerCanvasHeight(in: size)
        }
        .frame(idealWidth: 960, idealHeight: 760)
        .presentationSizing(.fitted)
        .presentationDetents([preferredDetent])
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: phase)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .interactiveDismissDisabled(busy)
        .mediaLibraryPicker(isPresented: $photoPickerPresented, selection: $selection)
        .onChange(of: mediaFrames.outputRevision) { _, _ in applyMediaFrame() }
        .onDisappear { mediaFrames.cancelWork() }
        .onAppear {
            if let recovery, image == nil {
                image = recovery.image
                imageData = recovery.data
                fit = recovery.fit
                framing.setFraming(recovery.framing, for: PanelAspectRatio(panel: recovery.panel))
                localError = recovery.failure
            }
            mediaFrames.loadTimeline()
        }
        .task(id: hasStarted) {
            // Discovery only offers the invitation. Connect once the user chooses Send.
            guard hasStarted, !didConnect else { return }
            didConnect = true
            nearby.connect(to: device, qrCode: nil)
#if DEBUG
            if ProcessInfo.processInfo.environment["TESSERAE_UI_TEST_PICPAK_PHOTO"] == "1"
                || ProcessInfo.processInfo.environment["TESSERAE_UI_TEST_UNIFIED_PHOTO"] == "1" {
                let format = UIGraphicsImageRendererFormat(); format.scale = 1
                image = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 300), format: format).image { c in
                    UIColor.systemYellow.setFill(); c.fill(CGRect(x: 0, y: 0, width: 600, height: 300))
                    UIColor.systemRed.setFill(); c.fill(CGRect(x: 70, y: 60, width: 150, height: 160))
                    UIColor.black.setFill(); c.fill(CGRect(x: 240, y: 100, width: 100, height: 100))
                }
                imageData = image?.pngData()
            }
            if let value = ProcessInfo.processInfo.environment["TESSERAE_UI_TEST_MEDIA"] {
                do {
                    let source = try await MediaFrameFixtures.source(kind: value == "live" ? .livePhoto : .video)
                    try Task.checkCancellation()
                    mediaFrames.adopt(source)
                    applyMediaFrame()
                } catch { if !Task.isCancelled { localError = error.localizedDescription } }
            }
#endif
        }
        .task(id: selection) { await loadPhoto() }
    }

    private var introduction: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            TesseraeEInkDisplayArtwork(isMaintenance: false)
            VStack(spacing: 5) {
                Text("Ready to Receive").font(.title2.bold())
                DisplayHardwareBadge(presentation: DisplayHardwarePresentation(kind: nearby.resolvedHardware?.catalogKind ?? device.hardware.catalogKind))
                Text(device.name).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Send") {
                hasStarted = true
            }
            .buttonStyle(.borderedProminent)
            .tint(TesseraeTheme.accentFill)
            .foregroundStyle(.white)
            .controlSize(.large)
            .accessibilityIdentifier("ble-photo-start")
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 18)
    }

    private var composer: some View {
        AdaptiveComposerLayout {
            previewCard
        } controls: {
            if let recovery, !connectedToOriginalDisplay {
                reconnectControls(for: recovery)
            } else {
                Button { send() } label: {
                    Label(sendTitle, systemImage: "paperplane.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(TesseraeTheme.accent).controlSize(.large)
                .foregroundStyle(.white)
                .disabled(image == nil || busy)
                .accessibilityIdentifier("ble-send-photo")
            }
            if let localError { Text(localError).font(.footnote).foregroundStyle(.secondary) }
            Text(isUnifiedPhoto
                 ? String(localized: "Keep this app open and close to the display. Automatic updates stay paused in Bluetooth mode.")
                 : String(localized: "Keep this app open and your device close to PicPak."))
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }

    private var centeredStatus: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 18) {
                    if case .failed(let message) = nearby.connectionState {
                        Image(systemName: "exclamationmark.circle")
                            .font(.system(size: 44)).foregroundStyle(TesseraeTheme.danger)
                        Text(message).foregroundStyle(.secondary)
                    } else {
                        ProgressView()
                            .tint(TesseraeTheme.info)
                            .controlSize(.large)
                        Text(nearby.statusMessage ?? "Connecting securely…")
                            .font(.headline)
                        Text("Keep your device close.").foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 320)
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                .accessibilityIdentifier("ble-photo-status")
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: TesseraeComposerLayout.contentCardSpacing) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) { previewHeader }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 10) { previewHeader }
            }

            TesseraePanelImagePreview(
                image: mediaFrames.scrubbingPreview ?? image, panel: panel, fit: fit, maximumCanvasHeight: previewHeight,
                emptyTitle: preparing ? "Loading photo or video…" : "Choose a photo or video",
                accessibilityIdentifier: "ble-photo-preview",
                imageAccessibilityIdentifier: "ble-photo-image",
                framing: canEditFraming ? Binding(
                    get: { framing.framing(for: aspect) },
                    set: { framing.setFraming($0, for: aspect) }
                ) : nil,
                fitSelection: $fit,
                maximumFramingZoom: 4,
                onCanvasTap: { if !canEditFraming && !busy { photoPickerPresented = true } },
                prioritizesFramingGesture: true,
                framingEditingEnabled: !busy,
                onAutoFrame: canEditFraming ? {
                    if let imageData { framing.request(data: imageData, aspect: aspect, maximumZoom: 4) }
                } : nil,
                isAutoFraming: framing.isAnalyzing, autoFramingFeedback: framing.feedback,
                onFramingInteraction: { framing.userDidInteract(with: aspect) }
            )
            .accessibilityHint(canEditFraming ? "Drag to reposition the photo and pinch to zoom." : "Tap to choose a photo.")

            MediaFrameControls(session: mediaFrames, isSending: preparing || nearby.photoState == .sending)

            Label("\(device.name) · \(panel.width) × \(panel.height)", systemImage: "rectangle.on.rectangle")
                .accessibilityIdentifier("ble-photo-resolution")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)

            deviceStatus
        }
        .tesseraeCard()
    }

    private var deviceStatus: some View {
        DisclosureGroup(isExpanded: $deviceDetailsExpanded) {
            VStack(spacing: 8) {
                if let mode = nearby.photoDeviceStatus?.screenMode {
                    LabeledContent("Screen Mode", value: mode.title)
                }
                if let firmware = nearby.deviceInfo?.firmware {
                    LabeledContent("Firmware", value: firmware)
                }
                if let voltage = nearby.photoDeviceStatus?.voltageText {
                    LabeledContent("Voltage", value: voltage)
                }
            }
            .font(.footnote)
            .padding(.top, 8)
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { deviceStatusLabels }
                VStack(alignment: .leading, spacing: 6) { deviceStatusLabels }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("ble-photo-device-info")
    }

    @ViewBuilder
    private var deviceStatusLabels: some View {
        if let battery = nearby.photoDeviceStatus?.batteryText {
            Label(battery, systemImage: "battery.100")
                .accessibilityLabel("Battery: \(battery)")
        }
        if nearby.photoDeviceStatus?.lowBattery == true {
            Label("Low Battery", systemImage: "exclamationmark.battery")
                .foregroundStyle(TesseraeTheme.warning)
        }
        // A waveform alone on stock firmware doesn't mean the photo uses 16 shades.
        if let speed = nearby.photoDeviceStatus?.refreshSpeed, speed != .chroma {
            Label(speed.displayName, systemImage: "arrow.clockwise")
                .accessibilityLabel("Refresh speed: \(speed.displayName)")
        } else if nearby.photoDeviceStatus?.batteryText == nil {
            Label("Display Info", systemImage: "info.circle")
        }
    }

    @ViewBuilder
    private var previewHeader: some View {
        Text("Preview").font(.headline)
        if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
        if image != nil {
            Button { photoPickerPresented = true } label: {
                Text("Change Photo")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(TesseraeTheme.accent)
                    .padding(.horizontal, 2).padding(.vertical, 7)
            }
            .buttonStyle(.plain).disabled(busy)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityIdentifier("ble-change-photo")
        }
    }

    private func loadPhoto() async {
        guard let selection, selection != loadedSelection else { return }
        preparing = true
        localError = nil
        do {
            let maximumPixelSize = max(1536, panel.width, panel.height)
            let source = try await selection.load(maximumPixelSize: maximumPixelSize)
            try Task.checkCancellation()
            loadedSelection = selection
            mediaFrames.adopt(source)
            applyMediaFrame()
        } catch {
            if !Task.isCancelled { localError = error.localizedDescription }
        }
        if !Task.isCancelled { preparing = false }
    }

    private func applyMediaFrame() {
        guard appliedMediaRevision != mediaFrames.outputRevision else { return }
        guard let prepared = mediaFrames.output, let source = mediaFrames.source else { return }
        appliedMediaRevision = mediaFrames.outputRevision
        imageData = prepared.data
        image = UIImage(data: prepared.data)
        if appliedMediaSourceID != source.id {
            framing.replaceImage()
            appliedMediaSourceID = source.id
        } else { framing.discardAnalysis() }
        framing.requestAutomatically(data: prepared.data, aspect: aspect, maximumZoom: 4)
    }

    private var connectedToOriginalDisplay: Bool {
        nearby.connectionState == .ready && nearby.activeDevice?.id == device.id
            && nearby.deviceInfo?.id == recovery?.deviceID
    }

    @ViewBuilder
    private func reconnectControls(for draft: BluetoothPhotoDraft) -> some View {
        let match = nearby.nearbyDevices.first {
            $0.id == device.id && $0.mode == .photo && $0.photoProtocol == device.photoProtocol
        }
        if nearby.connectionState == .connecting || nearby.connectionState == .authenticating {
            ProgressView("Reconnecting…")
        } else {
            Button("Reconnect to \(draft.name)") {
                guard let match else { return }
                nearby.dismissSuggestion(for: match)
                nearby.connect(to: match, qrCode: nil)
            }
            .accessibilityIdentifier("ble-photo-reconnect")
            .disabled(match == nil || busy)
            if case let .failed(message) = nearby.connectionState {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            } else if nearby.connectionState == .ready {
                Text(BLESetupProtocolError.unexpectedDevice.localizedDescription)
            } else if match == nil {
                Text("Press the display’s button to make it available.")
            }
        }
    }

    private func send() {
        guard let image, !busy, let active = nearby.activeDevice, active.id == device.id,
              let id = nearby.deviceInfo?.id, recovery == nil || connectedToOriginalDisplay else { return }
        let photo = BluetoothPhotoDraft(
            device: active, deviceID: id, name: recovery?.name ?? device.name, panel: panel,
            image: image, data: imageData, fit: fit, framing: framing.framing(for: aspect)
        )
        guard submission.startBluetooth(nearby: nearby, photo: photo, messageCenter: messageCenter) else { return }
        framing.freeze()
        dismiss()
    }

    private func close() {
        framing.discardAnalysis()
        if !submission.ownsBluetoothSession(nearby) { nearby.endSession(for: device) }
        dismiss()
    }
}
