import PhotosUI
import SwiftUI
import TesseraeKit

struct NearbyDeviceSheet: View {
    let device: NearbyTesseraeDevice
    let onPhotoReceived: (TesseraeMessage) -> Void
    var body: some View {
        if device.mode == .photo {
            NearbyPhotoSendView(device: device, onPhotoReceived: onPhotoReceived)
        }
        else { NearbyDeviceSetupView(device: device) }
    }
}

struct NearbyPhotoSendView: View {
    private enum Phase: Equatable {
        case invitation, connecting, editing, received, failed
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(NearbyDeviceManager.self) private var nearby
    let device: NearbyTesseraeDevice
    let onPhotoReceived: (TesseraeMessage) -> Void
    private var isUnifiedPhoto: Bool { device.photoProtocol == .tesseraeV2 }
    @State private var hasStarted = false
    @State private var didConnect = false
    @State private var isFinishing = false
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
    @State private var sendTask: Task<Void, Never>?
    private var panel: PanelProfile {
        nearby.photoCapabilities?.panel
            ?? PanelProfile(width: 400, height: 300, gamut: "bwry_4", orientation: "landscape")
    }
    private var sendTitle: String {
        isUnifiedPhoto ? String(localized: "Send Photo over Bluetooth") : String(localized: "Send to PicPak")
    }
    private var aspect: PanelAspectRatio { PanelAspectRatio(panel: panel) }
    private var busy: Bool {
        preparing || mediaFrames.isBusy || nearby.photoState == .sending || nearby.photoState == .received
            || (mediaFrames.source != nil && appliedMediaRevision != mediaFrames.outputRevision)
    }
    private var canEditFraming: Bool { image != nil && fit == .fill }
    private var phase: Phase {
        guard hasStarted else { return .invitation }
        if isFinishing || nearby.photoState == .received { return .received }
        if case .failed = nearby.connectionState { return .failed }
        return nearby.connectionState == .ready ? .editing : .connecting
    }
    private var preferredDetent: PresentationDetent {
        phase == .editing || phase == .received || dynamicTypeSize.isAccessibilitySize ? .large : .height(360)
    }

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .invitation: introduction
                case .editing: composer
                case .received: Color.clear
                case .connecting, .failed: centeredStatus
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .tesseraeScreenBackground()
            .navigationTitle(phase == .editing ? sendTitle : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(phase == .received ? .hidden : .visible, for: .navigationBar)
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
        .animation(reduceMotion || phase == .received ? nil : .easeInOut(duration: 0.18), value: phase)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .interactiveDismissDisabled(busy)
        .mediaLibraryPicker(isPresented: $photoPickerPresented, selection: $selection)
        .onChange(of: mediaFrames.outputRevision) { _, _ in applyMediaFrame() }
        .onDisappear { mediaFrames.cancelWork() }
        .onAppear { mediaFrames.loadTimeline() }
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
        .onChange(of: phase) { _, phase in
            if phase == .received { finishReceivedPhoto() }
        }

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
            let sending = nearby.photoState == .sending
            ZStack {
                Button { send() } label: {
                    Label(sendTitle, systemImage: "paperplane.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(TesseraeTheme.accentFill).controlSize(.large)
                .foregroundStyle(.white)
                .disabled(image == nil || busy)
                .opacity(preparing || sending ? 0 : 1)
                .accessibilityHidden(preparing || sending)
                .accessibilityIdentifier("ble-send-photo")

                VStack(spacing: 8) {
                    Text(sending ? String(localized: "Sending photo…") : String(localized: "Preparing…"))
                        .font(.subheadline)
                        .contentTransition(.opacity)
                    ProgressView(value: sending ? nearby.photoProgress : 0)
                        .tint(TesseraeTheme.info)
                }
                .frame(maxWidth: .infinity)
                .opacity(preparing || sending ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(!preparing && !sending)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: preparing || sending)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: sending)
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
        if let speed = nearby.photoDeviceStatus?.refreshSpeed {
            Label(speed.displayName, systemImage: "arrow.clockwise")
                .accessibilityLabel("Refresh speed: \(speed.displayName)")
        }
        if nearby.photoDeviceStatus?.batteryText == nil,
           nearby.photoDeviceStatus?.refreshSpeed == nil {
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

    private func send() {
        guard let image, !busy else { return }
        preparing = true
        localError = nil
        framing.freeze()
        sendTask = Task { @MainActor in
            defer { preparing = false; framing.resumeEditing() }
            do {
                let data: Data
                let rgba: Data
                let capabilities = isUnifiedPhoto ? nearby.photoCapabilities : nil
                if isUnifiedPhoto {
                    guard let capabilities, nearby.connectionState == .ready else {
                        throw BLESetupProtocolError.unsupportedVersion
                    }
                    rgba = try LocalBluetoothPhotoRenderer.raster(image: image, fit: fit,
                        framing: framing.framing(for: aspect), capabilities: capabilities)
                    data = try await LocalBluetoothPhotoRenderer.encode(rgba: rgba, capabilities: capabilities)
                } else {
                    rgba = try PicPakPhotoEncoder.raster(image: image, fit: fit, framing: framing.framing(for: aspect))
                    data = try await Task.detached(priority: .userInitiated) { try PicPakPhotoEncoder.encode(rgba: rgba) }.value
                }
                try Task.checkCancellation()
                let preview = try LocalBluetoothPhotoRenderer.previewPNG(rgba: rgba,
                    width: capabilities?.visibleWidth ?? PicPakPhotoEncoder.width,
                    height: capabilities?.visibleHeight ?? PicPakPhotoEncoder.height)
                try await nearby.sendPhoto(data, to: device, capabilityDigest: capabilities?.digest, previewPNG: preview)
            } catch { if !Task.isCancelled { localError = error.localizedDescription } }
        }
    }

    private func finishReceivedPhoto() {
        guard phase == .received, !isFinishing else { return }
        isFinishing = true
        let confirmation = String(localized: "Sent to \(device.name)")
        let warning = nearby.displayRecords.storageError
        let message = warning.map { "\(confirmation)\n\($0)" } ?? confirmation
        // The presenting page shows this only after the sheet finishes closing.
        onPhotoReceived(TesseraeMessage(
            id: "nearby-photo.sent",
            text: message,
            kind: warning == nil ? .success : .warning,
            lifetime: .automatic(seconds: warning == nil ? 3 : 8),
            survivesPresentationChange: true,
            accessibilityIdentifier: "ble-photo-sent",
            haptic: .success
        ))
        close()
    }

    private func close() {
        sendTask?.cancel()
        framing.discardAnalysis()
        nearby.endSession(for: device)
        dismiss()
    }
}
