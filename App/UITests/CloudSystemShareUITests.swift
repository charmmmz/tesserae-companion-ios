import XCTest

@MainActor final class CloudSystemShareUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TESSERAE_RUN_CLOUD_SYSTEM_UI"] == "1",
            "Opt in with the isolated A4 fixture and owned Photos simulator.")
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        let namespace = ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_EXISTING_NAMESPACE"] ?? "a4-system-\(UUID().uuidString)"
        app.launchEnvironment["TESSERAE_SYSTEM_ENTRY_FIXTURE"] = "1"
        if ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_SUBMISSION_PROXY"] == "1" {
            app.launchEnvironment["TESSERAE_SYSTEM_ENTRY_PROXY"] = "1"
        }
        app.launchEnvironment["TESSERAE_CLOUD_ISSUER"] = "http://127.0.0.1:8877"
        app.launchEnvironment["TESSERAE_CLOUD_BROWSER_ENTRY"] = "http://127.0.0.1:8879/begin"
        app.launchEnvironment["TESSERAE_CLOUD_TEST_NAMESPACE"] = namespace
        let chinese = ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_LANGUAGE"] == "zh"
        app.launchArguments += ["-AppleLanguages", chinese ? "(zh-Hans)" : "(en)", "-AppleLocale", chinese ? "zh_CN" : "en_US"]
        app.launchArguments += ["-UIPreferredContentSizeCategoryName",
            ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_AX"] == "1"
                ? "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge" : "UICTContentSizeCategoryL"]
        print("A4_SYSTEM_NAMESPACE", namespace)
        app.launch()
        return app
    }

    private func authorize(_ app: XCUIApplication, allowingExisting: Bool = true) async throws {
        if allowingExisting && app.buttons["cloud-device-a4_land"].waitForExistence(timeout: 2) { return }
        let account = ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_ACCOUNT"] ?? "owner_a"
        let (_, response) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:8879/select?account=\(account)")!)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        let signIn = app.buttons["cloud-signin"]
        if !signIn.exists {
            let cloud = app.segmentedControls["connection-type"].buttons
                .matching(NSPredicate(format: "label IN %@", ["Cloud", "云端"])).firstMatch
            XCTAssertTrue(cloud.waitForExistence(timeout: 10))
            reveal(cloud, in: app)
            if !cloud.isSelected { cloud.tap() }
        }
        XCTAssertTrue(signIn.waitForExistence(timeout: 15)); reveal(signIn, in: app); signIn.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let consent = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Continue", "继续"])).firstMatch
        if consent.waitForExistence(timeout: 3) { consent.tap() }
        let allow = app.buttons["Allow"]
        XCTAssertTrue(allow.waitForExistence(timeout: 20))
        app.buttons["Account"].tap()
        let tenantName = account == "owner_b" ? "A4 Studio B (owner)" : (account == "member_a" ? "A4 Studio A (member)" : "A4 Studio A (owner)")
        let tenant = app.buttons[tenantName]
        XCTAssertTrue(tenant.waitForExistence(timeout: 5)); tenant.tap()
        let browser = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        browser.name = "Selected Fixture Tenant Before Authorization"; browser.lifetime = .keepAlways; add(browser)
        allow.tap()
        let returned = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        returned.name = "Fixture Authorization Return"; returned.lifetime = .keepAlways; add(returned)
        XCTAssertTrue(app.buttons["cloud-device-a4_land"].waitForExistence(timeout: 15))
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !element.isHittable {
            let surface: XCUIElement
            if element.exists { surface = app.scrollViews.containing(.any, identifier: element.identifier).allElementsBoundByIndex.last ?? app }
            else { surface = app }
            let above = element.exists && element.frame.midY < surface.frame.midY
            surface.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: above ? 0.25 : 0.8))
                .press(forDuration: 0.05, thenDragTo: surface.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: above ? 0.8 : 0.25)))
        }
        XCTAssertTrue(element.isHittable)
    }
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot()); attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
        let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); screen.name = name + " Full Screen"; screen.lifetime = .keepAlways; add(screen)
        let hierarchy = XCTAttachment(string: app.debugDescription); hierarchy.name = name + " AX"; hierarchy.lifetime = .keepAlways; add(hierarchy)
        print("A4_SYSTEM_AX", name, app.debugDescription)
    }

    private func openCloudLivePhotoShare(expectTargets: Bool = true, preservingSelectedMedia: Bool = false) async throws -> XCUIApplication {
        let app: XCUIApplication
        if ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_COLD_MAIN"] == "1" {
            app = XCUIApplication()
            if app.state != .notRunning { app.terminate() }
        } else {
            app = launch()
            try await authorize(app)
            app.terminate()
        }
        XCTAssertEqual(app.state, .notRunning)
        print("A4_MAIN_APP_AFTER_TERMINATE", app.state.rawValue)
        let photos = XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow")
        if preservingSelectedMedia { photos.activate() }
        else { photos.terminate(); photos.launch() }
        if !preservingSelectedMedia && photos.buttons["Continue"].waitForExistence(timeout: 2) { photos.buttons["Continue"].tap() }
        let share = photos.buttons["PUOneUpBarButtonItemIdentifierShare"]
        if preservingSelectedMedia {
            let prefix = try XCTUnwrap(ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_MEDIA_PREFIX"])
            let selected = photos.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
            XCTAssertTrue(selected.waitForExistence(timeout: 8))
            if !share.waitForExistence(timeout: 1) {
                selected.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }
            XCTAssertTrue(share.waitForExistence(timeout: 8)); XCTAssertTrue(share.isHittable)
        } else if !share.exists {
            let live = photos.images.matching(NSPredicate(format: "label BEGINSWITH %@", ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_LANGUAGE"] == "zh" ? "实况照片," : "Live Photo,")).firstMatch
            XCTAssertTrue(live.waitForExistence(timeout: 8))
            live.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(share.waitForExistence(timeout: 5)); share.tap()
        let activity = photos.cells["Tesserae"]
        XCTAssertTrue(activity.waitForExistence(timeout: 8)); activity.tap()
        guard expectTargets else { return photos }
        let landscape = photos.buttons["share-display-cloud:a4_land"]
        if !landscape.waitForExistence(timeout: 15) {
            capture(photos, "A4-cloud-share-load-failure"); print("A4_SHARE_LOAD_AX", photos.debugDescription)
        }
        XCTAssertTrue(landscape.exists)
        return photos
    }

    func testPhotosLivePhotoSendsFixedCloudTargetsWithoutForegroundApp() async throws {
        let photos = try await openCloudLivePhotoShare()
        let landscape = photos.buttons["share-display-cloud:a4_land"]
        let portrait = photos.buttons["share-display-cloud:a4_portrait"]
        XCTAssertTrue(landscape.isSelected)
        reveal(portrait, in: photos)
        if !portrait.isSelected { portrait.tap() }
        let initialPicker = photos.descendants(matching: .any)["share-preview-display-picker"].firstMatch
        reveal(initialPicker, in: photos); initialPicker.tap(); photos.buttons["share-preview-display-a4_portrait"].tap()
        let timeline = photos.descendants(matching: .any)["media-frame-timeline"].firstMatch
        XCTAssertTrue(timeline.waitForExistence(timeout: 15)); reveal(timeline, in: photos)
        timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).press(forDuration: 0.05,
            thenDragTo: timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        let committed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: photos.buttons["share-send"])
        XCTAssertEqual(XCTWaiter.wait(for: [committed], timeout: 10), .completed)
        let canvas = photos.descendants(matching: .any)["share-panel-preview"].firstMatch
        reveal(canvas, in: photos)
        let zoom = photos.staticTexts["send-framing-zoom"]
        XCTAssertTrue(zoom.waitForExistence(timeout: 8))
        let initial = zoom.label
        canvas.pinch(withScale: 1.5, velocity: 1)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.45)).press(forDuration: 0.1,
            thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.45)))
        let crop = zoom.label
        XCTAssertNotEqual(crop, initial)
        capture(photos, "A4-system-share-portrait-crop")
        let picker = photos.descendants(matching: .any)["share-preview-display-picker"].firstMatch
        reveal(picker, in: photos); picker.tap(); photos.buttons["share-preview-display-a4_land"].tap()
        XCTAssertNotEqual(zoom.label, crop)
        picker.tap(); photos.buttons["share-preview-display-a4_portrait"].tap()
        XCTAssertEqual(zoom.label, crop)
        let send = photos.buttons["share-send"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: send)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 10), .completed)
        send.tap()
        let first = photos.descendants(matching: .any)["share-cloud-result-a4_land"].firstMatch
        if !first.waitForExistence(timeout: 35) {
            capture(photos, "A4-system-share-after-submit"); print("A4_SHARE_RESULT_AX", photos.debugDescription)
        }
        XCTAssertTrue(first.exists)
        let second = photos.descendants(matching: .any)["share-cloud-result-a4_portrait"].firstMatch
        reveal(second, in: photos)
        XCTAssertTrue(first.label.contains("Frame Generated"))
        XCTAssertTrue(second.label.contains("Frame Generated"))
        capture(photos, "A4-system-share-durable-results")
        photos.buttons["share-cloud-done"].tap()
    }
    func testPhotosColdCloudAuthorizationRenewsAndSendsOnce() async throws {
        let photos = try await openCloudLivePhotoShare()
        let land = photos.buttons["share-display-cloud:a4_land"]
        for row in photos.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'share-display-cloud:'")).allElementsBoundByIndex
            where row.identifier != land.identifier && row.isSelected {
            reveal(row, in: photos); row.tap()
        }
        reveal(land, in: photos)
        if !land.isSelected { land.tap() }
        let send = photos.buttons["share-send"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: send)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        capture(photos, "Cold Share Restored Fixed Cloud Target Before Send")
        send.tap()
        let result = photos.descendants(matching: .any)["share-cloud-result-a4_land"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 35)); XCTAssertTrue(result.label.contains("Frame Generated"))
        capture(photos, "Cold Share Durable Generated Result")
        XCTAssertEqual(XCUIApplication().state, .notRunning)
        photos.buttons["share-cloud-done"].tap()
    }
    func testPhotosColdRestrictedCloudHidesTargetsAndCannotSend() async throws {
        let photos = try await openCloudLivePhotoShare(expectTargets: false)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            photos.buttons["share-send"].exists && !photos.staticTexts["Loading shared item…"].exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 25), .completed)
        XCTAssertEqual(photos.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'share-display-cloud:'")).count, 0)
        XCTAssertFalse(photos.buttons["share-send"].isEnabled)
        capture(photos, "Restricted Cold Share Hides Cloud Targets And Cannot Send")
        XCTAssertEqual(XCUIApplication().state, .notRunning)
        photos.buttons["share-cancel"].tap()
    }
    func testPhotosOversizedCloudCanvasRetainsInputWithoutSending() async throws {
        let photos = try await openCloudLivePhotoShare()
        let land = photos.buttons["share-display-cloud:a4_land"]
        for row in photos.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'share-display-cloud:'")).allElementsBoundByIndex
            where row.identifier != land.identifier && row.isSelected {
            reveal(row, in: photos); row.tap()
        }
        reveal(land, in: photos)
        if !land.isSelected { land.tap() }
        let send = photos.buttons["share-send"]
        XCTAssertTrue(send.isEnabled); send.tap()
        let retained = photos.staticTexts["Not Sent"]
        if !retained.waitForExistence(timeout: 35) {
            capture(photos, "A4-retained-canvas-failure"); print("A4_RETAINED_AX", photos.debugDescription)
        }
        XCTAssertTrue(retained.exists)
        XCTAssertTrue(photos.staticTexts["This photo needs more memory than a system action can use. It has been kept for review in Tesserae Companion."].exists)
        capture(photos, "A4-real-Photos-retained-memory-budget")
        photos.buttons["share-cloud-done"].tap()
    }

    func testPhotosCloudComposerFinalBadgeReadOnly() async throws {
        let photos = try await openCloudLivePhotoShare()
        let land = photos.buttons["share-display-cloud:a4_land"]
        reveal(land, in: photos)
        capture(photos, "A4-real-Photos-Cloud-targets-final-badge")
        photos.buttons["share-cancel"].tap()
    }

    func testRetainedInputReadOnlyThenExplicitReviewSendsOnce() async throws {
        let app = launch()
        try await authorize(app)
        let identifier = try XCTUnwrap(ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_PENDING_ID"])
        let results = app.tabBars.buttons["Activity"]
        XCTAssertTrue(results.waitForExistence(timeout: 8)); results.tap()
        let row = app.buttons["cloud-pending-" + identifier]
        XCTAssertTrue(row.waitForExistence(timeout: 15)); reveal(row, in: app); row.tap()
        let review = app.buttons["cloud-pending-review"]
        reveal(review, in: app)
        XCTAssertTrue(review.waitForExistence(timeout: 15))
        capture(app, "Unsent Photo Before Explicit Review")
        review.tap()
        XCTAssertTrue(app.descendants(matching: .any)["selected-image-preview"].firstMatch.waitForExistence(timeout: 15))
        let send = app.buttons["send-submit"]
        XCTAssertTrue(send.waitForExistence(timeout: 10)); XCTAssertTrue(send.isEnabled)
        capture(app, "Review Existing Photo With Current Geometry")
        send.tap()
        XCTAssertTrue(app.descendants(matching: .any)["cloud-result-target-a4_land"].firstMatch.waitForExistence(timeout: 35))
        capture(app, "Explicit Review Durable Completion")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Ready for next wake")).firstMatch.exists)
    }
    func testExplicitReviewResultReadOnly() async throws {
        let app = launch()
        try await authorize(app)
        let identifier = try XCTUnwrap(ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_RESULT_ID"])
        app.tabBars.buttons["Activity"].tap()
        let result = app.buttons["cloud-result-" + identifier]
        XCTAssertTrue(result.waitForExistence(timeout: 15)); reveal(result, in: app); result.tap()
        let target = app.descendants(matching: .any)["cloud-result-target-a4_land"]
        XCTAssertTrue(target.waitForExistence(timeout: 15)); reveal(target, in: app)
        XCTAssertTrue(target.label.contains("Ready for next wake"))
        capture(app, "Reviewed Photo Result Restored Without Sending")
    }
    func testPendingInputExpiresWhileDetailOrReviewIsOpen() async throws {
        let app = launch()
        try await authorize(app)
        let identifier = try XCTUnwrap(ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_PENDING_ID"])
        app.tabBars.buttons["Activity"].tap()
        let row = app.buttons["cloud-pending-" + identifier]
        XCTAssertTrue(row.waitForExistence(timeout: 15)); reveal(row, in: app); row.tap()
        let image = app.images["cloud-pending-preview"]
        XCTAssertTrue(image.waitForExistence(timeout: 15))
        if ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_EXPIRY_REVIEW"] == "1" {
            let review = app.buttons["cloud-pending-review"]
            reveal(review, in: app); review.tap()
            XCTAssertTrue(app.descendants(matching: .any)["selected-image-preview"].firstMatch.waitForExistence(timeout: 15))
            let send = app.buttons["send-submit"]
            XCTAssertFalse(send.isEnabled)
            let unavailable = app.buttons["cloud-review-unavailable-a4_removed"]
            reveal(unavailable, in: app); unavailable.tap()
            XCTAssertTrue(send.isEnabled)
            capture(app, "Review Explicitly Deselected Unavailable Target Before Expiry")
        } else { capture(app, "Pending Detail Photo Before Absolute Expiry") }
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !app.buttons["cloud-pending-discard"].exists && !app.buttons["send-submit"].exists
                && !app.images["cloud-pending-preview"].exists
                && !app.descendants(matching: .any)["selected-image-preview"].firstMatch.exists
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 150), .completed)
        XCTAssertFalse(row.exists)
        capture(app, "Absolute Expiry Hid Pending Photo And Actions Without Sending")
    }
    func testExplicitContinueShowsSavedResultAfterPendingDismissal() async throws {
        let app = launch()
        try await authorize(app)
        let identifier = try XCTUnwrap(ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_PENDING_ID"])
        app.tabBars.buttons["Activity"].tap()
        let row = app.buttons["cloud-pending-" + identifier]
        XCTAssertTrue(row.waitForExistence(timeout: 15)); reveal(row, in: app); row.tap()
        XCTAssertTrue(app.images["cloud-pending-preview"].waitForExistence(timeout: 15))
        let next = app.buttons["cloud-pending-continue"]
        reveal(next, in: app); capture(app, "Explicit Continue Before Acceptance"); next.tap()
        let result = app.descendants(matching: .any)["cloud-result-target-a4_land"]
        XCTAssertTrue(result.waitForExistence(timeout: 35)); reveal(result, in: app)
        XCTAssertTrue(result.label.contains("Ready for next wake")); XCTAssertTrue(result.isHittable)
        XCTAssertFalse(app.buttons["cloud-pending-continue"].exists)
        capture(app, "Accepted Result Visible After Pending Sheet Dismissal")
    }
    func testAddCloudFixtureConnectionReadOnly() async throws {
        let app = launch()
        XCTAssertTrue(app.buttons["cloud-device-a4_land"].waitForExistence(timeout: 15))
        app.buttons["root-settings"].firstMatch.tap()
        let choose = app.buttons["Choose Connection"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5)); reveal(choose, in: app); choose.tap()
        try await authorize(app, allowingExisting: false)
        XCTAssertTrue(app.staticTexts["A4 Studio B"].waitForExistence(timeout: 15))
        capture(app, "Additional Fixed Cloud Account Selected")
        app.terminate()
    }
    func testSelectSavedOwnerAReadOnly() {
        let app = launch()
        XCTAssertTrue(app.buttons["cloud-device-a4_land"].waitForExistence(timeout: 15))
        app.buttons["root-settings"].firstMatch.tap()
        let choose = app.buttons["Choose Connection"]
        XCTAssertTrue(choose.waitForExistence(timeout: 5)); choose.tap()
        let savedConnections = app.buttons["open-saved-connections"]
        XCTAssertTrue(savedConnections.waitForExistence(timeout: 5))
        reveal(savedConnections, in: app)
        savedConnections.tap()
        let owner = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'saved-connection-' AND label CONTAINS 'a4_owner_a@example.invalid'")).firstMatch
        XCTAssertTrue(owner.waitForExistence(timeout: 5)); reveal(owner, in: app); owner.tap()
        XCTAssertTrue(app.buttons["cloud-device-a4_land"].waitForExistence(timeout: 15))
        capture(app, "Saved Owner A Selected Without New Authorization")
        app.terminate()
    }
    func testPhotosColdCurrentMediaCommitsFrameAndSendsOnce() async throws {
        let photos = try await openCloudLivePhotoShare(preservingSelectedMedia: true)
        let land = photos.buttons["share-display-cloud:a4_land"]
        for row in photos.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'share-display-cloud:'")).allElementsBoundByIndex
            where row.identifier != land.identifier && row.isSelected {
            reveal(row, in: photos); row.tap()
        }
        reveal(land, in: photos)
        if !land.isSelected { land.tap() }
        let timeline = photos.descendants(matching: .any)["media-frame-timeline"].firstMatch
        if timeline.waitForExistence(timeout: 3) {
            reveal(timeline, in: photos)
            timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).press(forDuration: 0.05,
                thenDragTo: timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5)))
        }
        let send = photos.buttons["share-send"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: send)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        capture(photos, "Final Current Media Composition Before Explicit Send")
        send.tap()
        let result = photos.descendants(matching: .any)["share-cloud-result-a4_land"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 35))
        if ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_EXPECT_UNKNOWN"] == "1" {
            XCTAssertTrue(result.label.contains("Unknown"))
        } else { XCTAssertTrue(result.label.contains("Frame Generated")) }
        capture(photos, "Current Media Durable Result")
        XCTAssertEqual(XCUIApplication().state, .notRunning)
        photos.buttons["share-cloud-done"].tap()
    }
    func testPhotosColdShareLeaveComposerOpen() async throws {
        let photos = try await openCloudLivePhotoShare(preservingSelectedMedia: true)
        let land = photos.buttons["share-display-cloud:a4_land"]
        for row in photos.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'share-display-cloud:'")).allElementsBoundByIndex
            where row.identifier != land.identifier && row.isSelected {
            reveal(row, in: photos); row.tap()
        }
        reveal(land, in: photos)
        if !land.isSelected { land.tap() }
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: photos.buttons["share-send"])
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        capture(photos, "Cold System Composer Ready Before Separate Explicit Send")
    }
    func testRetainedReviewReadOnlyLayout() async throws {
        let app = launch()
        try await authorize(app)
        let identifier = try XCTUnwrap(ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_PENDING_ID"])
        app.tabBars.buttons["Activity"].tap()
        let row = app.buttons["cloud-pending-" + identifier]
        XCTAssertTrue(row.waitForExistence(timeout: 15)); reveal(row, in: app); row.tap()
        let review = app.buttons["cloud-pending-review"]
        reveal(review, in: app); XCTAssertTrue(review.exists); review.tap()
        let unavailable = app.buttons["cloud-review-unavailable-a4_removed"]
        reveal(unavailable, in: app); XCTAssertTrue(unavailable.exists)
        XCTAssertFalse(app.buttons["send-submit"].isEnabled)
        capture(app, "Retained Review Unavailable Target Localized Layout")
    }

    func testClosingRetainedPhotoReviewReturnsToPendingItem() async throws {
        let app = launch()
        try await authorize(app)
        let identifier = try XCTUnwrap(ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_PENDING_ID"])
        app.tabBars.buttons["Activity"].tap()
        let row = app.buttons["cloud-pending-" + identifier]
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        reveal(row, in: app)
        row.tap()

        let review = app.buttons["cloud-pending-review"]
        let close = app.buttons["root-send-close"]
        let preview = app.images["cloud-pending-preview"]
        for _ in 0..<2 {
            reveal(review, in: app)
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                review.exists && review.isEnabled
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
            review.tap()
            XCTAssertTrue(close.waitForExistence(timeout: 10))
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 5), "Close should dismiss Review Photo")
            XCTAssertTrue(preview.waitForExistence(timeout: 5), "Closing must keep the unsent photo")
        }
        capture(app, "Pending Photo After Closing Review")
    }

    func testPhotosColdShareReadOnlyLayout() async throws {
        let photos = try await openCloudLivePhotoShare()
        let send = photos.buttons["share-send"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: send)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 15), .completed)
        capture(photos, "Actual System Share Read Only Layout")
        reveal(photos.buttons["share-display-cloud:a4_land"], in: photos)
        capture(photos, "Actual System Share Targets Read Only Layout")
        photos.buttons["share-cancel"].tap()
    }
    func testAuthorizeCloudFixtureReadOnly() async throws {
        let app = launch()
        try await authorize(app)
        capture(app, "Fresh Fixture Cloud Authorization Ready")
        app.terminate()
    }
    func testShortcutsHostInspect() throws {
        let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
        shortcuts.launch()
        for label in ["Continue", "Not Now"] {
            if shortcuts.buttons[label].waitForExistence(timeout: 2) { shortcuts.buttons[label].tap() }
        }
        print("A4_SHORTCUTS_AX_BEGIN", shortcuts.debugDescription, "A4_SHORTCUTS_AX_END")
        capture(shortcuts, "Actual Shortcuts Host")
    }

    func testMainAppOwnedConcurrentSystemSchedule() async throws {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_CONTROL_DIR"])
        let control = URL(fileURLWithPath: path)
        func publish(_ name: String) throws {
            try Data(String(Date().timeIntervalSince1970).utf8).write(to: control.appending(path: name), options: .atomic)
        }
        func waitFor(_ name: String, seconds: Double) async throws -> Bool {
            let deadline = ContinuousClock.now + .seconds(seconds)
            while ContinuousClock.now < deadline {
                if FileManager.default.fileExists(atPath: control.appending(path: name).path) { return true }
                if FileManager.default.fileExists(atPath: control.appending(path: "abort").path) { return false }
                try await Task.sleep(for: .milliseconds(50))
            }
            return false
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func dismissCurrentPageSuccess() {
            let message = springboard.staticTexts["Frame generated. The physical display update is not confirmed."]
            if message.exists && springboard.buttons["Done"].exists {
                capture(springboard, "Actual Current Page Success Before Continuing Photos")
                springboard.buttons["Done"].tap()
            }
        }
        dismissCurrentPageSuccess()
        let shortcuts = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
        shortcuts.activate()
        let previousError = shortcuts.buttons["OK"]
        if previousError.waitForExistence(timeout: 1) { previousError.tap() }
        XCTAssertTrue(shortcuts.buttons["Play, A4 Cloud Current Page"].waitForExistence(timeout: 10))
        let app = launch()
        XCTAssertTrue(app.buttons["cloud-device-a4_land"].waitForExistence(timeout: 15))
        let refresh = app.scrollViews["cloud-resource-list"]
        XCTAssertTrue(refresh.waitForExistence(timeout: 10))
        let photos = XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow")
        photos.activate()
        let share = photos.buttons["PUOneUpBarButtonItemIdentifierShare"]
        let activity = photos.cells["Tesserae"]
        if !activity.waitForExistence(timeout: 1) {
            let prefix = try XCTUnwrap(ProcessInfo.processInfo.environment["TESSERAE_CLOUD_UI_MEDIA_PREFIX"])
            let source = photos.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
            XCTAssertTrue(source.waitForExistence(timeout: 8))
            if !share.exists { source.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            XCTAssertTrue(share.waitForExistence(timeout: 8)); share.tap()
        }
        XCTAssertTrue(activity.waitForExistence(timeout: 8))
        capture(photos, "Concurrent Schedule Prepared Activity Sheet After App Launch")
        app.activate()
        XCTAssertTrue(refresh.waitForExistence(timeout: 5))
        try await Task.sleep(for: .seconds(2))
        try publish("app-ready")
        let shouldStart = try await waitFor("start-refresh", seconds: 35)
        XCTAssertTrue(shouldStart)
        guard shouldStart else { return }
        refresh.swipeDown()
        try publish("refresh-tapped")
        let shouldOpenShare = try await waitFor("show-photos", seconds: 10)
        XCTAssertTrue(shouldOpenShare, "The external schedule aborted or did not dispatch Share")
        guard shouldOpenShare else { return }
        photos.activate()
        XCTAssertTrue(activity.waitForExistence(timeout: 2))
        let mayOpen = !FileManager.default.fileExists(atPath: control.appending(path: "abort").path)
        XCTAssertTrue(mayOpen, "The authorization overlap window ended before Share could open")
        guard mayOpen else { return }
        activity.tap()
        try publish("share-opened")
        let land = photos.buttons["share-display-cloud:a4_land"]
        let listDeadline = ContinuousClock.now + .seconds(15)
        while !land.exists && ContinuousClock.now < listDeadline {
            dismissCurrentPageSuccess()
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertTrue(land.exists)
        dismissCurrentPageSuccess()
        for row in photos.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'share-display-cloud:'")).allElementsBoundByIndex
            where row.identifier != land.identifier && row.isSelected {
            reveal(row, in: photos); row.tap()
        }
        reveal(land, in: photos)
        if !land.isSelected { land.tap() }
        let send = photos.buttons["share-send"]
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: send)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 10), .completed)
        capture(photos, "Concurrent Refresh Complete Before Explicit Photo Send")
        let joined = FileManager.default.fileExists(atPath: control.appending(path: "joined").path)
        XCTAssertTrue(joined, "Three actual authorization consumers did not join within the fixed cap")
        guard joined else { return }
        send.tap()
        try publish("photo-tapped")
        let result = photos.descendants(matching: .any)["share-cloud-result-a4_land"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 35))
        XCTAssertTrue(result.label.contains("Frame Generated"))
        capture(photos, "Concurrent Refresh Subsequent Photo Generated")
        try await Task.sleep(for: .seconds(45))
        try publish("passive-complete")
    }

    func testConcurrencyShareDispatchAndPassiveBudgetWait() {
        let photos = XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow")
        let send = photos.buttons["share-send"]
        XCTAssertTrue(send.waitForExistence(timeout: 8)); XCTAssertTrue(send.isEnabled)
        send.tap()
        print("A4_CONCURRENCY_SEND_DISPATCHED", Date().timeIntervalSince1970, ProcessInfo.processInfo.systemUptime)
        let elapsed = expectation(description: "Observe the original call beyond its budget without background AX queries")
        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { elapsed.fulfill() }
        wait(for: [elapsed], timeout: 50)
        print("A4_CONCURRENCY_PASSIVE_WAIT_COMPLETED", Date().timeIntervalSince1970)
    }

    func testShortcutsDriver() throws {
        struct Step: Decodable {
            let action: String
            let bundle: String?
            let type: String?
            let label: String?
            let identifier: String?
            let index: Int?
            let text: String?
            let dx: Double?
            let dy: Double?
        }
        let raw = try XCTUnwrap(ProcessInfo.processInfo.environment["TESSERAE_CLOUD_SYSTEM_DRIVER_STEPS"], "Supply explicit owned-simulator steps.")
        let steps = try JSONDecoder().decode([Step].self, from: Data(raw.utf8))
        var app = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
        for (i, step) in steps.enumerated() {
            if let bundle = step.bundle {
                XCTAssertTrue(["com.apple.shortcuts", "com.apple.mobileslideshow", "com.charmmmz.tesseraecompanion", "com.apple.springboard", "com.apple.mobilesafari", "com.apple.Preferences"].contains(bundle))
                app = XCUIApplication(bundleIdentifier: bundle)
            }
            print("A4_SYSTEM_DRIVER_STEP \(i) \(step.action) \(step.label ?? step.identifier ?? "")")
            if step.action == "state" { print("A4_SYSTEM_APP_STATE", step.bundle ?? "current", app.state.rawValue); continue }
            if step.action == "launch" { app.activate(); continue }
            if step.action == "terminate" { app.terminate(); continue }
            if step.action == "capture" { capture(app, step.text ?? "step-\(i)"); continue }
            if step.action == "swipeUp" { app.swipeUp(); continue }
            if step.action == "swipeDown" { app.swipeDown(); continue }
            var query: XCUIElementQuery
            switch step.type {
            case "button": query = app.buttons
            case "textField": query = app.textFields
            case "searchField": query = app.searchFields
            case "cell": query = app.cells
            case "image": query = app.images
            case "staticText": query = app.staticTexts
            case "switch": query = app.switches
            default: query = app.descendants(matching: .any)
            }
            if let label = step.label { query = query.matching(NSPredicate(format: "label == %@", label)) }
            if let identifier = step.identifier { query = query.matching(identifier: identifier) }
            let element = query.element(boundBy: step.index ?? 0)
            if step.action == "notExists" { XCTAssertFalse(element.waitForExistence(timeout: 3)); continue }
            XCTAssertTrue(element.waitForExistence(timeout: 8))
            switch step.action {
            case "tap": element.tap()
            case "press": element.press(forDuration: 1)
            case "coordinateTap": element.coordinate(withNormalizedOffset: CGVector(dx: step.dx ?? 0.5, dy: step.dy ?? 0.5)).tap()
            case "type": element.tap(); element.typeText(step.text ?? "")
            case "focusedType": element.typeText(step.text ?? "")
            case "hittable":
                let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: element)
                XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
            case "exists": break
            default: XCTFail("Unsupported evidence driver action")
            }
        }
        capture(app, "shortcuts-driver-final")
    }
}
