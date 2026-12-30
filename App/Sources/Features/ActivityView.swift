import SwiftUI
import TesseraeKit
import ImageIO
import UIKit

struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(CompanionPresentation.self) private var presentation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var expandedEntries = Set<ActivityTimeline.Entry>()
    @State private var filter: ActivityFilter = .all
    private let previewCanvasSize = ActivityCardMetrics.previewSize

    let isActive: Bool

    private var shouldAutoRefresh: Bool {
        isActive && scenePhase == .active
    }

    var body: some View {
        let request = isActive ? presentation.sendSubmission.activityRequest : nil
        let visibleFilter: ActivityFilter = request == nil ? filter : .all
        let timeline = ActivityTimeline(
            jobs: model.jobs,
            history: model.historyItems,
            supportsHistory: model.supportsHistory,
            filter: visibleFilter
        )
        let issues = model.activityIssues
        let queuedImages = model.queuedImageRequests.filter {
            issues.images[$0.id] != nil || visibleFilter.includesQueuedImage(
                $0, isActive: model.activeQueuedImageRequestIDs.contains($0.id)
            )
        }
        let queuedLinks = model.queuedLinkRequests.filter {
            issues.links[$0.id] != nil || visibleFilter.includesQueuedLink(
                $0, isActive: model.activeQueuedLinkRequestIDs.contains($0.id)
            )
        }
        let isEmpty = queuedImages.isEmpty && queuedLinks.isEmpty
            && timeline.jobs.isEmpty && timeline.history.isEmpty

        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if let reason = issues.sharedState {
                        ActivityReadIssue(title: "Couldn’t load shared activity", reason: reason)
                            .accessibilityIdentifier("activity-shared-error")
                    }
                    if let reason = issues.imageQueue {
                        ActivityReadIssue(title: "Couldn’t load queued photos", reason: reason)
                            .accessibilityIdentifier("activity-photos-error")
                    }
                    if let reason = issues.linkQueue {
                        ActivityReadIssue(title: "Couldn’t load queued links", reason: reason)
                            .accessibilityIdentifier("activity-links-error")
                    }
                    if isEmpty && !issues.hasLoadError {
                        ActivityEmptyState(filter: $filter, description: "Dashboard, photo, and link sends will appear here.")
                    }
                    ForEach(queuedImages) { request in
                        queuedImageCard(request)
                    }
                    ForEach(queuedLinks) { request in
                        queuedLinkCard(request)
                    }
                    ForEach(timeline.jobs) { job in
                        activityCard(job)
                    }
                    ForEach(timeline.history) { item in
                        historyCard(item)
                    }
                    if model.historyNextBeforeID != nil {
                        Button {
                            Task { await model.loadMoreHistory() }
                        } label: {
                            if model.isLoadingMoreHistory {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                            } else {
                                Label(
                                    "Load Older Activity",
                                    systemImage: "clock.badge.plus"
                                )
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(model.isLoadingMoreHistory)
                        .accessibilityIdentifier("activity-load-older")
                    }
                }
                .frame(maxWidth: 820)
                .padding(16)
                .frame(maxWidth: .infinity)
                .id("activity-top")
            }
            .task(id: request?.id) {
                guard let request else { return }
                filter = .all
                let entry = timeline.entry(for: request.jobID, in: model.jobs)
                if let entry { expandedEntries.insert(entry) }
                await Task.yield()
                guard !Task.isCancelled, presentation.sendSubmission.activityRequest?.id == request.id else { return }
                if let entry {
                    scroll.scrollTo(entry, anchor: .top)
                } else {
                    scroll.scrollTo("activity-top", anchor: .top)
                }
                presentation.sendSubmission.activityRequest = nil
            }
        }
        .refreshable {
            model.startActivityRefresh()
        }
        .task(id: shouldAutoRefresh) {
            guard shouldAutoRefresh else { return }

            await model.refreshActivity(
                showErrors: false,
                saveSnapshot: false
            )
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(15))
                } catch {
                    return
                }
                await model.refreshActivity(
                    showErrors: false,
                    saveSnapshot: false
                )
            }
        }
        .toolbar {
            TesseraeRootToolbar {
                ActivityFilterMenu(filter: $filter)
            }
        }
        .tesseraeScreenBackground()
    }

    private func queuedLinkCard(_ request: SharedLinkRequest) -> some View {
        let busy = model.activeQueuedLinkRequestIDs.contains(request.id)
        return activityRow(
            id: request.id,
            section: .queuedLink,
            title: request.url.host() ?? request.url.absoluteString,
            targets: model.displayNames(for: request.deviceIDs),
            createdAt: request.createdAt,
            status: ActivityStatusPresentation(queuedLink: request, isActive: busy),
            dataError: model.activityIssues.links[request.id]
        ) {
            cardPreview(
                image: nil,
                panel: previewPanel(for: request.deviceIDs),
                fit: request.fit,
                placeholderSystemName: artworkSymbol(request.jobKind),
                accessibilityLabel: "Queued link preview placeholder",
                accessibilityIdentifier: "queued-link-preview-\(request.id)"
            )
        } details: { metadata in
            queueActions(
                entry: .init(section: .queuedLink, id: request.id),
                isBusy: busy,
                retry: { await model.retryQueuedLink(request) },
                discard: { await model.discardQueuedLink(request) }
            )
            VStack(alignment: .leading, spacing: 4) {
                sourceDetails(fallbackTitle(request.jobKind), fit: request.fit)
                metadata
            }
        }
    }

    private func queuedImageCard(_ request: SharedImageRequest) -> some View {
        let thumbnail = model.queuedImagePreviewData[request.id].flatMap {
            ActivityPhotoCache.shared.image(for: "queued-\(request.id)", data: $0)
        }
        let busy = model.activeQueuedImageRequestIDs.contains(request.id)
        return activityRow(
            id: request.id,
            section: .queuedImage,
            title: String(localized: "Photo"),
            targets: model.displayNames(for: request.deviceIDs),
            createdAt: request.createdAt,
            status: ActivityStatusPresentation(queuedImage: request, isActive: busy),
            dataError: model.activityIssues.images[request.id]
        ) {
            cardPreview(
                image: thumbnail,
                panel: previewPanel(for: request.deviceIDs),
                fit: request.fit,
                placeholderSystemName: "photo.badge.clock",
                accessibilityLabel: thumbnail == nil
                    ? "Queued photo preview placeholder"
                    : "Queued photo preview",
                accessibilityIdentifier: "queued-image-preview-\(request.id)"
            )
        } details: { metadata in
            queueActions(
                entry: .init(section: .queuedImage, id: request.id),
                isBusy: busy,
                retry: { await model.retryQueuedImage(request) },
                discard: { await model.discardQueuedImage(request) }
            )
            VStack(alignment: .leading, spacing: 4) {
                sourceDetails(String(localized: "File"), fit: request.fit)
                metadata
            }
            if let thumbnail {
                expandedPhoto(thumbnail)
            }
        }
        .task(id: request.id) {
            await model.loadQueuedImagePreview(request)
        }
    }

    private func queueActions(
        entry: ActivityTimeline.Entry,
        isBusy: Bool,
        retry: @escaping @MainActor () async -> Void,
        discard: @escaping @MainActor () async -> Void
    ) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            ActivityRepeatButton(
                title: isBusy ? "Retrying…" : "Retry",
                accessibilityTitle: isBusy ? Text("Retrying…") : Text("Retry"),
                isWorking: isBusy
            ) {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { _ = expandedEntries.remove(entry) }
                Task { await retry() }
            }
            .disabled(isBusy || model.connectionMode != .live)

            Button(role: .destructive) {
                Task { await discard() }
            } label: {
                Label("Discard", systemImage: "trash")
                    .frame(minHeight: 30)
            }
            .buttonStyle(.bordered)
            .disabled(isBusy)
        }
        .font(.subheadline.weight(.semibold))
    }

    private func activityCard(_ job: PushJob) -> some View {
        let thumbnail = model.activityThumbnailData[job.id].flatMap {
            ActivityPhotoCache.shared.image(
                for: "\(model.activeStorageID ?? "unknown")-\(job.id)",
                data: $0
            )
        }
        return activityRow(
            id: job.id,
            section: .job,
            title: job.label ?? fallbackTitle(job.kind),
            targets: model.displayNames(for: job.targetDeviceIDs),
            createdAt: job.createdAt,
            status: ActivityStatusPresentation(job: job)
        ) {
            cardPreview(
                image: thumbnail,
                panel: previewPanel(for: job.targetDeviceIDs),
                fit: nil,
                placeholderSystemName: artworkSymbol(job.kind),
                accessibilityLabel: thumbnail == nil
                    ? "Activity preview placeholder"
                    : "Sent photo preview",
                accessibilityIdentifier: "activity-preview-\(job.id)"
            )
        } details: { metadata in
            metadata
            if let thumbnail {
                expandedPhoto(thumbnail)
            } else if let label = job.label, label != fallbackTitle(job.kind) {
                sourceDetails(fallbackTitle(job.kind))
            }
        }
    }

    private func historyCard(_ item: HistoryItem) -> some View {
        let preview = model.historyPreviews[item.id]?.data.flatMap {
            ActivityPhotoCache.shared.image(
                for: "\(model.activeStorageID ?? "unknown")-history-\(item.id)",
                data: $0
            )
        }
        let isResending = model.activeOperationIDs.contains("history-\(item.id)")
        let canResend = model.supportsHistory && item.resendable
        return activityRow(
            id: item.id,
            section: .history,
            title: item.label,
            targets: model.displayNames(for: item),
            createdAt: item.createdAt,
            status: ActivityStatusPresentation(history: item)
        ) {
            cardPreview(
                image: preview,
                panel: previewPanel(for: item),
                fit: nil,
                placeholderSystemName: item.fit == nil ? "rectangle.grid.2x2" : "photo",
                accessibilityLabel: preview == nil
                    ? "Sent composition preview placeholder"
                    : "Sent composition preview",
                accessibilityIdentifier: "history-preview-\(item.id)"
            )
        } details: { metadata in
            let source = item.source.replacingOccurrences(of: "_", with: " ").capitalized
            let info = VStack(alignment: .leading, spacing: 4) {
                sourceDetails(source, fit: item.fit)
                metadata
            }
            ViewThatFits(in: .horizontal) {
                HStack {
                    info.fixedSize()
                    Spacer(minLength: 12)
                    if canResend { resendButton(item, isBusy: isResending) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    info
                    if canResend { resendButton(item, isBusy: isResending) }
                }
            }
            if let preview {
                expandedPhoto(preview)
                if let fit = item.fit {
                    Text("Source composition · \(fit.displayName) was applied per display")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task(id: model.previewGeneration) {
            await model.loadHistoryPreview(item)
        }
    }

    private func resendButton(_ item: HistoryItem, isBusy: Bool) -> some View {
        ActivityRepeatButton(
            title: "Resend",
            accessibilityTitle: isBusy ? Text("Resending…") : Text("Resend"),
            isWorking: isBusy
        ) {
            Task { await model.resend(item) }
        }
        .accessibilityIdentifier("history-resend-\(item.id)")
    }

    private func sourceDetails(_ source: String, fit: ImageFitMode? = nil) -> some View {
        Text([source, fit?.displayName].compactMap { $0 }.joined(separator: " · "))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func activityRow<Artwork: View, Details: View>(
        id: String,
        section: ActivityTimeline.Entry.Section,
        title: String,
        targets: String,
        createdAt: Date,
        status: ActivityStatusPresentation,
        dataError: String? = nil,
        @ViewBuilder artwork: () -> Artwork,
        @ViewBuilder details: @escaping (ActivityDetailMetadata) -> Details
    ) -> some View {
        let entry = ActivityTimeline.Entry(section: section, id: id)
        let identifier = section == .job ? "activity-photo-card-\(id)" : "\(section.rawValue)-card-\(id)"
        return ActivityDisclosureCard(
            summary: ActivitySummary(
                title: title, targets: targets, createdAt: createdAt,
                status: status.label, compactStatus: status.compactLabel,
                symbol: status.symbol, color: status.color,
                statusIdentifier: "\(section.rawValue)-status-\(id)",
                summaryIdentifier: "\(section.rawValue)-summary-\(id)"
            ),
            identifier: identifier, dataError: dataError, isExpanded: expandedEntries.contains(entry),
            kind: section == .job ? .preview : .actions,
            onToggle: { expandedEntries.formSymmetricDifference([entry]) }
        ) {
            artwork()
        } details: { metadata in
            if let explanation = status.explanation {
                Text(explanation)
                    .font(.footnote)
                    .foregroundStyle(status.needsAttention ? TesseraeTheme.danger : .secondary)
            }
            details(metadata)
        }
        .id(entry)
    }

    private func cardPreview(
        image: UIImage?,
        panel: PanelProfile?,
        fit: ImageFitMode?,
        placeholderSystemName: String,
        accessibilityLabel: LocalizedStringKey,
        accessibilityIdentifier: String
    ) -> some View {
        let size = previewSize(for: panel)
        return ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.055))
            if let image {
                previewImage(image, panel: panel, fit: fit, size: size)
            } else {
                Image(systemName: placeholderSystemName)
                    .font(.title3)
                    .foregroundStyle(TesseraeTheme.accent)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityLabel))
        .accessibilityValue(
            panel.map {
                Text("\($0.width) by \($0.height)")
            } ?? Text("")
        )
        .accessibilityIdentifier(accessibilityIdentifier)
        .frame(width: previewCanvasSize.width, height: previewCanvasSize.height)
    }

    @ViewBuilder
    private func previewImage(
        _ image: UIImage,
        panel: PanelProfile?,
        fit: ImageFitMode?,
        size: CGSize
    ) -> some View {
        if let panel, let fit {
            ZStack(alignment: .topLeading) {
                Color.white

                if fit == .blur {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.none)
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .blur(
                            radius: max(
                                2,
                                min(size.width, size.height) / 16
                            )
                        )
                        .clipped()
                }

                let sourceWidth = image.size.width * image.scale
                let sourceHeight = image.size.height * image.scale
                let rect = fit.previewRect(
                    sourceWidth: sourceWidth,
                    sourceHeight: sourceHeight,
                    canvasWidth: size.width,
                    canvasHeight: size.height,
                    targetPixelWidth: Double(panel.width),
                    targetPixelHeight: Double(panel.height)
                )

                Image(uiImage: image)
                    .resizable()
                    .interpolation(.none)
                    .frame(
                        width: max(0, rect.width),
                        height: max(0, rect.height)
                    )
                    .offset(x: rect.x, y: rect.y)
            }
            .frame(
                width: size.width,
                height: size.height,
                alignment: .topLeading
            )
            .clipped()
        } else {
            Image(uiImage: image)
                .resizable()
                .interpolation(.none)
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
        }
    }

    private func previewSize(for panel: PanelProfile?) -> CGSize {
        guard let panel else {
            return previewCanvasSize
        }

        let size = panel.fittedPreviewSize(
            maxWidth: previewCanvasSize.width,
            maxHeight: previewCanvasSize.height
        )
        return CGSize(width: size.width, height: size.height)
    }

    private func previewPanel(
        for deviceIDs: [String]
    ) -> PanelProfile? {
        deviceIDs.lazy.compactMap { id in
            model.displays.first(where: { $0.id == id })?.panel
        }.first
    }

    private func previewPanel(
        for item: HistoryItem
    ) -> PanelProfile? {
        if let panel = previewPanel(for: item.deviceIDs) {
            return panel
        }

        guard item.deviceIDs.isEmpty, item.source == "button" else {
            return nil
        }

        let matchingDisplays = model.displays.filter {
            $0.name.compare(
                item.label,
                options: [.caseInsensitive, .diacriticInsensitive]
            ) == .orderedSame
        }
        guard matchingDisplays.count == 1 else {
            return nil
        }
        return matchingDisplays[0].panel
    }

    private func expandedPhoto(_ thumbnail: UIImage) -> some View {
        ActivityExpandedPhoto(image: thumbnail)
            .accessibilityIdentifier("activity-photo-expanded")
            .accessibilityLabel("Expanded sent photo preview")
    }

    private func fallbackTitle(_ kind: PushJobKind) -> String {
        switch kind {
        case .imagePush:
            String(localized: "Photo")
        case .imageURLPush:
            String(localized: "Image URL")
        case .webpagePush:
            String(localized: "Webpage")
        case .dashboardPush:
            String(localized: "Dashboard")
        case .historyResend:
            String(localized: "Resent item")
        case .lineupAction:
            String(localized: "Lineup")
        }
    }

    private func artworkSymbol(_ kind: PushJobKind) -> String {
        switch kind {
        case .imagePush:
            "photo"
        case .imageURLPush:
            "photo.badge.arrow.down"
        case .webpagePush:
            "safari"
        case .dashboardPush:
            "rectangle.grid.2x2"
        case .historyResend:
            "arrow.clockwise"
        case .lineupAction:
            "rectangle.3.group"
        }
    }
}

