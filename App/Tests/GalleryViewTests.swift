import Foundation
import TesseraeKit
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import Tesserae_Companion

@MainActor
final class GalleryViewTests: XCTestCase {
    func testOutgoingGridCellCannotReclaimTheReplacementThumbnail() {
        let grid = PreviewTransition()
        let square = PreviewTransition.Anchor()
        let aspect = PreviewTransition.Anchor()
        square.bind(to: grid, id: "photo")
        aspect.bind(to: grid, id: "photo")
        square.bind(to: grid, id: "photo")
        square.unregister()
        XCTAssertTrue(grid.source(for: "photo") === aspect)

        aspect.bind(to: grid, id: "next")
        XCTAssertNil(grid.source(for: "photo"))
        XCTAssertTrue(grid.source(for: "next") === aspect)
        aspect.unregister()
        XCTAssertNil(grid.source(for: "next"))
    }

    func testTransitionUsesArtworkBoundsAndPreservesGridCropping() {
        let landscape = CGSize(width: 800, height: 480)
        let portraitPanel = CGRect(x: 100, y: 150, width: 200, height: 260)
        XCTAssertEqual(PreviewTransition.imageRect(landscape, in: portraitPanel, fill: false),
                       CGRect(x: 100, y: 220, width: 200, height: 120))
        let square = CGRect(x: 120, y: 44, width: 120, height: 120)
        XCTAssertEqual(PreviewTransition.imageRect(landscape, in: square, fill: true), square)
        XCTAssertEqual(PreviewTransition.imageRect(.zero, in: square, fill: false), .zero)
        XCTAssertEqual(PreviewTransition.imageRect(landscape, in: .zero, fill: true), .zero)
    }

    func testFullScreenPhotoLandsOnTheVisiblePreviewInWindowCoordinates() throws {
        let window = CGRect(x: 40, y: 20, width: 400, height: 800)
        let preview = CGRect(x: 56, y: 150, width: 368, height: 184)
        let image = CGSize(width: 800, height: 400)
        let placement = try XCTUnwrap(GalleryPhotoPlacement(imageSize: image, preview: preview, viewport: window))
        XCTAssertEqual(placement.scale, 0.92, accuracy: 0.001)
        XCTAssertEqual(placement.offset, CGSize(width: 0, height: -178))
        XCTAssertEqual(placement.cornerRadius * placement.scale, 16, accuracy: 0.001)
        XCTAssertNil(GalleryPhotoPlacement(imageSize: image, preview: nil, viewport: window))
        XCTAssertNil(GalleryPhotoPlacement(imageSize: image, preview: preview.offsetBy(dx: 400, dy: 0), viewport: window))
        XCTAssertNil(GalleryPhotoPlacement(imageSize: .zero, preview: preview, viewport: window))
    }

    func testPortraitPhotoUsesFittedBoundsWhenReturningInLandscape() throws {
        let placement = try XCTUnwrap(GalleryPhotoPlacement(
            imageSize: CGSize(width: 400, height: 800),
            preview: CGRect(x: 100, y: 50, width: 600, height: 240),
            viewport: CGRect(x: 0, y: 0, width: 800, height: 400)
        ))
        XCTAssertEqual(placement.scale, 0.6, accuracy: 0.001)
        XCTAssertEqual(placement.offset, CGSize(width: 0, height: -30))
        XCTAssertEqual(placement.cornerRadius, 0)
    }

    func testTransitionOnlyRoundsArtworkThatReachesThePanelCorners() {
        let panel = CGRect(x: 18, y: 110, width: 195, height: 260)
        let landscape = PreviewTransition.ArtworkFrame(
            size: CGSize(width: 800, height: 480), bounds: panel, fill: false, radius: 9
        )
        XCTAssertEqual(landscape.radius, 0)
        XCTAssertEqual(landscape.rect, CGRect(x: 18, y: 181.5, width: 195, height: 117))
        let photo = PreviewTransition.ArtworkFrame(
            size: CGSize(width: 1200, height: 1600), bounds: panel, fill: false, radius: 16
        )
        XCTAssertEqual(photo.radius, 16)
        XCTAssertEqual(photo.rect, panel)
    }

    func testTransitionSkipsScrolledOrMissingEndpoints() {
        let page = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let rect = CGRect(x: 10, y: 140, width: 100, height: 180)
        XCTAssertTrue(PreviewTransition.isVisible(rect, in: page))
        XCTAssertFalse(PreviewTransition.isVisible(rect.offsetBy(dx: 400, dy: 0), in: page))
        XCTAssertFalse(PreviewTransition.isVisible(rect.offsetBy(dx: 0, dy: -300), in: page))
        XCTAssertFalse(PreviewTransition.isVisible(.zero, in: page))
    }

