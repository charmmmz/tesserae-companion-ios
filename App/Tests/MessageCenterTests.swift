import XCTest
import Testing
@testable import Tesserae_Companion

@MainActor
final class MessageCenterTests: XCTestCase {
    func testPageNoticesAndSendStatusHaveIndependentLifetimes() async throws {
        let center = TesseraeMessageCenter()
        center.activateHost(id: UUID())
        center.post(.init(id: "gallery.uploads", text: "Uploading", lifetime: .persistent, priority: .critical))
        center.post(.sending(id: "cloud-send-1", targets: ["Desk", "Kitchen"], identifier: "cloud-send-progress"))
        XCTAssertEqual(center.pageMessage?.id, "gallery.uploads")
        XCTAssertEqual(center.sendButtonMessage?.text, "Sending to 2 displays")
        XCTAssertEqual(center.sendButtonMessage?.kind, .progress(fraction: nil))
        center.post(.init(id: "cloud-send-1", text: "Ready", kind: .success,
                          lifetime: .automatic(seconds: 0.04), usesSendButton: true))
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertNil(center.sendButtonMessage)
        XCTAssertEqual(center.pageMessage?.id, "gallery.uploads")
        center.post(.sending(id: "send.submission", targets: ["Desk"], identifier: "send-progress-button"))
        center.post(.init(id: "gallery.uploads", text: "Uploaded", lifetime: .automatic(seconds: 0.04)))
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertNil(center.pageMessage)
        XCTAssertEqual(center.sendButtonMessage?.text, "Sending to Desk")
    }

    func testSecondaryNoticesStaySeparateFromAnActiveSend() {
        let center = TesseraeMessageCenter()
        center.post(.init(id: "gallery.uploads", text: "Uploading", lifetime: .persistent))
        center.post(.sending(id: "send", targets: ["Desk"], identifier: "send-progress-button"))
        center.post(.init(id: "auth", text: "Sign in", lifetime: .persistent, priority: .critical))
        XCTAssertEqual(center.notices.map(\.id), ["auth", "gallery.uploads"])
        center.dismiss(id: "auth")
        XCTAssertEqual(center.notices.map(\.id), ["gallery.uploads"])
        XCTAssertEqual(center.sendButtonMessage?.id, "send")
    }

    func testHapticEventAdvancesForRepeatedSemanticFeedback() {
        var event = TesseraeHapticEvent()

        event.trigger(.selection)
        let firstRevision = event.revision
        event.trigger(.selection)

        XCTAssertEqual(event.feedback, .selection)
        XCTAssertEqual(event.revision, firstRevision + 1)
    }

    func testMessageRetainsExplicitHapticIntent() {
        let center = TesseraeMessageCenter()

        center.post(
            TesseraeMessage(
                id: "send.submission",
                text: "Sent",
                kind: .success,
                haptic: .success
            )
        )

        XCTAssertEqual(center.currentMessage?.haptic, .success)
    }

    func testMessageCanKeepDetailedAccessibilityTextOffTheCapsule() {
        let center = TesseraeMessageCenter()
        let detail = "The server closed the connection before responding."

        center.post(
            TesseraeMessage(
                id: "connection.status",
                text: "Unable to connect to Tesserae",
                accessibilityText: detail
            )
        )

        XCTAssertEqual(
            center.currentMessage?.text,
            "Unable to connect to Tesserae"
        )
        XCTAssertEqual(center.currentMessage?.accessibilityText, detail)
    }

    func testPostingTheSameIdentifierReplacesInsteadOfStacking() {
        let center = TesseraeMessageCenter()

        center.post(
            TesseraeMessage(
                id: "gallery.uploads",
                text: "Uploading 1 of 3",
                kind: .progress(fraction: 1 / 3),
                lifetime: .persistent
            )
        )
        center.post(
            TesseraeMessage(
                id: "gallery.uploads",
                text: "Uploading 2 of 3",
                kind: .progress(fraction: 2 / 3),
                lifetime: .persistent
            )
        )

        XCTAssertEqual(center.queuedCount, 1)
        XCTAssertEqual(center.currentMessage?.text, "Uploading 2 of 3")
    }