private extension ActivityStatusPresentation {
    var color: Color {
        if needsAttention && kind != .waiting { return TesseraeTheme.danger }
        return switch kind {
        case .waiting, .retrying, .queued, .sending, .busy, .paused: TesseraeTheme.info
        case .quiet, .adjusted, .fallback: .indigo
        case .ready, .partlyReady, .actionSent, .webhookSent,
             .homeAssistantSent, .refreshRequested, .unchanged, .passed:
            TesseraeTheme.success
        default: .secondary
        }
    }
}

@MainActor
final class ActivityPhotoCache {
    static let shared = ActivityPhotoCache()

    private let images = NSCache<NSString, UIImage>()

    private init() {
        images.countLimit = 100
    }

    func image(for key: String, data: Data) -> UIImage? {
        let cacheKey = key as NSString
        if let cached = images.object(forKey: cacheKey) {
            return cached
        }

        guard
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            let cgImage = CGImageSourceCreateThumbnailAtIndex(
                source,
                0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 800,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true,
                ] as CFDictionary
            )
        else {
            return nil
        }

        let image = UIImage(cgImage: cgImage)
        images.setObject(image, forKey: cacheKey)
        return image
    }

    func remove(key: String) {
        images.removeObject(forKey: key as NSString)
    }

    func removeAll() {
        images.removeAllObjects()
    }
}