    func testDisplayTransitionsRequireAnImageInACompactWindow() throws {
        let data = try preview().data
        XCTAssertEqual(DisplaySelection(id: "desk", sizeClass: .compact, preview: data).previewSourceID, "desk")
        XCTAssertNil(DisplaySelection(id: "desk", sizeClass: .regular, preview: data).previewSourceID)
        XCTAssertNil(DisplaySelection(id: "desk", sizeClass: .compact, preview: nil).previewSourceID)
        XCTAssertNil(DisplaySelection(id: "desk", sizeClass: .compact, preview: Data()).previewSourceID)
    }

    func testPhotoTransitionFollowsTheVisiblePageWithoutChangingTheRoute() throws {
        let first = image(id: "first", width: 640, height: 480)
        let second = image(id: "second", width: 640, height: 480)
        let offscreen = image(id: "offscreen", width: 640, height: 480)
        let ready = PreviewImageState(data: try preview().data, eTag: nil, phase: .ready)
        let route = GalleryPhotoRoute(
            opening: first,
            visibleThumbnails: [second.id: second.thumbnailURL],
            thumbnailStates: [
                first.thumbnailURL: ready,
                second.thumbnailURL: ready,
                offscreen.thumbnailURL: ready,
            ]
        )

        XCTAssertEqual(route.sourceID(for: first), first.id)
        XCTAssertEqual(route.sourceID(for: second), second.id)
        XCTAssertNil(route.sourceID(for: offscreen))
        XCTAssertNil(route.sourceID(for: nil))
        XCTAssertEqual(route.initialImageID, first.id)
    }

    func testPhotoTransitionSkipsMissingThumbnails() {
        let photo = image(id: "loading", width: 640, height: 480)
        let route = GalleryPhotoRoute(
            opening: photo,
            visibleThumbnails: [photo.id: photo.thumbnailURL],
            thumbnailStates: [photo.thumbnailURL: .idle]
        )
        XCTAssertNil(route.sourceID(for: photo))
    }

    func testImmersivePreviewUsesThumbnailPathWhenOriginalIsUnavailable() throws {
        let original = image(id: "photo-1", width: 50, height: 30)
        let thumbnail = try preview()
        let displayed = try XCTUnwrap(galleryImmersivePreview(
            for: original,
            previewsByImageID: [:],
            thumbnailsByPath: [original.thumbnailURL: thumbnail.data]
        ))
        XCTAssertEqual(displayed.size, thumbnail.image.size)

        let fullResolution = UIImage(cgImage: try XCTUnwrap(thumbnail.image.cgImage), scale: 2, orientation: .up)
        XCTAssertTrue(galleryImmersivePreview(
            for: original,
            previewsByImageID: [original.id: fullResolution],
            thumbnailsByPath: [original.thumbnailURL: thumbnail.data]
        ) === fullResolution)
    }

    func testPreviewCacheDropsDistantPagesWhileKeepingOriginalDataForSend() throws {
        let original = try preview()
        var cache = GalleryPreviewCache(memoryBudget: original.estimatedMemoryCost * 10)
        let ids = (0..<20).map(String.init)
        for id in ids {
            cache.insert(original, for: id, selectedImageID: id, orderedImageIDs: ids)
            XCTAssertLessThanOrEqual(cache.previews.count, 3)
            XCTAssertEqual(cache[id]?.data, original.data)
        }
        XCTAssertEqual(Set(cache.previews.keys), ["18", "19"])
        cache.retainWindow(selectedImageID: "0", orderedImageIDs: ids)
        XCTAssertTrue(cache.previews.isEmpty)
    }

    func testPreviewCacheEnforcesByteBudgetAndPrioritizesCurrentPage() throws {
        let original = try preview()
        let ids = ["previous", "current", "next"]
        var cache = GalleryPreviewCache(memoryBudget: original.estimatedMemoryCost * 2)
        for id in ids {
            cache.insert(original, for: id, selectedImageID: "current", orderedImageIDs: ids)
        }
        XCTAssertEqual(Set(cache.previews.keys), ["current", "next"])
        XCTAssertLessThanOrEqual(cache.estimatedMemoryCost, cache.memoryBudget)

        cache.retainWindow(selectedImageID: "missing", orderedImageIDs: ids)
        XCTAssertTrue(cache.previews.isEmpty)
    }