    func testHigherPriorityMessageDisplaysFirst() {
        let center = TesseraeMessageCenter()

        center.post(
            TesseraeMessage(
                id: "send.accepted",
                text: "Sent",
                lifetime: .persistent,
                priority: .normal
            )
        )
        center.post(
            TesseraeMessage(
                id: "connection.status",
                text: "Offline",
                lifetime: .persistent,
                priority: .high
            )
        )

        XCTAssertEqual(center.currentMessage?.id, "connection.status")
        center.dismiss(id: "connection.status")
        XCTAssertEqual(center.currentMessage?.id, "send.accepted")
    }

    func testAutomaticLifetimeStartsOnlyWhenMessageBecomesVisible() async {
        let center = TesseraeMessageCenter()
        center.activateHost(id: UUID())
        center.post(
            TesseraeMessage(
                id: "connection.status",
                text: "Offline",
                lifetime: .persistent,
                priority: .high
            )
        )
        center.post(
            TesseraeMessage(
                id: "send.accepted",
                text: "Sent",
                lifetime: .automatic(seconds: 0.04),
                priority: .normal
            )
        )

        try? await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(center.queuedCount, 2)

        center.dismiss(id: "connection.status")
        XCTAssertEqual(center.currentMessage?.id, "send.accepted")

        try? await Task.sleep(for: .milliseconds(80))
        XCTAssertNil(center.currentMessage)
    }

    func testTopmostPresentationHostOwnsTheVisibleMessage() {
        let center = TesseraeMessageCenter()
        let rootHost = UUID()
        let sheetHost = UUID()

        center.activateHost(id: rootHost)
        XCTAssertTrue(center.isActiveHost(id: rootHost))

        center.activateHost(id: sheetHost)
        XCTAssertFalse(center.isActiveHost(id: rootHost))
        XCTAssertTrue(center.isActiveHost(id: sheetHost))

        center.deactivateHost(id: sheetHost)
        XCTAssertTrue(center.isActiveHost(id: rootHost))
    }

    func testTransientMessageDoesNotReplayAfterItsSheetCloses() {
        let center = TesseraeMessageCenter()
        let rootHost = UUID()
        let sheetHost = UUID()
        center.activateHost(id: rootHost)
        center.activateHost(id: sheetHost)
        center.post(
            TesseraeMessage(
                id: "send.submission",
                text: "Sent",
                lifetime: .automatic(seconds: 3)
            )
        )

        XCTAssertEqual(center.currentMessage?.id, "send.submission")
        center.deactivateHost(id: sheetHost)

        XCTAssertNil(center.currentMessage)
        XCTAssertTrue(center.isActiveHost(id: rootHost))
    }

    func testPersistentMessageHandsOffWhenItsSheetCloses() {
        let center = TesseraeMessageCenter()
        let rootHost = UUID()
        let sheetHost = UUID()
        center.activateHost(id: rootHost)
        center.activateHost(id: sheetHost)
        center.post(
            TesseraeMessage(
                id: "gallery.uploads",
                text: "Uploading 2 of 5",
                lifetime: .persistent
            )
        )

        center.deactivateHost(id: sheetHost)

        XCTAssertEqual(center.currentMessage?.id, "gallery.uploads")
        XCTAssertTrue(center.isActiveHost(id: rootHost))
    }
}

@MainActor
@Suite("Send confirmation handoff")
struct SendConfirmationMessageTests {
    @Test("Success stays visible on the previous screen after Send closes")
    func handsOffToPreviousScreen() {
        let center = TesseraeMessageCenter()
        let root = UUID()
        let sheet = UUID()
        center.activateHost(id: root)
        center.activateHost(id: sheet)
        center.post(TesseraeMessage(id: "send.submission", text: "Sent",
            kind: .success, survivesPresentationChange: true))
        center.deactivateHost(id: sheet)
        #expect(center.isActiveHost(id: root))
        #expect(center.currentMessage?.id == "send.submission")
        center.dismissAll()
    }
}
