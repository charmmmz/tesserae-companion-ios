import SwiftUI

@MainActor
@Observable
final class CompanionPresentation {
    enum Sheet {
        case settings, send, uploads
    }

    var sheet: Sheet?
    var isSendComposerPresented = false
    let sendSubmission = SendSubmissionSession()

    // A dismissal from one presenter must not clear a newer destination.
    func isPresented(_ destination: Sheet) -> Binding<Bool> {
        Binding(
            get: { self.sheet == destination },
            set: { presented in
                if presented { self.sheet = destination }
                else if self.sheet == destination { self.sheet = nil }
            }
        )
    }
}

struct TesseraeSettingsToolbarButton: View {
    @Environment(CompanionPresentation.self) private var presentation

    var body: some View {
        Button("Settings", systemImage: "gearshape") {
            presentation.sheet = .settings
        }
        .accessibilityIdentifier("root-settings")
    }
}

struct TesseraeSendButton: View {
    @Environment(CompanionPresentation.self) private var presentation
    @State private var hapticEvent = TesseraeHapticEvent()
    var serverOffline = false

    var body: some View {
        Button("Send", systemImage: "paperplane.fill") {
            hapticEvent.trigger(.lightImpact)
            presentation.sheet = .send
        }
        .tesseraeHapticFeedback(trigger: hapticEvent)
        .accessibilityValue(serverOffline ? Text("Server connection issue") : Text(""))
        .accessibilityHint("Opens the Send composer.")
        .accessibilityIdentifier("root-send-action")
        .disabled(presentation.sendSubmission.isSubmitting)
    }
}

struct TesseraeRootToolbar<ContextAction: View>: ToolbarContent {
    var showsGlobalActions = true
    @ViewBuilder let contextAction: ContextAction

    var body: some ToolbarContent {
        TesseraeToolbarActions(identifier: "root-toolbar-actions") {
            contextAction
            if showsGlobalActions {
                TesseraeSettingsToolbarButton()
            }
        }
    }
}

private enum AppTab: Hashable {
    case displays
    case dashboards
    case gallery
    case activity
}

struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @Environment(GalleryUploadCoordinator.self) private var galleryUploads
    @Environment(TesseraeMessageCenter.self) private var messageCenter
    @State private var selection: AppTab = .displays
    @State private var dashboardRoute: DashboardSettingsRoute?
    @Environment(CompanionPresentation.self) private var presentation

    var body: some View {
        tabs
            .tesseraeTabSendChrome(isEnabled: selection != .dashboards || dashboardRoute == nil,
                                    serverOffline: model.isServerOffline)
            .sheet(isPresented: presentation.isPresented(.send)) {
                SendComposerSheet { presentation.sheet = nil }
            }
            .sheet(isPresented: presentation.isPresented(.uploads)) {
                GalleryUploadDetailView()
            }
            .onChange(of: presentation.sendSubmission.activityRequest?.id) { _, id in
                if id != nil { selection = .activity }
            }
            .onChange(of: galleryUploads.hasUploads) { _, hasUploads in
                if !hasUploads && presentation.sheet == .uploads {
                    presentation.sheet = nil
                }
            }
            .onChange(of: presentation.sheet) { _, sheet in
                galleryUploads.setDetailsPresented(sheet == .uploads)
            }
            .task {
#if DEBUG
                if ProcessInfo.processInfo.environment[
                    "TESSERAE_UI_TEST_GALLERY_UPLOAD_CAPSULE"
                ] == "1" {
                    galleryUploads.seedForUITesting()
                }
#endif
                synchronizeGalleryUploadMessage()
            }
            .onChange(of: galleryUploadMessageRevision) { _, _ in
                synchronizeGalleryUploadMessage()
            }
    }

    private var rootContentIsVisible: Bool {
        presentation.sheet == nil
    }

    private var tabs: some View {
        TabView(selection: $selection) {
            DisplaysView(isActive: selection == .displays && rootContentIsVisible)
            .tesseraeTabSendViewport(isSelected: selection == .displays)
            .tabItem { Label("Displays", systemImage: "display") }
            .tag(AppTab.displays)

            DashboardsView(settingsRoute: $dashboardRoute, isActive: selection == .dashboards && rootContentIsVisible)
            .tesseraeTabSendViewport(isSelected: selection == .dashboards)
            .tabItem { Label("Dashboards", systemImage: "rectangle.grid.2x2") }
            .tag(AppTab.dashboards)

            if model.supportsGallery {
                tabNavigation(title: "Library") {
                    GalleryView(
                        isActive: selection == .gallery && rootContentIsVisible
                    )
                }
                .tesseraeTabSendViewport(isSelected: selection == .gallery)
                .tabItem {
                    Label("Library", systemImage: "photo.on.rectangle.angled")
                }
                .tag(AppTab.gallery)
            }

            tabNavigation(title: "Activity") {
                ActivityView(
                    isActive: selection == .activity && rootContentIsVisible
                )
            }
            .tesseraeTabSendViewport(isSelected: selection == .activity)
            .tabItem { Label("Activity", systemImage: "clock.arrow.circlepath") }
            .tag(AppTab.activity)
        }
    }

    private var galleryUploadMessageRevision: String {
        let counts = galleryUploads.counts
        return [
            galleryUploads.hasUploads ? "visible" : "hidden",
            galleryUploads.isWorking ? "working" : "idle",
            String(counts.total),
            String(counts.finished),
            String(counts.uploaded),
            String(counts.failed),
        ].joined(separator: "|")
    }

    private func synchronizeGalleryUploadMessage() {
        guard galleryUploads.hasUploads else {
            messageCenter.dismiss(id: "gallery.uploads")
            return
        }

        let counts = galleryUploads.counts
        let kind: TesseraeMessageKind
        let priority: TesseraeMessagePriority
        if galleryUploads.isWorking {
            kind = .progress(fraction: Double(counts.finished) / Double(max(counts.total, 1)))
            priority = .normal
        } else if counts.failed > 0 {
            kind = .error
            priority = .critical
        } else {
            kind = .success
            priority = .normal
        }

        messageCenter.post(
            TesseraeMessage(
                id: "gallery.uploads",
                text: galleryUploads.capsuleTitle,
                kind: kind,
                lifetime: .persistent,
                priority: priority,
                systemImage: galleryUploads.isWorking ? "tray.and.arrow.up"
                    : counts.failed > 0 ? "exclamationmark.triangle.fill" : "checkmark",
                accessibilityIdentifier: "gallery-upload-button",
                accessibilityHint: String(localized: "Show Upload Details"),
                haptic: galleryUploads.isWorking
                    ? nil
                    : counts.failed > 0 ? .error : .success,
                tapAction: {
                    presentation.sheet = .uploads
                }
            )
        )
    }

    private func tabNavigation<Content: View>(
        title: LocalizedStringKey,
        @ViewBuilder content: () -> Content
    ) -> some View {
        NavigationStack {
            content()
                .navigationTitle(title)
                .tesseraeMessageCenter()
        }
    }
}

struct SendComposerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(CompanionPresentation.self) private var presentation
    private var submission: SendSubmissionSession { presentation.sendSubmission }
    var initialImage: SendImageDraft? = nil

    let close: () -> Void

    var body: some View {
        SendComposerPanel(title: String(localized: "Send"), isSubmitting: submission.isSubmitting, close: close) {
            SendView(initialImage: initialImage, prioritizesFramingGesture: true, submission: submission)
        }
        .alert("Something Went Wrong", isPresented: Binding(
            get: { model.lastError != nil && !submission.isSubmitting },
            set: { if !$0 && !submission.isSubmitting { model.lastError = nil } }
        )) {
            Button("OK", role: .cancel) { model.lastError = nil }
        } message: {
            Text(model.lastError ?? "")
        }
    }
}

struct SendComposerPanel<Content: View>: View {
    @Environment(CompanionPresentation.self) private var presentation
    let title: String
    let isSubmitting: Bool
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationStack {
            content()
                .tesseraeMessageCenter()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark", action: close)
                            .labelStyle(.iconOnly)
                            .disabled(isSubmitting)
                            .accessibilityIdentifier("root-send-close")
                    }
                }
        }
        .frame(idealWidth: 960, idealHeight: 760)
        .presentationSizing(.fitted)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(isSubmitting)
        .onAppear { presentation.isSendComposerPresented = true }
        .onDisappear { presentation.isSendComposerPresented = false }
    }
}