    func testOversizedCurrentPreviewIsRetainedAloneWithoutReducingResolution() throws {
        let original = try preview()
        let ids = ["current", "next"]
        var cache = GalleryPreviewCache(memoryBudget: original.estimatedMemoryCost - 1)
        cache.insert(original, for: "current", selectedImageID: "current", orderedImageIDs: ids)
        cache.insert(original, for: "next", selectedImageID: "current", orderedImageIDs: ids)
        XCTAssertEqual(Set(cache.previews.keys), ["current"])
        XCTAssertEqual(cache["current"]?.data, original.data)
        XCTAssertTrue(cache["current"]?.image === original.image)
    }

    func testUploadCountsTreatFailuresAsFinishedWithoutCallingThemUploaded() {
        let counts = galleryUploadCounts(
            statuses: [
                .uploaded,
                .failed("Network unavailable"),
                .uploading,
                .pending,
            ]
        )

        XCTAssertEqual(
            counts,
            GalleryUploadCounts(
                total: 4,
                finished: 2,
                uploaded: 1,
                failed: 1
            )
        )
        XCTAssertTrue(counts.isWorking)
    }

    func testUploadCoordinatorRunsQueueWithoutAProgressSheet() async throws {
        let model = makeGalleryModel()
        await model.connectDemo()
        await model.refreshGallery()
        await model.refreshGalleryFolder(id: "folder_family")
        let folder = try XCTUnwrap(
            model.galleryFolders.first { $0.id == "folder_family" }
        )
        let initialImageCount = try XCTUnwrap(
            model.galleryFolderDetails[folder.id]?.images.count
        )
        let coordinator = GalleryUploadCoordinator(
            successVisibilityDuration: .seconds(60)
        )
        let sources = (0 ..< 2).map { index in
            GalleryUploadSource(supportedContentTypes: [.jpeg]) {
                Data("queued-photo-\(index)".utf8)
            }
        }

        coordinator.enqueue(folder: folder, sources: sources, using: model)

        XCTAssertTrue(coordinator.hasUploads)
        XCTAssertTrue(coordinator.isWorking)
        await coordinator.waitUntilIdle()
        XCTAssertEqual(coordinator.counts.uploaded, 2)
        XCTAssertEqual(coordinator.counts.failed, 0)
        XCTAssertFalse(coordinator.isWorking)
        XCTAssertEqual(
            model.galleryFolderDetails[folder.id]?.images.count,
            initialImageCount + 2
        )
        coordinator.cancelAndClear()
    }

    func testPinchPreservesTheTouchedPointAcrossDensitySteps() throws {
        let images = (0..<50).map { image(id: String($0), width: 200, height: 200) }
        for mode in GalleryGridMode.allCases {
            let focus = try XCTUnwrap(GalleryPinchFocus(
                location: CGPoint(x: 201, y: 324.2),
                frame: CGRect(x: 0, y: -200, width: 402, height: 806),
                scrollY: 200, images: images, mode: mode, columns: 5
            ))
            XCTAssertEqual(focus.id, "32")
            XCTAssertEqual(focus.fraction, 0.5, accuracy: 0.001)
            XCTAssertEqual(try XCTUnwrap(focus.offset(in: images, columns: 3)), 1088.8, accuracy: 0.01)
            XCTAssertEqual(try XCTUnwrap(focus.offset(in: images, columns: 5)), 200, accuracy: 0.01)
            XCTAssertNil(focus.offset(in: images.filter { $0.id != focus.id }, columns: 3))
        }
    }

    func testAspectPinchUsesVariableRowHeightsAndIgnoresTheAlbumHeader() throws {
        let images = [image(id: "wide", width: 400, height: 100),
                      image(id: "tall", width: 100, height: 200),
                      image(id: "square", width: 100, height: 100)]
        let frame = CGRect(x: 0, y: 100, width: 400, height: 236)
        func focus(_ point: CGPoint) -> GalleryPinchFocus? {
            GalleryPinchFocus(location: point, frame: frame, scrollY: 60,
                              images: images, mode: .aspectRatio, columns: 3)
        }
        XCTAssertNil(focus(CGPoint(x: 200, y: 80)))
        let selected = try XCTUnwrap(focus(CGPoint(x: 104, y: 235)))
        XCTAssertEqual(selected.id, "square")
        XCTAssertEqual(selected.fraction, 0.25, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(selected.offset(in: images, columns: 3)), 60, accuracy: 0.01)
        // At four columns the wide and tall images share the first row.
        let firstHeight = CGFloat(398) / 4.5
        let newOffset = 60 + firstHeight - 100 + (98.5 - 132) * 0.25
        XCTAssertEqual(try XCTUnwrap(selected.offset(in: images, columns: 4)), newOffset, accuracy: 0.01)
    }

