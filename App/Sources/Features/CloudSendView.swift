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

    private var devices: [CloudDevice] { (recovery?.read.devices ?? model.sortedDisplays).filter { $0.panel.compositionGeometry != nil } }
    private var selected: [CloudDevice] { devices.filter { selectedIDs.contains($0.id) } }
    private var preview: CloudDevice? { selected.first { $0.id == previewID } ?? selected.first ?? devices.first }
    private var aspect: PanelAspectRatio? {
        preview?.panel.compositionGeometry.map { .init(width: $0.width, height: $0.height) }
    }
    private var image: UIImage? { media.scrubbingPreview ?? previewImage }
    private var framingBinding: Binding<ImageFraming>? {
        guard fit == .fill, media.output != nil, image != nil, let aspect else { return nil }
        return Binding(get: { framing.framing(for: aspect) }, set: { framing.setFraming($0, for: aspect) })
    }
    private var automaticContext: PhotoFramingSession.AutomaticContext {
        .init(imageID: framing.imageID, instanceID: context.fence.connectionID.rawValue,
            aspect: aspect, targetIDs: selectedIDs, maximumZoom: 4,
            isReady: fit == .fill && media.output != nil && !media.isBusy && !isPreparing && !selectedIDs.isEmpty)
    }
    var body: some View {
        SendComposerPanel(title: String(localized: recovery == nil ? "Send" : "Review Photo"),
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
                        if let error { Text(error).foregroundStyle(.red).accessibilityIdentifier("cloud-send-error") }
                    }
                    .tesseraeCard()
                } controls: {
                    SendDisplayTargetsCard {
                        if let savedDisplayWarning {
                            Text(savedDisplayWarning)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("cloud-send-saved-displays-unavailable")
                        }
                        if !devices.isEmpty || !unavailableIDs.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(devices) { device in
                                    Button {
                                        savedDisplayWarning = nil
                                        if selectedIDs.contains(device.id) { selectedIDs.remove(device.id) }
                                        else { selectedIDs.insert(device.id); previewID = device.id }
                                    } label: {
                                        TesseraeDisplaySelectionRow(name: device.name,
                                            resolution: "\(device.panel.width)×\(device.panel.height)",
                                            isSelected: selectedIDs.contains(device.id), transport: nil, isAvailable: true)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(!didLoadPreferences)
                                    .accessibilityIdentifier("send-display-\(device.id)")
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
                        if devices.isEmpty {
                            SendNoDisplays(refresh: recovery == nil ? { Task { await model.refresh() } } : nil)
                        }
                        Text("A generated frame appears on each display's next wake. Its dashboard binding stays unchanged.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .disabled(isPreparing)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { canvasHeight = composerCanvasHeight(in: $0) }
                .tesseraeScreenBackground()
                .toolbar {
                    TesseraeToolbarActions(identifier: "send-toolbar-actions") {
                        Button("Send to Displays", systemImage: "paperplane.fill") { send() }
                            .disabled(media.output == nil || media.isBusy || media.isScrubbing || isLoadingMedia || selectedIDs.isEmpty || !unavailableIDs.isEmpty || isPreparing || reviewHasExpired)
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
        if let preview {
            let panel = preview.panel.displayProfile
            TesseraePanelImagePreview(image: image, panel: panel, contentInset: preview.panel.underscan ?? 0,
                fit: fit, maximumCanvasHeight: canvasHeight - 14, emptyTitle: String(localized: "Choose a photo or video"),
                accessibilityIdentifier: "send-panel-preview", imageAccessibilityIdentifier: "selected-image-preview",
                framing: framingBinding, fitSelection: $fit, availableFitModes: [.fill, .fit],
                maximumFramingZoom: 4, onCanvasTap: media.output == nil ? { livePhotosOnly = false; pickerPresented = true } : nil,
                prioritizesFramingGesture: true, framingEditingEnabled: !isPreparing && !media.isBusy,
                onAutoFrame: fit == .fill && media.output != nil ? { autoFrame() } : nil,
                isAutoFraming: framing.isAnalyzing, autoFramingFeedback: framing.feedback,
                onFramingInteraction: { if let aspect { framing.userDidInteract(with: aspect) } })
        } else {
            ContentUnavailableView("No Cloud Displays", systemImage: "display")
        }
    }
    private var previewPicker: some View {
        let targets = selected.map { SendPreviewTarget(id: $0.id, name: $0.name, panel: $0.panel.displayProfile) }
        let summary = selected.isEmpty ? String(localized: "None selected") : previewSummary
        return SendPreviewTargetPicker(targets: targets, selectedID: preview?.id, summary: summary,
            hasDestination: !selected.isEmpty) { previewID = $0 }
    }

    private var previewSummary: String {
        guard let preview else { return String(localized: "Preview Display") }
        let panel = preview.panel.displayProfile
        return "\(preview.name) · \(panel.width) × \(panel.height) · \(PanelAspectRatio(panel: panel).displayName)"
    }

    private func loadPreferences() async {
        guard !didLoadPreferences else { return }
        do {
            let preferences = try await host.cloudSendPreferences(context: context)
            guard !Task.isCancelled else { return }
            // Reordering the list must not silently change the default recipient.
            let selection = CloudShareSelection(devices: model.devices, preferredIDs: preferences?.deviceIDs ?? [])
            selectedIDs = selection.initialIDs
            savedDisplayWarning = selection.selectionWarning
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
        guard didLoadPreferences, recovery == nil, savedDisplayWarning == nil, !selectedIDs.isEmpty else { return }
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
    private func send() {
        guard !isPreparing, !isLoadingMedia, let still = media.output, !media.isBusy, !media.isScrubbing,
              !reviewHasExpired, !selectedIDs.isEmpty, unavailableIDs.isEmpty else { return }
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
