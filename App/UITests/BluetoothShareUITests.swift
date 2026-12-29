import XCTest
import UIKit

@MainActor
final class BluetoothShareUITests: XCTestCase {
    override func setUp() async throws {
        await MainActor.run {
            continueAfterFailure = false
            XCUIDevice.shared.orientation = .portrait
        }
    }

    private func launch(unified: Bool = false, noReceipt: Bool = false, unauthorized: Bool = false,
                        systemShare: Bool = false, accessibilityText: Bool = false, unifiedTargets: Bool = false,
                        absent: Bool = false, delayed: Bool = false, aspectSwitch: Bool = false,
                        connectionDelay: Bool = false, savedDisplayOrder: Bool = false,
                        chromaProfile: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        if let chromaProfile {
            app.launchEnvironment["TESSERAE_UI_TEST_CHROMA16"] = chromaProfile
            app.launchEnvironment["TESSERAE_UI_TEST_SAVED_CHROMA_PROFILE"] = chromaProfile
            app.launchEnvironment["TESSERAE_UI_TEST_FAST_PHOTO"] = "1"
        }
        if accessibilityText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        if delayed { app.launchEnvironment["TESSERAE_UI_TEST_BLUETOOTH_DISCOVERY_DELAY_MS"] = "6000" }
        if connectionDelay { app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_CONNECTION_DELAY_MS"] = "6000" }
        if aspectSwitch { app.launchEnvironment["TESSERAE_UI_TEST_SHARE_ASPECT_SWITCH"] = "1" }
        if unifiedTargets { app.launchEnvironment["TESSERAE_UI_TEST_UNIFIED_SHARE_TARGETS"] = "1" }
        if savedDisplayOrder { app.launchEnvironment["TESSERAE_UI_TEST_SHARE_DISPLAY_ORDER"] = "1" }
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_BLUETOOTH_SHARE"] = "1"
        app.launchEnvironment[unified ? "TESSERAE_UI_TEST_UNIFIED_BLE" : "TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchEnvironment[unified ? "TESSERAE_UI_TEST_UNIFIED_PHOTO" : "TESSERAE_UI_TEST_PICPAK_PHOTO"] = absent ? "0" : "1"
        if noReceipt { app.launchEnvironment["TESSERAE_UI_TEST_SKIP_PHOTO_RECEIPT"] = "1" }
        if unauthorized { app.launchEnvironment["TESSERAE_UI_TEST_PHOTO_UNAUTHORIZED"] = "1" }
        if systemShare { app.launchEnvironment["TESSERAE_UI_TEST_SYSTEM_SHARE"] = "1" }
        app.launch()
        return app
    }

    func testSystemShareOpensBluetoothComposer() {
        let app = launch(systemShare: true)
        app.buttons["Open System Share Sheet"].tap()
        let share = app.cells["Tesserae"]
        XCTAssertTrue(share.waitForExistence(timeout: 8))
        share.tap()
        XCTAssertTrue(app.staticTexts["Displays"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.segmentedControls["share-destination-picker"].exists)
        XCTAssertTrue(app.images["Shared photo"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "System Share Extension Bluetooth Destination"; shot.lifetime = .keepAlways; add(shot)
    }

    private func chooseDisplay(_ app: XCUIApplication) {
        let device = app.buttons["share-display-nearby:00000000-0000-0000-0000-000000000011"]
        XCTAssertTrue(device.waitForExistence(timeout: 8))
        device.tap()
    }

    private func send(_ app: XCUIApplication) {
        let button = app.buttons["share-send"]
        XCTAssertTrue(button.waitForExistence(timeout: 8))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        for _ in 0..<4 where !button.isHittable { app.swipeUp() }
        button.tap()
    }

    func testAuthorizedPicPakPhotoCompletesAfterReceipt() {
        let app = launch()
        chooseDisplay(app)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Unified Share Composer"; shot.lifetime = .keepAlways; add(shot)
        XCTAssertFalse(app.buttons["ble-chroma-profile"].exists)
        send(app)
        XCTAssertTrue(app.staticTexts["share-test-complete"].waitForExistence(timeout: 15))
    }

    func testChromaShareUsesSavedMappingAndWaitsForReceipt() {
        let app = launch(chromaProfile: "B")
        chooseDisplay(app)
        XCTAssertFalse(app.buttons["ble-chroma-profile"].exists)
        send(app)
        XCTAssertTrue(app.staticTexts["share-test-complete"].waitForExistence(timeout: 120))
    }

    func testChromaInAppKeepsProfileAfterComposerCloses() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_PHOTO"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_SEND_BLUETOOTH"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_FAST_PHOTO"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_CHROMA16"] = "C"
        app.launchEnvironment["TESSERAE_UI_TEST_SAVED_CHROMA_PROFILE"] = "C"
        app.launch()
        app.onboardingShortcut("onboarding-demo").tap()
        app.buttons["root-send-action"].tap()
        let sample = app.buttons["Use Sample"]
        XCTAssertTrue(sample.waitForExistence(timeout: 5))
        reveal(sample, app: app)
        sample.tap()
        let target = app.buttons["send-display-picpak-kitchen"]
        reveal(target, app: app)
        target.tap()
        let send = app.buttons["send-submit"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: send)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        XCTAssertFalse(app.buttons["ble-chroma-profile"].exists)
        send.tap()
        XCTAssertTrue(app.buttons["root-send-close"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["send-success-banner"].firstMatch.waitForExistence(timeout: 120))
    }

    func testUnifiedDeviceListUsesBluetoothBadgeAndKeepsAssociatedDeviceInOneRow() {
        let app = launch(unifiedTargets: true)
        let bluetooth = app.buttons["share-display-picpak-f85b1ba1b2c3"]
        let server = app.buttons["share-display-living-room"]
        XCTAssertTrue(bluetooth.waitForExistence(timeout: 8))
        XCTAssertTrue(server.exists)
        XCTAssertTrue((bluetooth.value as? String)?.contains("Bluetooth") == true)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'share-display-'" )).count, 2)
        XCTAssertFalse(app.segmentedControls["share-destination-picker"].exists)
        server.tap()
        bluetooth.tap()
        XCTAssertFalse(server.isSelected)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Unified Server and Bluetooth Device List"; shot.lifetime = .keepAlways; add(shot)
        send(app)
        XCTAssertTrue(app.staticTexts["share-test-complete"].waitForExistence(timeout: 15))
    }

    func testShareComposerDisplaysSavedOrderInsteadOfSnapshotOrder() {
        let app = launch(unifiedTargets: true, savedDisplayOrder: true)
        let first = app.buttons["share-display-living-room"]
        let second = app.buttons["share-display-picpak-f85b1ba1b2c3"]
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        XCTAssertTrue(second.exists)
        XCTAssertLessThan(first.frame.minY, second.frame.minY)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Share composer saved display order"
        shot.lifetime = .keepAlways
        add(shot)

        second.tap()
        send(app)
        XCTAssertTrue(app.staticTexts["share-test-complete"].waitForExistence(timeout: 15))
    }

    func testUnifiedPhotoUsesNegotiatedPanel() {
        let app = launch(unified: true)
        chooseDisplay(app)
        let resolution = app.descendants(matching: .any)["share-preview-display-picker"].firstMatch
        XCTAssertTrue(resolution.waitForExistence(timeout: 8))
        XCTAssertTrue(resolution.label.contains("1600") || resolution.label.contains("1,600"))
        send(app)
        XCTAssertTrue(app.staticTexts["share-test-complete"].waitForExistence(timeout: 25))
    }

    func testSavedBluetoothDisplayNeverFallsBackToServerWhenNotNearby() {
        let app = launch(unifiedTargets: true, absent: true)
        let target = app.buttons["share-display-picpak-f85b1ba1b2c3"]
        XCTAssertTrue(target.waitForExistence(timeout: 8))
        XCTAssertFalse(target.isEnabled)
        XCTAssertFalse(target.isSelected)
        XCTAssertTrue((target.value as? String)?.contains("Bluetooth") == true)
        XCTAssertFalse(app.buttons["share-send"].isEnabled)
        XCTAssertFalse(app.buttons["share-display-living-room"].isSelected)
        XCTAssertFalse(app.staticTexts["Not nearby"].exists)
    }

    func testAllBytesAcknowledgedKeepsPageOpenWithoutReceipt() {
        let app = launch(noReceipt: true)
        chooseDisplay(app)
        send(app)
        XCTAssertTrue(app.staticTexts["Waiting for display confirmation…"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["share-test-complete"].exists)
        XCTAssertFalse(app.buttons["share-cancel"].isEnabled)
        let selection = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'share-display-'"))
        XCTAssertFalse(selection.firstMatch.isEnabled)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Bluetooth Share Awaiting Device Receipt"; shot.lifetime = .keepAlways; add(shot)
        // A failed transfer must release draft protection so the user can retry or cancel.
        let unlocked = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"),
                                                 object: app.buttons["share-cancel"])
        XCTAssertEqual(XCTWaiter.wait(for: [unlocked], timeout: 30), .completed)
        XCTAssertFalse(app.staticTexts["share-test-complete"].exists)
    }

    func testUnauthorizedDisplayStaysInShareAndRequiresMainApp() {
        let app = launch(unauthorized: true)
        chooseDisplay(app)
        XCTAssertTrue(app.otherElements["share-bluetooth-error"].waitForExistence(timeout: 5)
            || app.staticTexts["share-bluetooth-error"].exists)
        XCTAssertFalse(app.buttons["share-send"].isEnabled)
        XCTAssertFalse(app.staticTexts["share-test-complete"].exists)
        XCTAssertTrue(app.buttons["share-cancel"].isEnabled)
    }

    func testComposerKeepsSelectionWhenRotatedAtAccessibilitySize() {
        let app = launch(accessibilityText: true)
        defer { XCUIDevice.shared.orientation = .portrait }
        chooseDisplay(app)
        XCTAssertTrue(app.descendants(matching: .any)["share-preview-display-picker"].firstMatch.waitForExistence(timeout: 8))
        XCUIDevice.shared.orientation = .landscapeLeft
        var previous = CGRect.zero
        var stableObservations = 0
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = app.windows.firstMatch.frame
            stableObservations = frame == previous ? stableObservations + 1 : 0
            previous = frame
            // The app supports landscape on iPad; its iPhone host remains portrait.
            return (UIDevice.current.userInterfaceIdiom != .pad || frame.width > frame.height)
                && stableObservations >= 3
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 5), .completed)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Bluetooth Share Landscape Accessibility"; shot.lifetime = .keepAlways; add(shot)
        send(app)
        XCTAssertTrue(app.staticTexts["share-test-complete"].waitForExistence(timeout: 15))
    }
    private func reveal(_ element: XCUIElement, app: XCUIApplication) {
        let identifier = element.identifier.isEmpty ? element.label : element.identifier
        for _ in 0..<6 where !element.isHittable {
            let scroll = app.scrollViews.containing(.button, identifier: identifier).firstMatch
            let container = scroll.exists ? scroll : app
            let start = container.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.8))
            let end = container.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.2))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(element.isHittable)
    }

    func testSavedBluetoothIsDisabledUntilDiscoveredWithoutConnectionLogs() {
        let app = launch(unifiedTargets: true, delayed: true)
        let target = app.buttons["share-display-picpak-f85b1ba1b2c3"]
        XCTAssertTrue(target.waitForExistence(timeout: 4))
        XCTAssertFalse(target.isEnabled)
        XCTAssertFalse(target.isSelected)
        let disabledShot = XCTAttachment(screenshot: app.screenshot())
        disabledShot.name = "Bluetooth Target Before Discovery"; disabledShot.lifetime = .keepAlways; add(disabledShot)
        let discovered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: target)
        XCTAssertEqual(XCTWaiter.wait(for: [discovered], timeout: 12), .completed)
        target.tap()
        XCTAssertFalse(app.staticTexts["Connecting securely…"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'PicPak/'")).firstMatch.exists)
        send(app)
        XCTAssertTrue(app.staticTexts["share-test-complete"].waitForExistence(timeout: 15))
    }

    func testSwitchingPanelAspectKeepsPreviewAndDeviceListStable() {
        let app = launch(unifiedTargets: true, aspectSwitch: true)
        let portrait = app.buttons["share-display-portrait"]
        let landscape = app.buttons["share-display-landscape"]
        XCTAssertTrue(portrait.waitForExistence(timeout: 8))
        reveal(portrait, app: app)
        portrait.tap()
        let preview = app.descendants(matching: .any)["share-preview-card"].firstMatch
        let devices = app.descendants(matching: .any)["share-displays-card"].firstMatch
        let originalPreview = preview.frame
        let originalDevices = devices.frame
        for target in [landscape, portrait, portrait, landscape] {
            target.tap()
            XCTAssertEqual(preview.frame.height, originalPreview.height, accuracy: 1)
            XCTAssertEqual(devices.frame.minY, originalDevices.minY, accuracy: 1)
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Share Stable Preview Across Panel Aspects"; shot.lifetime = .keepAlways; add(shot)
    }

    func testBluetoothSendEnablesAfterConnectionWithoutChangingFit() {
        let app = launch(connectionDelay: true)
        chooseDisplay(app)
        let send = app.buttons["share-send"]
        XCTAssertFalse(send.isEnabled)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: send)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 12), .completed)
        send.tap()
        XCTAssertTrue(app.staticTexts["share-test-complete"].waitForExistence(timeout: 15))
    }

    func testInAppBluetoothBecomesReadyAndClosesComposerWhileSending() {
        let app = XCUIApplication()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "0"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_PHOTO"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_SEND_BLUETOOTH"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_CONNECTION_DELAY_MS"] = "10000"
        app.launchEnvironment["TESSERAE_UI_TEST_SKIP_PHOTO_RECEIPT"] = "1"
        app.launch()
        app.onboardingShortcut("onboarding-demo").tap()
        app.buttons["root-send-action"].tap()
        let sample = app.buttons["Use Sample"]
        XCTAssertTrue(sample.waitForExistence(timeout: 5))
        reveal(sample, app: app)
        sample.tap()
        let target = app.buttons["send-display-picpak-kitchen"]
        reveal(target, app: app)
        target.tap()
        let send = app.buttons["send-submit"]
        XCTAssertFalse(send.isEnabled)
        reveal(send, app: app)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: send)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        send.tap()
        XCTAssertTrue(app.buttons["root-send-close"].waitForNonExistence(timeout: 3))
        let progress = app.buttons["send-progress-button"]
        XCTAssertTrue(progress.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["root-send-action"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["send-success-banner"].exists)
        app.buttons["Activity"].firstMatch.tap()
        XCTAssertTrue(progress.exists)
        let waiting = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'to confirm'"), object: progress)
        XCTAssertEqual(XCTWaiter.wait(for: [waiting], timeout: 8), .completed)
        XCTAssertFalse(app.descendants(matching: .any)["send-success-banner"].exists)
        XCTAssertFalse(app.buttons["root-send-action"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Bluetooth send continues after composer closes"; shot.lifetime = .keepAlways; add(shot)
        let details = app.buttons["send-progress-details"]
        XCTAssertTrue(details.waitForExistence(timeout: 2))
        XCTAssertTrue(details.label.contains("to confirm"))
        XCTAssertFalse(details.label.contains("100%"))
        XCTAssertLessThan(details.frame.height, app.frame.height / 4)
        XCTAssertEqual(details.frame.maxY, progress.frame.maxY, accuracy: 1)
        details.tap()
        XCTAssertTrue(details.waitForNonExistence(timeout: 2))
        XCTAssertTrue(progress.exists)
    }

    func testInAppBluetoothDiscoveryAndExclusiveSelectionSend() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_PHOTO"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_SEND_BLUETOOTH"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_BLUETOOTH_DISCOVERY_DELAY_MS"] = "6000"
        app.launchEnvironment["TESSERAE_UI_TEST_PHOTO_PACKET_DELAY_MS"] = "65"
        app.launchEnvironment["TESSERAE_UI_TEST_COLOR_SCHEME"] = "dark"
        app.launchEnvironment["TESSERAE_UI_TEST_MEDIA"] = "video"
        app.launch()
        app.onboardingShortcut("onboarding-demo").tap()
        let navigation = app.navigationBars["Displays"]
        let card = app.buttons["display-card-e1004-desk"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        let originalNavigation = navigation.frame
        let originalCard = card.frame
        let originalSend = app.buttons["root-send-action"].frame
        app.buttons["root-send-action"].tap()
        let target = app.buttons["send-display-picpak-kitchen"]
        XCTAssertTrue(target.waitForExistence(timeout: 6))
        XCTAssertFalse(target.isEnabled)
        XCTAssertFalse(target.isSelected)
        let disabledShot = XCTAttachment(screenshot: app.screenshot())
        disabledShot.name = "Bluetooth Target Before Discovery"; disabledShot.lifetime = .keepAlways; add(disabledShot)
        let discovered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: target)
        XCTAssertEqual(XCTWaiter.wait(for: [discovered], timeout: 12), .completed)
        let server = app.buttons["send-display-e1004-desk"]
        reveal(server, app: app)
        server.tap()
        target.tap()
        XCTAssertTrue(target.isSelected)
        XCTAssertFalse(server.isSelected)
        server.tap()
        XCTAssertFalse(target.isSelected)
        XCTAssertTrue(server.isSelected)
        target.tap()
        let selectionShot = XCTAttachment(screenshot: app.screenshot())
        selectionShot.name = "In App Exclusive Bluetooth Selection"; selectionShot.lifetime = .keepAlways; add(selectionShot)
        let panelReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS '400×300'"), object: target)
        XCTAssertEqual(XCTWaiter.wait(for: [panelReady], timeout: 8), .completed)
        let button = app.buttons["send-submit"]
        reveal(button, app: app)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
        button.tap()
        let progress = app.buttons["send-progress-button"]
        XCTAssertTrue(progress.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["root-send-close"].exists)
        XCTAssertTrue(progress.label.contains("%"))
        let transferShot = XCTAttachment(screenshot: app.screenshot())
        transferShot.name = "In-app Bluetooth transfer progress"; transferShot.lifetime = .keepAlways; add(transferShot)
        XCTAssertEqual(navigation.frame.minY, originalNavigation.minY, accuracy: 1)
        XCTAssertEqual(navigation.frame.height, originalNavigation.height, accuracy: 1)
        XCTAssertEqual(card.frame.minY, originalCard.minY, accuracy: 1)
        XCTAssertFalse(app.buttons["root-send-action"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["send-progress-capsule"].firstMatch.exists)
        XCTAssertEqual(progress.frame.height, 56, accuracy: 1)
        XCTAssertEqual(progress.frame.width, 56, accuracy: 1)
        XCTAssertEqual(progress.frame.midX, originalSend.midX, accuracy: 1)
        XCTAssertEqual(progress.frame.midY, originalSend.midY, accuracy: 1)
        let details = app.buttons["send-progress-details"]
        XCTAssertFalse(details.exists)
        progress.tap()
        XCTAssertTrue(details.waitForExistence(timeout: 2))
        XCTAssertTrue(details.label.contains("Kitchen"))
        XCTAssertTrue(details.label.contains("%"))
        XCTAssertLessThanOrEqual(details.frame.maxX, progress.frame.minX + 1)
        XCTAssertEqual(details.frame.midY, progress.frame.midY, accuracy: 1)
        XCTAssertEqual(progress.frame.midX, originalSend.midX, accuracy: 1)
        XCTAssertEqual(progress.frame.midY, originalSend.midY, accuracy: 1)
        XCTAssertEqual(card.frame.minY, originalCard.minY, accuracy: 1)
        let expanded = XCTAttachment(screenshot: app.screenshot())
        expanded.name = "Expanded Bluetooth transfer details"; expanded.lifetime = .keepAlways; add(expanded)
        progress.tap()
        XCTAssertTrue(details.waitForNonExistence(timeout: 2))
        XCTAssertTrue(progress.isHittable)
        if UIDevice.current.userInterfaceIdiom == .phone {
            card.tap()
            let display = app.navigationBars["Desk"]
            XCTAssertTrue(display.waitForExistence(timeout: 3))
            let back = display.buttons.element(boundBy: 0)
            XCTAssertTrue(back.isHittable)
            XCTAssertFalse(back.frame.intersects(progress.frame))
            XCTAssertEqual(progress.frame.midY, originalSend.midY, accuracy: 1)
            let compact = XCTAttachment(screenshot: app.screenshot())
            compact.name = "Bluetooth progress on a display detail"; compact.lifetime = .keepAlways; add(compact)
            back.tap()
            XCTAssertTrue(navigation.waitForExistence(timeout: 3))
        }
        let receipt = app.buttons["send-success-banner"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 20))
        XCTAssertEqual(receipt.frame.midY, originalSend.midY, accuracy: 1)
        XCTAssertEqual(receipt.frame.midX, originalSend.midX, accuracy: 1)
        XCTAssertFalse(progress.exists)
        XCTAssertFalse(app.buttons["send-submit"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "In App Bluetooth Exclusive Send Confirmation"; shot.lifetime = .keepAlways; add(shot)
        XCTAssertTrue(app.buttons["root-send-action"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["root-send-action"].frame.midY, originalSend.midY, accuracy: 1)
    }

}