    func testPinchMagnificationAdjustsAndClampsGridDensity() {
        XCTAssertEqual(
            galleryGridColumnCount(startingAt: 4, magnification: 2),
            2
        )
        XCTAssertEqual(
            galleryGridColumnCount(startingAt: 4, magnification: 0.5),
            8
        )
        XCTAssertEqual(
            galleryGridColumnCount(startingAt: 2, magnification: 4),
            2
        )
        XCTAssertEqual(
            galleryGridColumnCount(startingAt: 8, magnification: 0.1),
            8
        )
    }

    func testFullScreenPhotoFollowsShortDragsAndResistsLeavingTheViewport() {
        XCTAssertEqual(galleryPhotoDragOffset(distance: -10, height: 800), 0)
        XCTAssertEqual(galleryPhotoDragOffset(distance: 60, height: 800), 60)
        XCTAssertEqual(galleryPhotoDragOffset(distance: 120, height: 800), 120)
        let longPull = galleryPhotoDragOffset(distance: 400, height: 800)
        XCTAssertGreaterThan(longPull, 120)
        XCTAssertLessThan(longPull, 240)
        XCTAssertLessThan(galleryPhotoDragOffset(distance: 400, height: 360), 180)
    }

    func testImmersiveDismissRequiresDownwardThresholdAtRestingZoom() {
        XCTAssertTrue(
            galleryShouldDismissImmersivePhoto(
                dragOffset: 121,
                predictedEndOffset: 121,
                zoomScale: 1
            )
        )
        XCTAssertTrue(
            galleryShouldDismissImmersivePhoto(
                dragOffset: 80,
                predictedEndOffset: 241,
                zoomScale: 1
            )
        )
        XCTAssertFalse(
            galleryShouldDismissImmersivePhoto(
                dragOffset: 200,
                predictedEndOffset: 300,
                zoomScale: 2
            )
        )
        XCTAssertFalse(
            galleryShouldDismissImmersivePhoto(
                dragOffset: 80,
                predictedEndOffset: 200,
                zoomScale: 1
            )
        )
    }

    func testAspectRowsPreserveEveryImageAndReportedRatio() {
        let images = [
            image(id: "portrait", width: 900, height: 1_200),
            image(id: "landscape", width: 1_600, height: 900),
            image(id: "square", width: 1_000, height: 1_000),
            image(id: "wide", width: 2_000, height: 800),
        ]

        let rows = galleryAspectRows(
            images: images,
            availableWidth: 390,
            preferredColumns: 3,
            spacing: 2
        )

        XCTAssertEqual(rows.flatMap(\.items).map(\.id), images.map(\.id))
        for row in rows {
            let occupiedWidth = row.items.reduce(0) { $0 + $1.width }
                + CGFloat(max(row.items.count - 1, 0)) * 2
            XCTAssertLessThanOrEqual(occupiedWidth, 390.01)
            XCTAssertGreaterThan(row.height, 0)
            for item in row.items {
                let expected = CGFloat(item.image.width) / CGFloat(item.image.height)
                XCTAssertEqual(item.width / row.height, expected, accuracy: 0.001)
            }
        }
    }

    func testOfflineAlbumDraftUsesFolderPhotosAndBuildsPlaybackRequest() {
        var draft = OfflineAlbumEditorDraft(
            folderName: "Family",
            imageIDs: ["one", "two"]
        )

        XCTAssertEqual(draft.name, "Family")
        XCTAssertEqual(draft.order, ["one", "two"])
        XCTAssertEqual(draft.fit, .fill)
        XCTAssertEqual(draft.validationMessage, "Choose at least one display.")

        draft.deviceIDs = ["e1004-desk"]
        draft.playbackMode = .shuffle
        draft.intervalSeconds = 3_600
        draft.repeatMode = .reshuffle

        XCTAssertNil(draft.validationMessage)
        XCTAssertEqual(draft.albumDraft.deviceIDs, ["e1004-desk"])
        XCTAssertEqual(draft.albumDraft.playback.mode, .shuffle)
        XCTAssertEqual(draft.albumDraft.playback.intervalSeconds, 3_600)
        XCTAssertEqual(draft.albumDraft.playback.repeatMode, .reshuffle)
    }

