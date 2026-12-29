import Foundation
import Testing
import TesseraeKit
@testable import Tesserae_Companion

@MainActor
@Suite("Send completion")
struct SendSubmissionTests {
    @Test func bluetoothProgressUsesAcknowledgedBytesAndWaitsForReceipt() {
        let center = TesseraeMessageCenter()
        let preparing = BluetoothPhotoProgress.preparing(chroma: true).message(for: "Kitchen")
        center.post(preparing)
        #expect(preparing.kind == .photoTransfer(.preparing(chroma: true)))
        #expect(preparing.survivesPresentationChange)
        #expect(center.pageMessage == nil)
        #expect(center.sendButtonMessage?.kind == preparing.kind)
        let progress = BluetoothPhotoProgress(acknowledged: 0.659).message(for: "Kitchen")
        center.post(progress)
        #expect(center.currentMessage?.kind == .photoTransfer(.sending(percent: 65)))
        #expect(center.pageMessage == nil)
        #expect(center.sendButtonMessage?.kind.photoProgress?.percent == 65)
        #expect(progress.accessibilityText?.contains("65%") == true)
        #expect(BluetoothPhotoProgress(acknowledged: 60_011 / 60_012) == .sending(percent: 99))
        let waiting = BluetoothPhotoProgress(acknowledged: 1)
        #expect(waiting == .waitingForReceipt)
        center.post(waiting.message(for: "Kitchen"))
        #expect(center.queuedCount == 1)
        #expect(center.currentMessage?.lifetime == .persistent)
        #expect(center.currentMessage?.kind == .photoTransfer(.waitingForReceipt))
        #expect(center.pageMessage == nil)
        #expect(center.sendButtonMessage?.kind.photoProgress?.percent == nil)
        #expect(center.currentMessage?.text.contains("Kitchen") == true)
        #expect(center.currentMessage?.action == nil)
        center.post(TesseraeMessage(id: "send.submission", text: "Received", kind: .success, usesSendButton: true))
        #expect(center.pageMessage == nil)
        #expect(center.sendButtonMessage?.kind == .success)
        center.dismiss(id: "send.submission")
        #expect(center.sendButtonMessage == nil)
    }

    enum Outcome: CaseIterable {
        case success, jobFailure, pollingFailure, offline, expiredJob
    }