    func testOfflineAlbumTargetSelectionOnlyRejectsUnsupportedSupport() {
        XCTAssertTrue(offlineAlbumCanSelectTarget(nil))
        XCTAssertTrue(
            offlineAlbumCanSelectTarget(
                DeviceCapabilitySupport(state: .unknown)
            )
        )
        XCTAssertTrue(
            offlineAlbumCanSelectTarget(
                DeviceCapabilitySupport(state: .supported)
            )
        )
        XCTAssertFalse(
            offlineAlbumCanSelectTarget(
                DeviceCapabilitySupport(state: .unsupported)
            )
        )
    }

    func testOfflineAlbumReviewOnlyAppearsForNewOrChangedConfiguration() {
        let baseline = OfflineAlbumEditorDraft(
            folderName: "Family",
            imageIDs: ["one", "two"]
        )

        XCTAssertTrue(
            offlineAlbumShouldShowReview(
                isExistingAlbum: false,
                draft: baseline,
                baseline: baseline
            )
        )
        XCTAssertFalse(
            offlineAlbumShouldShowReview(
                isExistingAlbum: true,
                draft: baseline,
                baseline: baseline
            )
        )

        var changed = baseline
        changed.fit = .fit
        XCTAssertTrue(
            offlineAlbumShouldShowReview(
                isExistingAlbum: true,
                draft: changed,
                baseline: baseline
            )
        )

        changed.fit = baseline.fit
        XCTAssertFalse(
            offlineAlbumShouldShowReview(
                isExistingAlbum: true,
                draft: changed,
                baseline: baseline
            )
        )
    }

    func testOfflineAlbumPhotoOrderNormalizesAndAppendsFolderPhotos() {
        let folderOrder = ["one", "two", "three", "four"]

        XCTAssertEqual(
            offlineAlbumNormalizedExplicitOrder(
                ["three", "missing", "three", "one"],
                folderOrder: folderOrder
            ),
            ["three", "one"]
        )
        XCTAssertEqual(
            offlineAlbumResolvedPhotoOrder(
                explicitOrder: ["three", "one"],
                folderOrder: folderOrder
            ),
            ["three", "one", "two", "four"]
        )
        XCTAssertEqual(
            offlineAlbumResolvedPhotoOrder(
                explicitOrder: [],
                folderOrder: folderOrder
            ),
            folderOrder
        )
    }

    func testOfflineAlbumMockBackedPreflightSaveAndDelete() async throws {
        let model = makeGalleryModel()
        await model.connectDemo()
        await model.refreshGalleryFolder(id: "folder_family")
        let images = try XCTUnwrap(
            model.galleryFolderDetails["folder_family"]?.images
        )
        var editor = OfflineAlbumEditorDraft(
            folderName: "Family",
            imageIDs: images.map(\.id)
        )
        editor.deviceIDs = ["e1004-desk"]

        let preflight = try await model.preflightOfflineAlbum(
            folderID: "folder_family",
            draft: editor.albumDraft
        )

        XCTAssertEqual(preflight.targets.count, 1)
        XCTAssertEqual(preflight.targets.first?.support.state, .supported)
        XCTAssertEqual(preflight.targets.first?.plan?.totalFrames, images.count)

        let saved = try await model.saveOfflineAlbum(
            folderID: "folder_family",
            draft: editor.albumDraft,
            replaceConflicts: false
        )
        XCTAssertEqual(saved.album.name, "Family")
        XCTAssertEqual(
            model.offlineAlbumsByFolderID["folder_family"]?.album.id,
            saved.album.id
        )
        let firstETag = try XCTUnwrap(
            model.offlineAlbumETagsByFolderID["folder_family"]
        )

        editor.name = "Family Updated"
        let updated = try await model.saveOfflineAlbum(
            folderID: "folder_family",
            draft: editor.albumDraft,
            replaceConflicts: false
        )
        XCTAssertEqual(updated.album.name, "Family Updated")
        XCTAssertNotEqual(
            model.offlineAlbumETagsByFolderID["folder_family"],
            firstETag
        )

        try await model.deleteOfflineAlbum(folderID: "folder_family")
        XCTAssertNil(model.offlineAlbumsByFolderID["folder_family"])
        XCTAssertNil(model.offlineAlbumETagsByFolderID["folder_family"])
    }

    func testOfflineAlbumStatusAllowsStateOnlyFirmwareObservation() {
        let target = OfflineAlbumTarget(
            deviceID: "legacy-display",
            support: DeviceCapabilitySupport(state: .supported),
            observed: OfflineAlbumObservation(
                state: .syncing,
                observedAt: Date(timeIntervalSince1970: 0)
            )
        )

        XCTAssertEqual(offlineAlbumTargetStatus(target), "Syncing")
    }

    func testOfflineAlbumPermissionComesFromCurrentSessionAuthorization() async {
        let grantedModel = makeGalleryModel()
        await grantedModel.connectDemo()
        await grantedModel.refreshGallery()
        XCTAssertEqual(grantedModel.offlineAlbumAuthoringPermission, .granted)

        let deniedClient = MockTesseraeClient(
            latency: .milliseconds(0),
            offlineAlbumAuthoringGranted: false
        )
        let deniedModel = makeGalleryModel(client: deniedClient)
        await deniedModel.connectDemo()
        await deniedModel.refreshGallery()
        XCTAssertEqual(deniedModel.offlineAlbumAuthoringPermission, .denied)
        XCTAssertNotNil(deniedModel.activeInstance)
    }

    func testSendPayloadTrustsReturnedMIMETypeInsteadOfFilename() throws {
        let data = Data("server-png-rendition".utf8)
        let rendition = image(
            id: "gif-rendition",
            name: "birthday.gif.png",
            contentType: "image/png",
            width: 640,
            height: 480
        )

        let payload = try gallerySendPayload(
            data: data,
            image: rendition,
            supportedContentTypes: ["image/png"]
        )

        XCTAssertEqual(payload, GallerySendPayload(data: data, contentType: "image/png"))
    }

    func testSendPayloadConvertsUnsupportedReturnedTypeToJPEG() throws {
        let png = try XCTUnwrap(
            Data(
                base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAADIAAAAeCAYAAABuUU38AAAAU0lEQVR42u3PMQ3AIBAAQJxUSxc84KgKagcZWGBiadKViiAkn+aGE3Dpffr8gyQisily3NdcMWoOQURERERERERERGR/pJUzBBERERERERGRgJEPNPv5WtxkAPMAAAAASUVORK5CYII="
            )
        )
        let image = image(
            id: "png-only",
            name: "photo.png",
            contentType: "image/png",
            width: 1,
            height: 1
        )

        let payload = try gallerySendPayload(
            data: png,
            image: image,
            supportedContentTypes: ["image/jpeg"]
        )

        XCTAssertEqual(payload.contentType, "image/jpeg")
        XCTAssertEqual(payload.data.prefix(2), Data([0xFF, 0xD8]))
    }

    private func preview() throws -> GalleryLoadedPreview {
        let data = try XCTUnwrap(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAADIAAAAeCAYAAABuUU38AAAAU0lEQVR42u3PMQ3AIBAAQJxUSxc84KgKagcZWGBiadKViiAkn+aGE3Dpffr8gyQisily3NdcMWoOQURERERERERERGR/pJUzBBERERERERGRgJEPNPv5WtxkAPMAAAAASUVORK5CYII="
        ))
        return GalleryLoadedPreview(data: data, image: try XCTUnwrap(UIImage(data: data)))
    }

    private func image(
        id: String,
        name: String = "photo.jpg",
        contentType: String = "image/jpeg",
        width: Int,
        height: Int
    ) -> GalleryImage {
        GalleryImage(
            id: id,
            folderID: "family",
            name: name,
            contentType: contentType,
            bytes: 128,
            width: width,
            height: height,
            eTag: "\"\(id)\"",
            thumbnailURL: "/api/app/v1/gallery/images/\(id)/thumbnail",
            contentURL: "/api/app/v1/gallery/images/\(id)/content"
        )
    }

    private func makeGalleryModel(
        client: MockTesseraeClient = MockTesseraeClient(
            latency: .milliseconds(0)
        )
    ) -> AppModel {
        return AppModel(
            liveClient: client,
            demoClient: client,
            credentials: InMemoryCredentialStore(),
            stateStore: InMemoryCompanionStateStore(),
            sendPreferences: InMemoryCompanionSendPreferencesStore(),
            shareQueue: InMemoryShareQueueStore(),
            linkShareQueue: InMemoryLinkShareQueueStore(),
            activityThumbnails: InMemoryActivityThumbnailStore(),
            discovery: StaticDiscoveryService(results: [])
        )
    }
}