    @Test("Only completed sends succeed", arguments: Outcome.allCases, ["groupedPhoto", "photo", "link", "dashboard"])
    func completion(outcome: Outcome, source: String) async throws {
        let fetchError: TesseraeClientError? = switch outcome {
        case .pollingFailure: .server(code: "temporary_error", message: "Polling failed", requestID: nil)
        case .expiredJob: .server(code: "not_found", message: "No job with that id.", requestID: nil)
        case .offline: .transport("Network connection lost")
        default: nil
        }
        let client = MockTesseraeClient(
            latency: .zero,
            jobFetchError: fetchError,
            jobFailure: outcome == .jobFailure ? PushJobFailure(code: "render_failed", message: "Rendering failed") : nil
        )
        let model = await makeModel(client)
        let sent: Bool
        switch source {
        case "dashboard":
            let dashboard = try #require(model.dashboards.first { $0.id == "pantry" })
            let result = await model.push(dashboard, deviceIDs: dashboard.deviceIDs)
            sent = result.isReady
            if outcome == .jobFailure { #expect(result == .retry("Rendering failed")) }
            if outcome == .pollingFailure || outcome == .offline {
                #expect(result == .review("Couldn’t confirm", jobID: model.jobs.first?.id))
            }
        case "groupedPhoto":
            sent = await sendPhoto(model)
        case "photo":
            sent = await model.sendImage(data: photo, fit: .fill,
                deviceIDs: ["e1004-desk"], contentType: "image/jpeg")
        default:
            sent = await model.sendLink(url: try #require(URL(string: "https://example.com/photo")),
                kind: .imageURL, fit: .fill, deviceIDs: ["e1004-desk"]).isReady
        }
        #expect(sent == (outcome == .success))
        #expect(model.activeOperationIDs.isEmpty)
        if outcome == .success || outcome == .offline {
            #expect(model.lastError == nil)
        } else {
            #expect(model.lastError != nil)
        }
        if outcome == .jobFailure { #expect(model.lastError == "Rendering failed") }
        if outcome == .offline { #expect(model.connectionHealth == .offline) }
    }

    @Test("A partially accepted photo batch retries without duplicating accepted jobs")
    func partialBatchRetry() async throws {
        let client = MockTesseraeClient(latency: .zero, imageSendErrors: [
            .server(code: "temporary_error", message: "Try again", requestID: nil)
        ])
        let model = await makeModel(client)
        #expect(await sendPhoto(model) == false)
        #expect(model.jobs.count == 1)
        model.lastError = nil
        #expect(await sendPhoto(model) == true)
        #expect(model.jobs.count == 2)
        #expect(model.jobs.allSatisfy { $0.status == .succeeded })
        #expect(model.lastError == nil)
    }

    @Test("Submission and progress survive closing the composer and reject duplicate starts")
    func submissionSurvivesClosingComposer() async throws {
        let submission = SendSubmissionSession()
        let center = TesseraeMessageCenter()
        let root = UUID()
        let composer = UUID()
        center.activateHost(id: root)
        center.activateHost(id: composer)
        let gate = AsyncStream<Void>.makeStream()
        let task = try #require(submission.start(messageCenter: center, confirmation: "Sent") {
            var iterator = gate.stream.makeAsyncIterator()
            _ = await iterator.next()
            return nil
        })
        #expect(submission.isSubmitting)
        #expect(center.currentMessage?.kind == .progress(fraction: nil))
        #expect(center.sendButtonMessage?.kind == .progress(fraction: nil))
        #expect(center.pageMessage == nil)
        center.deactivateHost(id: composer)
        #expect(center.sendButtonMessage?.accessibilityIdentifier == "send-progress-button")
        #expect(submission.start(messageCenter: center, confirmation: "Duplicate", operation: { nil }) == nil)
        gate.continuation.yield(())
        gate.continuation.finish()
        await task.value
        #expect(!submission.isSubmitting)
        #expect(center.sendButtonMessage?.kind == .success)
        #expect(center.sendButtonMessage?.text == "Sent")
        #expect(center.pageMessage == nil)
    }

    @Test("A failed submission retains its operation for an explicit capsule retry")
    func failureRetriesFromCapsule() async throws {
        let submission = SendSubmissionSession()
        let center = TesseraeMessageCenter()
        let retried = AsyncStream<Void>.makeStream()
        var attempts = 0
        let task = try #require(submission.start(messageCenter: center, confirmation: "Sent") {
            attempts += 1
            if attempts == 1 { return "Try again" }
            retried.continuation.yield(())
            retried.continuation.finish()
            return nil
        })
        await task.value
        #expect(!submission.isSubmitting)
        #expect(center.sendButtonMessage?.kind == .error)
        #expect(center.pageMessage == nil)
        let retry = try #require(center.sendButtonMessage?.action)
        #expect(retry.allowsDismissal)
        retry.perform()
        #expect(submission.isSubmitting)
        for await _ in retried.stream { break }
        #expect(attempts == 2)
        #expect(!submission.isSubmitting)
        #expect(center.currentMessage?.kind == .success)
    }

    @Test("Checking an accepted send navigates to the original job without submitting again")
    func unconfirmedSendOpensActivity() async throws {
        let model = await makeModel(MockTesseraeClient(latency: .zero,
            jobFetchError: .server(code: "temporary_error", message: "Polling failed", requestID: nil)))
        let submission = SendSubmissionSession()
        let center = TesseraeMessageCenter()
        let url = try #require(URL(string: "https://example.com/photo"))
        var attempts = 0
        let task = try #require(submission.submit(messageCenter: center) {
            attempts += 1
            return await model.sendLink(url: url, kind: .imageURL, fit: .fill, deviceIDs: ["e1004-desk"])
        })
        await task.value
        let job = try #require(model.jobs.first)
        #expect(center.pageMessage == nil)
        let action = try #require(center.sendButtonMessage?.action)
        #expect(action.title == "View")
        action.perform()
        #expect(submission.activityRequest?.jobID == job.id)
        #expect(attempts == 1)
        #expect(!submission.isSubmitting)
    }

    @Test("A result action cannot reopen an old connection or replay its write")
    func ignoreAfterConnectionChange() async throws {
        let submission = SendSubmissionSession()
        let center = TesseraeMessageCenter()
        final class Session { var current = true }
        let session = Session()
        for result in [SendOutcome.review("Check", jobID: "old"), .retry("Failed")] {
            session.current = true
            var attempts = 0
            let task = try #require(submission.submit(messageCenter: center, isCurrent: { session.current }) {
                attempts += 1
                return result
            })
            await task.value
            let action = try #require(center.currentMessage?.action)
            session.current = false
            action.perform()
            #expect(submission.activityRequest == nil)
            #expect(attempts == 1)
            #expect(!submission.isSubmitting)
        }
    }

    @Test("Partial, quiet and unknown results cannot produce a success banner or replay")
    func partialSend() {
        let ids = ["desk", "kitchen"]
        func job(_ result: PushJobResult?) -> PushJob {
            PushJob(id: "job", kind: .dashboardPush, status: .succeeded,
                    label: "Weather", targetDeviceIDs: ids,
                    createdAt: .now, updatedAt: .now, result: result)
        }
        #expect(SendOutcome.resolve(jobs: [job(.init(status: .published, deviceIDs: ["desk"]))],
                                    targets: ids) == .review("1 of 2 displays ready", jobID: "job"))
        #expect(SendOutcome.resolve(jobs: [job(.init(status: .quiet, deviceIDs: ids))],
                                    targets: ids) == .review("Quiet Hours", jobID: "job"))
        #expect(SendOutcome.resolve(jobs: [job(nil)], targets: ids) == .review("Couldn’t confirm", jobID: "job"))
        let rejected = TesseraeClientError.server(code: "send_failed", message: "Refused", requestID: nil)
        #expect(SendOutcome.resolve(jobs: [], targets: ids, errors: [rejected, TesseraeClientError.transport("Lost")])
                == .review("Couldn’t confirm", jobID: nil))
        #expect(SendOutcome.resolve(jobs: [], targets: ids, errors: [TesseraeClientError.transport("Lost")])
                == .review("Couldn’t confirm", jobID: nil))
    }

    private func sendPhoto(_ model: AppModel) async -> Bool {
        await model.sendImage(data: photo, fit: .fill,
            targetGroups: [
                ImageSendTargetGroup(id: "portrait", aspectRatio: nil,
                    deviceIDs: ["e1004-desk"], framing: ImageFraming(focusX: 0.7, focusY: 0.4, zoom: 1.6)),
                ImageSendTargetGroup(id: "landscape", aspectRatio: nil,
                    deviceIDs: ["picpak-kitchen"], framing: .centeredFill)
            ],
            idempotencyKeys: ["portrait": "portrait-request", "landscape": "landscape-request"],
            contentType: "image/jpeg").isReady
    }

    private var photo: Data {
        Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAADIAAAAeCAYAAABuUU38AAAAU0lEQVR42u3PMQ3AIBAAQJxUSxc84KgKagcZWGBiadKViiAkn+aGE3Dpffr8gyQisily3NdcMWoOQURERERERERERGR/pJUzBBERERERERGRgJEPNPv5WtxkAPMAAAAASUVORK5CYII=")!
    }

    private func makeModel(_ client: MockTesseraeClient) async -> AppModel {
        let model = AppModel(
            liveClient: client, demoClient: client,
            credentials: InMemoryCredentialStore(),
            stateStore: InMemoryCompanionStateStore(),
            sendPreferences: InMemoryCompanionSendPreferencesStore(),
            shareQueue: InMemoryShareQueueStore(),
            linkShareQueue: InMemoryLinkShareQueueStore(),
            activityThumbnails: InMemoryActivityThumbnailStore(),
            discovery: StaticDiscoveryService(results: [])
        )
        await model.connectDemo()
        return model
    }
}
