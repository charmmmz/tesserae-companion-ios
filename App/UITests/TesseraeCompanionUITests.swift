import XCTest

extension XCUIApplication {
    @MainActor
    func onboardingShortcut(_ identifier: String) -> XCUIElement {
        let shortcut = buttons[identifier]
        guard shortcut.waitForExistence(timeout: 5) else { return shortcut }
        for _ in 0..<6 where !shortcut.isHittable { swipeUp() }
        return shortcut
    }
}

@MainActor
final class TesseraeCompanionUITests: XCTestCase {
    private var restoreVoiceOverEnabled: Bool?

    override func tearDown() async throws {
#if compiler(>=6.4)
        try await MainActor.run {
            if #available(iOS 27.0, *), let restoreVoiceOverEnabled {
                let service = XCUIDevice.shared.voiceOverService
                if restoreVoiceOverEnabled { try service.enable() } else { try service.disable() }
            }
        }
#endif
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testDashboardLargeTitleCollapsesWhileScrolling() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchArguments += ["-dashboardLayoutMode", "cards"]
        app.launch()
        XCTAssertTrue(app.onboardingShortcut("onboarding-demo").waitForExistence(timeout: 5))
        app.onboardingShortcut("onboarding-demo").tap()
        app.buttons["Dashboards"].firstMatch.tap()

        let title = app.navigationBars.staticTexts["Dashboards"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let largeHeight = title.frame.height
        XCTAssertGreaterThan(largeHeight, 30)
        let expanded = XCTAttachment(screenshot: app.screenshot())
        expanded.name = "Dashboards Large Title"
        expanded.lifetime = .keepAlways
        add(expanded)
        app.scrollViews["dashboard-list"].swipeUp()
        let collapsed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            title.exists && title.frame.height < largeHeight
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [collapsed], timeout: 5), .completed)
        let compact = XCTAttachment(screenshot: app.screenshot())
        compact.name = "Dashboards Collapsed Title"
        compact.lifetime = .keepAlways
        add(compact)
    }

    func testDashboardSearchFindsCollapsedContentAndRestoresGroups() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "0"
        app.launchArguments += ["-dashboardLayoutMode", "cards"]
        app.launch()
        XCTAssertTrue(app.onboardingShortcut("onboarding-demo").waitForExistence(timeout: 3))
        app.onboardingShortcut("onboarding-demo").tap()
        let dashboardsTab = app.buttons["Dashboards"].firstMatch
        XCTAssertTrue(dashboardsTab.waitForExistence(timeout: 3))
        dashboardsTab.tap()
        let group = app.buttons["dashboard-section-toggle-display-picpak-kitchen"]
        XCTAssertTrue(group.waitForExistence(timeout: 3))
        if group.value as? String != "Collapsed" { group.tap() }
        XCTAssertEqual(group.value as? String, "Collapsed")

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap()
        search.typeText("  PANTRY  ")
        let pantry = app.staticTexts["dashboard-title-pantry-display-picpak-kitchen"]
        XCTAssertTrue(pantry.waitForExistence(timeout: 3))
        XCTAssertTrue(pantry.isHittable)
        XCTAssertFalse(app.staticTexts["dashboard-title-photo-frame-display-picpak-kitchen"].exists)
        app.buttons["dashboard-push-pantry-display-picpak-kitchen"].tap()
        let webLink = app.descendants(matching: .any)["dashboard-open-web"]
        XCTAssertTrue(webLink.waitForExistence(timeout: 3))
        XCTAssertTrue(webLink.isHittable)
        XCTAssertEqual(webLink.label, "Open in Tesserae")
        let preview = XCTAttachment(screenshot: app.screenshot())
        preview.name = "Dashboard web shortcut"
        preview.lifetime = .keepAlways
        add(preview)
        app.buttons["Cancel"].firstMatch.tap()
        search.tap()
        search.buttons["Clear text"].tap()
        search.tap()
        search.typeText("NoSuchDashboard")
        XCTAssertTrue(app.descendants(matching: .any)["dashboard-search-empty"].exists)
        search.buttons["Clear text"].tap()
        XCTAssertEqual(group.value as? String, "Collapsed")
    }

    func testOnboardingOffersDiscoveryAndManualConnectionWithoutQR() {
        let app = XCUIApplication()
        let verifiesAppleEntry = ProcessInfo.processInfo.environment["TESSERAE_VERIFY_APPLE_BETA_ENTRY"] == "1"
        if verifiesAppleEntry {
            app.launchEnvironment["TESSERAE_CLOUD_TEST_NAMESPACE"] = UUID().uuidString
            app.launchEnvironment["TESSERAE_UI_TEST_COLOR_SCHEME"] = "light"
        } else {
            app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        }
        app.launch()

        let connectionType = app.segmentedControls["connection-type"]
        XCTAssertTrue(connectionType.waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Tesserae Companion"].exists)
        XCTAssertTrue(connectionType.buttons["Self-Hosted"].isSelected)
        let manualAddress = app.buttons["Enter Server Address"]
        XCTAssertTrue(manualAddress.isHittable)
        let manualAddressHeight = manualAddress.frame.height
        XCTAssertTrue(app.staticTexts["Nearby Tesserae"].exists)
        XCTAssertFalse(app.buttons["cloud-signin"].exists)
        XCTAssertFalse(app.buttons["Scan Pairing QR"].exists)

        let nearby = app.buttons["onboarding-nearby-devices"]
        let demo = app.buttons["onboarding-demo"]
        XCTAssertFalse(app.buttons["onboarding-more"].exists)
        XCTAssertTrue(nearby.isHittable)
        XCTAssertTrue(demo.isHittable)
        XCTAssertEqual(nearby.frame.midY, demo.frame.midY, accuracy: 1)
        XCTAssertGreaterThan(nearby.frame.midY, app.frame.height * 0.85)
        let footerY = nearby.frame.midY
        if !verifiesAppleEntry {
            XCTAssertTrue(app.staticTexts["self-hosted-discovery-empty"].waitForExistence(timeout: 3))
            XCTAssertTrue(app.staticTexts["Check that this device and your server are on the same network."].exists)
            XCTAssertTrue(app.buttons["Refresh nearby Tesserae servers"].isHittable)
            readabilityAttachment(app, "Self-hosted discovery with no servers")
        }

        let brand = app.images["onboarding-brand"]
        let welcomeLogo = brand.frame
        app.buttons["self-hosted-manual-address"].tap()
        let manual = app.navigationBars["Connect Manually"]
        XCTAssertTrue(manual.waitForExistence(timeout: 4))
        XCTAssertTrue(app.textFields["Pairing code"].isHittable)
        XCTAssertLessThan(brand.frame.width, welcomeLogo.width)
        XCTAssertLessThan(brand.frame.midY, welcomeLogo.midY)
        readabilityAttachment(app, "Manual connection with compact logo")
        manual.buttons["Cancel"].tap()
        let restoredLogo = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = brand.frame
            return abs(frame.width - welcomeLogo.width) <= 1 && abs(frame.midY - welcomeLogo.midY) <= 1
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [restoredLogo], timeout: 3), .completed)
        XCTAssertTrue(connectionType.buttons["Self-Hosted"].isSelected)

        connectionType.buttons["Cloud"].tap()
        let email = app.buttons["cloud-signin"]
        XCTAssertTrue(email.waitForExistence(timeout: 3))
        XCTAssertTrue(email.isHittable)
        XCTAssertEqual(email.label, "Continue with Email")
        XCTAssertEqual(email.frame.height, manualAddressHeight, accuracy: 1)
        if verifiesAppleEntry {
            let apple = app.buttons["cloud-signin-apple"]
            XCTAssertTrue(apple.isHittable)
            XCTAssertEqual(apple.frame.minX, email.frame.minX, accuracy: 1)
            XCTAssertEqual(apple.frame.width, email.frame.width, accuracy: 1)
            XCTAssertEqual(apple.frame.height, email.frame.height, accuracy: 1)
            XCTAssertGreaterThanOrEqual(apple.frame.height.rounded(), 44)
            XCTAssertGreaterThanOrEqual(email.frame.height.rounded(), 44)
        }
        XCTAssertTrue(nearby.isHittable)
        XCTAssertTrue(demo.isHittable)
        XCTAssertEqual(nearby.frame.midY, footerY, accuracy: 2)
        XCTAssertFalse(app.buttons["Enter Server Address"].exists)
        XCTAssertFalse(app.buttons["open-saved-connections"].exists)
        readabilityAttachment(app, "Cloud onboarding")
    }

    func testOnboardingAlignsSavedServersWithCloudEmail() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TESSERAE_VERIFY_APPLE_BETA_ENTRY"] == "1",
            "Set TESSERAE_VERIFY_APPLE_BETA_ENTRY=1 to show Apple sign-in.")
        let app = try makeFixtureApp()
        app.launchEnvironment.removeValue(forKey: "TESSERAE_USE_IN_MEMORY_CREDENTIALS")
        app.launchEnvironment["TESSERAE_CLOUD_TEST_NAMESPACE"] = UUID().uuidString
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        connectUsingPrefilledFixtureAddress(in: app)

        let settings = app.buttons["root-settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        app.buttons["local-server-details"].tap()
        let disconnect = app.buttons["disconnect-local-server"]
        XCTAssertTrue(disconnect.waitForExistence(timeout: 5))
        for _ in 0..<3 where !disconnect.isHittable { app.swipeUp() }
        disconnect.tap()

        let savedServers = app.buttons["open-saved-connections"]
        XCTAssertTrue(savedServers.waitForExistence(timeout: 8))
        XCTAssertEqual(savedServers.label, "Saved Servers")
        let savedFrame = savedServers.frame
        XCTAssertLessThan(app.buttons["self-hosted-manual-address"].frame.maxY, savedFrame.minY)
        readabilityAttachment(app, "Self-hosted welcome with saved servers")

        app.segmentedControls["connection-type"].buttons["Cloud"].tap()
        let apple = app.buttons["cloud-signin-apple"]
        let email = app.buttons["cloud-signin"]
        XCTAssertTrue(apple.waitForExistence(timeout: 5))
        XCTAssertTrue(email.isHittable)
        XCTAssertLessThan(apple.frame.maxY, email.frame.minY)
        readabilityAttachment(app, "Cloud welcome with Apple and email")
        XCTAssertEqual(email.frame.minY, savedFrame.minY, accuracy: 0.5)
    }

    func testOfflineRestoreOffersBluetoothAndOtherServers() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_OFFLINE_RESTORE"] = "1"
        app.launchEnvironment["TESSERAE_SERVER_URL"] = "http://127.0.0.1:9"
        app.launchEnvironment["TESSERAE_PAIRING_CODE"] = "123456"
        app.launch()
        let send = app.buttons["root-send-action"]
        let offline = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Server connection issue"), object: send)
        XCTAssertEqual(XCTWaiter.wait(for: [offline], timeout: 10), .completed)
        XCTAssertEqual(send.frame.width, 56, accuracy: 1)
        XCTAssertFalse(app.descendants(matching: .any)["connection-recovery"].firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any)["connection-message-capsule"].firstMatch.exists)
        XCTAssertFalse(app.buttons["Retry"].exists)
        readabilityAttachment(app, "Offline recovery and cached displays")
        send.tap()
        let server = app.buttons["send-display-e1004-desk"]
        XCTAssertTrue(server.waitForExistence(timeout: 5))
        XCTAssertFalse(server.isEnabled)
        XCTAssertFalse(server.isSelected)
        XCTAssertFalse(app.buttons["send-submit"].isEnabled)
        app.buttons["root-send-close"].tap()
        app.buttons["root-settings"].tap()
        let nearby = app.buttons["Nearby Setup & Maintenance"]
        XCTAssertTrue(nearby.waitForExistence(timeout: 5))
        nearby.tap()
        XCTAssertTrue(app.navigationBars["Nearby Displays"].waitForExistence(timeout: 3))
        readabilityAttachment(app, "Offline Bluetooth maintenance")
        app.navigationBars["Nearby Displays"].buttons.element(boundBy: 0).tap()
        app.buttons["choose-connection"].tap()
        XCTAssertTrue(app.navigationBars["Tesserae Connections"].waitForExistence(timeout: 3))
        app.segmentedControls["connection-type"].buttons["Self-Hosted"].tap()
        XCTAssertTrue(app.staticTexts["self-hosted-discovery-empty"].waitForExistence(timeout: 3))
        app.buttons["Enter Server Address"].tap()
        XCTAssertTrue(app.textFields["http://host:port"].waitForExistence(timeout: 3))
        app.buttons["Connect"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 12))
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(app.navigationBars["Connect Manually"].exists)
        XCTAssertTrue(app.buttons["Connect"].isEnabled)
        app.navigationBars["Connect Manually"].buttons["Cancel"].tap()
        app.navigationBars["Tesserae Connections"].buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["choose-connection"].waitForExistence(timeout: 3))
    }

    func testOfflineSendDiscoversBluetoothInTheComposer() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_OFFLINE_RESTORE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_PHOTO"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_SEND_BLUETOOTH"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_COLOR_SCHEME"] = "dark"
        app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let send = app.buttons["root-send-action"]
        let offline = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "服务器连接异常"), object: send)
        XCTAssertEqual(XCTWaiter.wait(for: [offline], timeout: 10), .completed)
        let frame = send.frame
        readabilityAttachment(app, "Server connection issue in Chinese")
        send.tap()
        let target = app.buttons["send-display-picpak-kitchen"]
        XCTAssertTrue(target.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        scrollToButton(target, app: app)
        XCTAssertFalse(target.isSelected)
        target.tap()
        XCTAssertTrue(target.isSelected)
        XCTAssertFalse(app.buttons["send-display-e1004-desk"].isEnabled)
        readabilityAttachment(app, "Offline Bluetooth selection in Chinese")
        app.buttons["root-send-close"].tap()
        XCTAssertTrue(send.waitForExistence(timeout: 3))
        XCTAssertEqual(send.frame, frame)
        readabilityAttachment(app, "Offline badge on the Send button")
    }

    func testOnboardingOffersBluetoothWithoutPairing() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 4))
        XCTAssertEqual(nearby.label, "Nearby Devices")
        let demo = app.onboardingShortcut("onboarding-demo")
        XCTAssertTrue(demo.exists)
        XCTAssertEqual(nearby.frame.width, demo.frame.width, accuracy: 1)
        XCTAssertGreaterThanOrEqual(nearby.frame.height.rounded(), 44)
        XCTAssertGreaterThanOrEqual(demo.frame.height.rounded(), 44)
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        let brand = app.images["onboarding-brand"]
        let welcomeLogo = brand.frame
        nearby.tap()
        let page = app.navigationBars["Nearby Devices"]
        XCTAssertTrue(page.waitForExistence(timeout: 4))
        XCTAssertLessThan(brand.frame.width, welcomeLogo.width)
        XCTAssertLessThan(brand.frame.midY, welcomeLogo.midY)
        assertNearbyEmptyLayout(in: app, logo: brand)
        readabilityAttachment(app, "Nearby devices page")
        page.buttons.firstMatch.tap()
        XCTAssertTrue(nearby.isHittable)
        let restoredLogo = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = brand.frame
            return abs(frame.width - welcomeLogo.width) <= 1 && abs(frame.midY - welcomeLogo.midY) <= 1
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [restoredLogo], timeout: 3), .completed)
    }

    func testSettingsSummaryAndDestinations() throws {
        let app = try launchFixtureConnectedApp(savedConnections: true)
        app.buttons["root-settings"].firstMatch.tap()
        let details = app.buttons["local-server-details"]
        let chooser = app.buttons["choose-connection"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertTrue(chooser.isHittable)
        XCTAssertFalse(details.frame.intersects(chooser.frame))
        XCTAssertGreaterThanOrEqual(chooser.frame.height, 44)
        XCTAssertFalse(app.buttons["clear-local-activity"].exists)
        readabilityAttachment(app, "Settings paper overview")
        app.navigationBars["Settings"].swipeDown()
        XCTAssertTrue(details.isHittable)
        details.tap()
        let bar = app.navigationBars["Server Details"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        bar.swipeDown()
        XCTAssertTrue(bar.exists)
        let disconnect = app.buttons["disconnect-local-server"]
        let unpair = app.buttons["unpair-local-server"]
        for _ in 0..<3 where !unpair.isHittable { app.swipeUp() }
        XCTAssertTrue(disconnect.isHittable)
        XCTAssertTrue(unpair.isHittable)
        XCTAssertEqual(disconnect.frame.minX, unpair.frame.minX, accuracy: 1)
        XCTAssertEqual(disconnect.frame.width, unpair.frame.width, accuracy: 1)
        XCTAssertGreaterThanOrEqual(disconnect.frame.height, 44)
        XCTAssertGreaterThanOrEqual(unpair.frame.height, 44)
        XCTAssertLessThanOrEqual(disconnect.frame.maxY, unpair.frame.minY)
        readabilityAttachment(app, "Settings server details")
        unpair.tap()
        let confirmation = app.alerts["Unpair This Server?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 4))
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(disconnect.isHittable)
        bar.buttons.firstMatch.tap()

        for (id, title) in [("settings-reminders", "Reminders"), ("settings-health", "Health"),
                            ("settings-local-activity", "Local Activity"), ("settings-about", "About Tesserae")] {
            let item = app.buttons[id]
            XCTAssertTrue(item.waitForExistence(timeout: 4))
            for _ in 0..<3 where !item.isHittable { app.swipeUp() }
            item.tap()
            let bar = app.navigationBars[title]
            XCTAssertTrue(bar.waitForExistence(timeout: 5))
            if id == "settings-local-activity" {
                app.buttons["clear-local-activity"].tap()
                app.alerts["Clear Local Activity?"].buttons["Cancel"].tap()
                XCTAssertTrue(bar.exists)
            }
            readabilityAttachment(app, "Settings " + title)
            let retention = app.buttons["personal-data-retention"]
            if id == "settings-reminders", retention.exists {
                for _ in 0..<3 where !retention.isHittable { app.swipeUp() }
                retention.tap()
                let sheet = app.navigationBars["Retention"]
                XCTAssertTrue(sheet.waitForExistence(timeout: 4))
                XCTAssertTrue(app.buttons["1 day"].isEnabled)
                readabilityAttachment(app, "Settings retention choices")
                app.buttons["1 day"].tap()
                XCTAssertTrue(sheet.waitForNonExistence(timeout: 3))
                XCTAssertTrue(retention.label.contains("1 day"))
            }
            bar.buttons.firstMatch.tap()
        }
    }

    func testServerActionsRemainReachableWithAccessibilityText() throws {
        let app = try makeFixtureApp(savedConnections: true)
        app.launchEnvironment["TESSERAE_UI_TEST_COLOR_SCHEME"] = "dark"
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        connectUsingPrefilledFixtureAddress(in: app)
        let settings = app.buttons["root-settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        let server = app.buttons["local-server-details"]
        XCTAssertTrue(server.waitForExistence(timeout: 5))
        server.tap()
        XCTAssertTrue(app.navigationBars["Server Details"].waitForExistence(timeout: 5))
        let unpair = app.buttons["unpair-local-server"]
        for _ in 0..<6 where !unpair.isHittable { app.swipeUp() }
        XCTAssertTrue(unpair.isHittable)
        XCTAssertTrue(app.buttons["disconnect-local-server"].isHittable)
        readabilityAttachment(app, "Server actions large text")
        unpair.tap()
        let cancel = app.alerts["Unpair This Server?"].buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 4))
        cancel.tap()
        XCTAssertTrue(unpair.isHittable)
    }

    func testSettingsChineseServerDetails() throws {
        let app = try makeFixtureApp(savedConnections: true)
        app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let local = app.segmentedControls["connection-type"].buttons["自建"]
        XCTAssertTrue(local.waitForExistence(timeout: 5))
        local.tap()
        app.buttons["输入服务器地址"].tap()
        app.buttons["连接"].tap()
        let settings = app.buttons["root-settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        let details = app.buttons["local-server-details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["choose-connection"].isHittable)
        readabilityAttachment(app, "Settings Chinese light")
        details.tap()
        XCTAssertTrue(app.navigationBars["服务器详情"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["unpair-local-server"].exists)
        readabilityAttachment(app, "Settings server Chinese light")
        app.navigationBars["服务器详情"].buttons.firstMatch.tap()
        app.buttons["choose-connection"].tap()
        let current = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'saved-connection-'")).firstMatch
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertTrue(current.isSelected)
        readabilityAttachment(app, "Saved connections Chinese light")
        app.buttons["add-connection"].tap()
        XCTAssertTrue(app.segmentedControls["connection-type"].waitForExistence(timeout: 4))
        app.navigationBars["添加连接"].buttons.firstMatch.tap()
        current.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 4))

        for (id, title, sharingNote) in [
            ("settings-health", "健康", "仅向当前服务器发送所选摘要。"),
            ("settings-reminders", "提醒事项", "仅向当前服务器发送所选列表中的未完成事项。"),
        ] {
            app.buttons[id].tap()
            let bar = app.navigationBars[title]
            XCTAssertTrue(bar.waitForExistence(timeout: 4))
            let info = app.buttons["同步详情"]
            if app.buttons["personal-data-retention"].exists {
                XCTAssertTrue(info.isHittable)
                let privacy = app.staticTexts["服务器只保留最新快照。历史记录和显示屏可能保留旧画面。"]
                let sharing = app.staticTexts[sharingNote]
                XCTAssertFalse(sharing.exists)
                XCTAssertFalse(privacy.exists)
                readabilityAttachment(app, "Settings Chinese " + title)
                info.tap()
                XCTAssertTrue(sharing.waitForExistence(timeout: 3))
                XCTAssertTrue(privacy.waitForExistence(timeout: 3))
                readabilityAttachment(app, "Sync details Chinese " + title)
                info.tap()
                XCTAssertTrue(sharing.waitForNonExistence(timeout: 3))
                XCTAssertTrue(privacy.waitForNonExistence(timeout: 3))
            }
            bar.buttons.firstMatch.tap()
        }
    }

    func testSettingsChineseAccessibilityUsesSeparateActions() {
        let app = readabilityApp()
        app.launch()
        let demo = app.onboardingShortcut("onboarding-demo")
        XCTAssertTrue(demo.waitForExistence(timeout: 5))
        for _ in 0..<4 where !demo.isHittable { app.swipeUp() }
        demo.tap()
        let settings = app.buttons["root-settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        let server = app.buttons["local-server-details"]
        let chooser = app.buttons["choose-connection"]
        XCTAssertTrue(server.waitForExistence(timeout: 5))
        XCTAssertTrue(chooser.isHittable)
        XCTAssertGreaterThanOrEqual(chooser.frame.minY, server.frame.maxY)
        readabilityAttachment(app, "Settings Chinese dark accessibility")
        chooser.tap()
        XCTAssertTrue(app.segmentedControls["connection-type"].waitForExistence(timeout: 5))
    }

    func testNearbyLayoutsMatchFromWelcomeAndSettings() throws {
        let app = try makeFixtureApp()
        app.launchEnvironment["TESSERAE_UI_TEST_COLOR_SCHEME"] = "dark"
        app.launch()

        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 5))
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        let welcomePage = app.navigationBars["Nearby Devices"]
        XCTAssertTrue(welcomePage.waitForExistence(timeout: 5))
        let onboardingLogo = app.images["onboarding-brand"]
        assertNearbyEmptyLayout(in: app, logo: onboardingLogo)
        let welcomeLogo = onboardingLogo.frame
        readabilityAttachment(app, "Nearby devices from welcome")
        welcomePage.buttons.firstMatch.tap()

        connectUsingPrefilledFixtureAddress(in: app)
        let settings = app.buttons["root-settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        let settingsPage = app.navigationBars["Settings"]
        XCTAssertTrue(settingsPage.waitForExistence(timeout: 5))
        app.buttons["Nearby Setup & Maintenance"].tap()
        let nearbyPage = app.navigationBars["Nearby Displays"]
        XCTAssertTrue(nearbyPage.waitForExistence(timeout: 5))
        let settingsLogo = app.images["nearby-brand"]
        XCTAssertTrue(settingsLogo.exists)
        assertNearbyEmptyLayout(in: app, logo: settingsLogo)
        XCTAssertEqual(settingsLogo.frame.width, welcomeLogo.width, accuracy: 1)
        XCTAssertEqual(settingsLogo.frame.midX, welcomeLogo.midX, accuracy: 1)
        readabilityAttachment(app, "Nearby displays from settings")
        nearbyPage.buttons.firstMatch.tap()
        XCTAssertTrue(settingsPage.waitForExistence(timeout: 5))
        app.buttons["settings-known-networks"].tap()
        XCTAssertTrue(app.navigationBars["Known Networks"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No known networks"].exists)
        XCTAssertTrue(app.staticTexts["Networks appear here after you connect a nearby display."].exists)
        readabilityAttachment(app, "Known Networks empty")
    }

    private func assertNearbyEmptyLayout(in app: XCUIApplication, logo: XCUIElement) {
        let empty = app.staticTexts["No displays found"]
        XCTAssertTrue(empty.waitForExistence(timeout: 4))
        let content = app.scrollViews["nearby-displays-content"]
        let maintenance = app.buttons["nearby-maintenance-guide"]
        XCTAssertTrue(maintenance.isHittable)
        XCTAssertFalse(app.buttons["Known Networks"].isHittable)
        XCTAssertEqual(empty.frame.midX, content.frame.midX, accuracy: 1)
        let halfLogoHeaderHeight = content.frame.minY - logo.frame.midY
        XCTAssertEqual(empty.frame.midY, content.frame.midY - halfLogoHeaderHeight, accuracy: 12)
        XCTAssertGreaterThan(maintenance.frame.midX, logo.frame.midX)
        XCTAssertLessThan(maintenance.frame.midY, logo.frame.midY)
        XCTAssertGreaterThanOrEqual(maintenance.frame.width.rounded(), 44)
        XCTAssertGreaterThanOrEqual(maintenance.frame.height.rounded(), 44)
        XCTAssertFalse(app.staticTexts["Find nearby displays over Bluetooth to set them up or service them."].exists)
        let emptyCenterY = empty.frame.midY

        let hold = app.staticTexts["Hold Refresh for 3 s or PicPak for 10 s."]
        let release = app.staticTexts["Release before 20 s."]
        XCTAssertFalse(hold.exists)
        XCTAssertFalse(release.exists)
        maintenance.tap()
        XCTAssertTrue(hold.waitForExistence(timeout: 3))
        XCTAssertTrue(release.isHittable)
        XCTAssertFalse(app.buttons["Close"].exists)
        let guideFrame = hold.frame
        release.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: hold.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        XCTAssertTrue(hold.isHittable)
        XCTAssertEqual(hold.frame.midY, guideFrame.midY, accuracy: 1)
        readabilityAttachment(app, "Maintenance Mode guide")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap()
        XCTAssertTrue(hold.waitForNonExistence(timeout: 3))
        XCTAssertEqual(empty.frame.midY, emptyCenterY, accuracy: 1)
    }

    func testPicPakMaintenanceShowsRefreshSpeedsAndConfirmsSelection() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryL"]
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 4))
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        let device = app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch
        XCTAssertTrue(device.waitForExistence(timeout: 3))
        XCTAssertFalse(device.label.localizedCaseInsensitiveContains("Maintenance Mode"))
        XCTAssertFalse(device.staticTexts["Maintenance mode"].exists)
        readabilityAttachment(app, "Nearby maintenance device")
        device.tap()
        app.buttons["Continue"].tap()
        let scan = app.buttons["Scan Code"]
        let code = app.buttons["Enter 6-Digit Code"]
        assertVerificationButtonsMatch(scan, code)
        XCTAssertLessThanOrEqual(scan.frame.height.rounded(), 56)
        readabilityAttachment(app, "Verify Display buttons")
        code.tap()
        XCTAssertTrue(app.navigationBars["Maintenance"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["nearby-change-server"].exists)

        let speed = app.buttons["nearby-refresh-speed"]
        XCTAssertTrue(speed.waitForExistence(timeout: 3))
        XCTAssertTrue(speed.isHittable)
        XCTAssertEqual(speed.value as? String, "5 s")
        let initial = XCTAttachment(screenshot: app.screenshot())
        initial.name = "PicPak Bluetooth Refresh Speed"
        initial.lifetime = .keepAlways
        add(initial)

        speed.tap()
        XCTAssertTrue(app.buttons["5 s"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["10 s"].exists)
        XCTAssertTrue(app.buttons["Native"].exists)
        XCTAssertFalse(app.buttons["Chroma 16 (~30 s)"].exists)
        let options = XCTAttachment(screenshot: app.screenshot())
        options.name = "PicPak Refresh Speed Options"
        options.lifetime = .keepAlways
        add(options)
        app.buttons["10 s"].tap()

        let saved = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@ AND isEnabled == true", "10 s"),
            object: speed
        )
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 3), .completed)
        XCTAssertTrue(app.navigationBars["Maintenance"].exists)
        let confirmed = XCTAttachment(screenshot: app.screenshot())
        confirmed.name = "PicPak Refresh Speed Confirmed"
        confirmed.lifetime = .keepAlways
        add(confirmed)

        let details = app.buttons["nearby-technical-details"]
        for _ in 0..<3 where !details.isHittable { app.swipeUp() }
        details.tap()
        XCTAssertTrue(app.staticTexts["Firmware"].waitForExistence(timeout: 2))
        let reset = app.buttons["nearby-reset-options"]
        for _ in 0..<4 where !reset.isHittable { app.swipeUp() }
        reset.tap()
        XCTAssertTrue(app.navigationBars["Reset Options"].waitForExistence(timeout: 3))
        app.buttons["Clear Wi-Fi Settings"].tap()
        let confirmation = app.sheets["Clear this display's Wi-Fi settings?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        if confirmation.buttons["Cancel"].exists {
            confirmation.buttons["Cancel"].tap()
        } else {
            // iOS can anchor the confirmation as a popover with no Cancel row.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.85)).tap()
        }
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Factory Reset"].isEnabled)
    }

    func testPicPakChangesToSelfHostedOverSavedWiFiAndCanRetryRejectedCode() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_LOCAL_PAIRING"] = "1"
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 5))
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        app.buttons["Continue"].tap()
        app.buttons["Enter 6-Digit Code"].tap()
        XCTAssertTrue(app.navigationBars["Maintenance"].waitForExistence(timeout: 4))

        let changeServer = app.buttons["nearby-change-server"]
        for _ in 0..<3 where !changeServer.isHittable { app.swipeUp() }
        XCTAssertTrue(changeServer.isHittable)
        readabilityAttachment(app, "PicPak Bluetooth Maintenance with Change Server")
        changeServer.tap()
        let submit = app.buttons["nearby-submit-server-change"]
        XCTAssertTrue(submit.waitForExistence(timeout: 4))
        XCTAssertFalse(submit.isEnabled)
        let address = app.textFields["nearby-server-url"]
        address.tap()
        address.typeText("http://new.example.com:8765")
        let pairing = app.secureTextFields["nearby-server-pairing-code"]
        pairing.tap()
        pairing.typeText("654321")
        for _ in 0..<3 where !submit.isHittable { app.swipeUp() }
        submit.tap()
        let rejected = app.alerts["Unable to Continue"]
        XCTAssertTrue(rejected.waitForExistence(timeout: 4))
        XCTAssertTrue(rejected.staticTexts["The server refused the pairing code."].exists)
        rejected.buttons["OK"].tap()
        XCTAssertTrue(app.navigationBars["Change Server"].exists)
        pairing.tap()
        pairing.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "123456")
        for _ in 0..<3 where !submit.isHittable { app.swipeUp() }
        submit.tap()
        XCTAssertTrue(app.staticTexts["Server Saved"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["The display paired with the new server and is restarting."].exists)
    }

    func testPicPakManualModeHidesNetworkSettingsUntilAutomaticIsRestored() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_LOCAL_PAIRING"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_SAVED_BLUETOOTH_PHOTO"] = "1"
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 5))
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        app.buttons["Continue"].tap()
        app.buttons["Enter 6-Digit Code"].tap()
        XCTAssertTrue(app.navigationBars["Maintenance"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["nearby-change-server"].exists)
        XCTAssertFalse(app.buttons["Repair or Change Wi-Fi"].exists)
        let details = app.buttons["nearby-technical-details"]
        XCTAssertTrue(details.waitForExistence(timeout: 3))
        details.tap()
        XCTAssertTrue(app.staticTexts["Firmware"].exists)
        XCTAssertFalse(app.staticTexts["Wi-Fi"].exists)
        XCTAssertFalse(app.staticTexts["IP Address"].exists)
        XCTAssertFalse(app.staticTexts["Signal"].exists)
        details.tap()
        let reset = app.buttons["nearby-reset-options"]
        for _ in 0..<3 where !reset.isHittable { app.swipeUp() }
        reset.tap()
        XCTAssertTrue(app.buttons["Factory Reset"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Clear Wi-Fi Settings"].exists)
        app.navigationBars["Reset Options"].buttons.firstMatch.tap()
        let mode = app.buttons["nearby-screen-mode"]
        for _ in 0..<3 where !mode.isHittable { app.swipeDown() }
        mode.tap()
        app.buttons["Automatic (Wi-Fi)"].tap()
        XCTAssertTrue(app.buttons["Repair or Change Wi-Fi"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["nearby-change-server"].exists)
    }

    func testE1003ChangesWiFiContentAgainstFixtureServer() throws {
        let app = try makeFixtureApp()
        app.launchEnvironment["TESSERAE_UI_TEST_E1003_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_UNIFIED_BLE"] = "1"
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        connectUsingPrefilledFixtureAddress(in: app)
        let settings = app.buttons["root-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        app.buttons["Nearby Setup & Maintenance"].tap()
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        app.buttons["Continue"].tap()
        app.buttons["Enter 6-Digit Code"].tap()

        let connection = app.buttons["nearby-screen-mode"]
        let content = app.buttons["nearby-display-mode"]
        XCTAssertTrue(content.waitForExistence(timeout: 5))
        let panel = app.descendants(matching: .any)["nearby-native-panel"].firstMatch
        XCTAssertEqual(panel.value as? String, "Bedroom Controls")
        XCTAssertEqual(connection.value as? String, "Automatic (Wi-Fi)")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "E1003 Connection and Wi-Fi Content"
        shot.lifetime = .keepAlways
        add(shot)
        func select(_ option: String, in picker: XCUIElement) {
            // Target the visible value. XCTest can lose the row's default hit point after a menu closes.
            picker.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
            let item = app.buttons[option]
            XCTAssertTrue(item.waitForExistence(timeout: 3))
            item.tap()
        }
        let original = try XCTUnwrap(content.value as? String)
        for choice in [original == "Native Screen" ? "Photo Frame" : "Native Screen", original] {
            select(choice, in: content)
            let saved = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "value == %@ AND isEnabled == true", choice), object: content)
            XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 5), .completed)
            XCTAssertEqual(connection.value as? String, "Automatic (Wi-Fi)")
        }
        select("Manual (Bluetooth)", in: connection)
        let photoHelp = app.staticTexts["nearby-bluetooth-photo-help"]
        XCTAssertTrue(photoHelp.waitForExistence(timeout: 4))
        XCTAssertEqual(connection.value as? String, "Manual (Bluetooth)")
        XCTAssertFalse(content.exists)
        XCTAssertFalse(panel.exists)
        XCTAssertFalse(app.buttons["Repair or Change Wi-Fi"].exists)
        XCTAssertFalse(app.buttons["nearby-change-server"].exists)
        XCTAssertTrue(app.buttons["nearby-technical-details"].exists)
        XCTAssertTrue(app.buttons["nearby-reset-options"].exists)
        let manual = XCTAttachment(screenshot: app.screenshot())
        manual.name = "E1003 Manual Bluetooth Maintenance"
        manual.lifetime = .keepAlways
        add(manual)

        select("Automatic (Wi-Fi)", in: connection)
        XCTAssertTrue(content.waitForExistence(timeout: 5))
        XCTAssertFalse(photoHelp.exists)
        XCTAssertEqual(content.value as? String, original)
        XCTAssertEqual(panel.value as? String, "Bedroom Controls")
        XCTAssertTrue(app.buttons["Repair or Change Wi-Fi"].exists)
        XCTAssertTrue(app.buttons["nearby-change-server"].exists)
    }

    func testE1003MaintenanceCanChangeServerAndCancelWithoutLosingWiFiRepair() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_E1003_BLE"] = "1"
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 5))
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        app.buttons["Continue"].tap()
        app.buttons["Enter 6-Digit Code"].tap()
        XCTAssertTrue(app.navigationBars["Maintenance"].waitForExistence(timeout: 4))

        XCTAssertTrue(app.staticTexts["nearby-photo-firmware-required"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["nearby-screen-mode"].exists)
        XCTAssertFalse(app.buttons["nearby-display-mode"].exists)
        XCTAssertTrue(app.staticTexts["Native Screen requires E1003 firmware 1.69.0 or later."].exists)
        let changeServer = app.buttons["nearby-change-server"]
        for _ in 0..<3 where !changeServer.isHittable { app.swipeUp() }
        changeServer.tap()
        let next = app.buttons["nearby-server-continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 3))
        XCTAssertFalse(next.isEnabled)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Repair or Change Wi-Fi"].exists)
        changeServer.tap()

        let address = app.textFields["nearby-server-url"]
        XCTAssertTrue(address.waitForExistence(timeout: 3))
        address.tap()
        address.typeText("https://new.example.com:8443\n")
        let pairing = app.secureTextFields["nearby-server-pairing-code"]
        pairing.tap()
        pairing.typeText("123456")
        XCTAssertTrue(next.isEnabled)
        for _ in 0..<3 where !next.isHittable { app.swipeUp() }
        let destination = XCTAttachment(screenshot: app.screenshot())
        destination.name = "E1003 Change Server Destination"
        destination.lifetime = .keepAlways
        add(destination)
        next.tap()

        XCTAssertTrue(app.staticTexts["https://new.example.com:8443"].waitForExistence(timeout: 3))
        let password = app.secureTextFields["Wi-Fi password"]
        for _ in 0..<3 where !password.isHittable { app.swipeUp() }
        password.tap()
        password.typeText("example-password")
        let save = app.buttons["Change Server"]
        for _ in 0..<3 where !save.isHittable { app.swipeUp() }
        save.tap()
        XCTAssertTrue(app.staticTexts["Server Saved"].waitForExistence(timeout: 4))
    }

    func testE1003ServerChangeChineseLargeTextAndWiFiOnlyRepair() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_E1003_BLE"] = "1"
        app.launchArguments += [
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL",
        ]
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 5))
        for _ in 0..<4 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        app.buttons["继续"].tap()
        app.buttons["输入 6 位验证码"].tap()
        let changeServer = app.buttons["nearby-change-server"]
        XCTAssertTrue(changeServer.waitForExistence(timeout: 4))
        for _ in 0..<4 where !changeServer.isHittable { app.swipeUp() }
        changeServer.tap()
        XCTAssertTrue(app.navigationBars["更改服务器"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.textFields["nearby-server-url"].label, "服务器地址")
        XCTAssertEqual(app.secureTextFields["nearby-server-pairing-code"].label, "设备配对码")
        let next = app.buttons["nearby-server-continue"]
        for _ in 0..<4 where !next.isHittable { app.swipeUp() }
        XCTAssertTrue(next.isHittable)
        XCTAssertFalse(next.isEnabled)
        let destination = XCTAttachment(screenshot: app.screenshot())
        destination.name = "E1003 Change Server Chinese Large Text"
        destination.lifetime = .keepAlways
        add(destination)
        app.buttons["取消"].tap()

        let repair = app.buttons["修复或更换 Wi-Fi"]
        for _ in 0..<4 where !repair.isHittable { app.swipeUp() }
        repair.tap()
        XCTAssertFalse(app.buttons["编辑服务器"].exists)
        app.buttons["Home Wi-Fi"].tap()
        let password = app.secureTextFields["Wi-Fi 密码"]
        for _ in 0..<4 where !password.isHittable { app.swipeUp() }
        password.tap()
        password.typeText("example-password")
        let save = app.buttons["连接显示屏"]
        for _ in 0..<4 where !save.isHittable { app.swipeUp() }
        save.tap()
        XCTAssertTrue(app.staticTexts["显示屏已连接"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["服务器已保存"].exists)

        app.buttons["完成"].tap()
        app.navigationBars["附近设备"].buttons.firstMatch.tap()
        app.onboardingShortcut("onboarding-demo").tap()
        let settings = app.buttons["root-settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        let networks = app.buttons["settings-known-networks"]
        XCTAssertTrue(networks.waitForExistence(timeout: 4))
        for _ in 0..<4 where !networks.isHittable { app.swipeUp() }
        networks.tap()
        XCTAssertTrue(app.navigationBars["已知网络"].waitForExistence(timeout: 4))
        let knownNetwork = app.buttons["Home Wi-Fi"]
        XCTAssertTrue(knownNetwork.waitForExistence(timeout: 4))
        XCTAssertTrue(knownNetwork.isHittable)
        XCTAssertFalse(app.staticTexts["已保存密码"].exists)
        XCTAssertFalse(app.buttons["管理 Home Wi-Fi"].exists)
        readabilityAttachment(app, "Known Networks list")
        knownNetwork.tap()
        let forgetAlert = app.alerts["忘记此网络？"]
        XCTAssertTrue(forgetAlert.waitForExistence(timeout: 3))
        forgetAlert.buttons["取消"].tap()
        XCTAssertTrue(knownNetwork.isHittable)

        let list = app.descendants(matching: .any)["known-networks-list"].firstMatch
        let rowY = (knownNetwork.frame.midY - list.frame.minY) / list.frame.height
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: rowY))
        let end = list.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: rowY))
        start.press(forDuration: 0.04, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        let forget = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "忘记")).firstMatch
        XCTAssertTrue(forget.waitForExistence(timeout: 4))
        forget.tap()
        XCTAssertTrue(knownNetwork.waitForNonExistence(timeout: 4))
    }

    func testPicPakScreenModeSavesAndAuthorizesThisPhone() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 5))
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        app.buttons["Continue"].tap()
        app.buttons["Enter 6-Digit Code"].tap()
        let mode = app.buttons["nearby-screen-mode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 4))
        XCTAssertEqual(mode.value as? String, "Automatic (Wi-Fi)")
        mode.tap()
        app.buttons["Manual (Bluetooth)"].tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "Manual (Bluetooth)"), object: mode
        )], timeout: 3), .completed)
        XCTAssertFalse(app.buttons["Allow This Device"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "PicPak Manual Bluetooth Mode"; shot.lifetime = .keepAlways; add(shot)
        mode.tap()
        app.buttons["Automatic (Wi-Fi)"].tap()
        XCTAssertEqual(mode.value as? String, "Automatic (Wi-Fi)")
    }

    func testStickyMaintenanceIdentifiesBeforeConnection() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_STICKY_BLE"] = "1"
        app.launch()
        app.onboardingShortcut("onboarding-nearby-devices").tap()
        let row = app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.staticTexts["Seeed Studio · reTerminal Sticky"].exists)
        row.tap()
        let badge = app.descendants(matching: .any)["display-hardware-seeedStudio"].firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 3))
        XCTAssertEqual(badge.label, "Seeed Studio, reTerminal Sticky")
        XCTAssertTrue(app.staticTexts["Maintenance Mode"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Sticky Maintenance Before Connection"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testNewPicPakHardwareCodeIdentifiesBeforeConnection() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_CODE_20"] = "1"
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 5))
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        let badge = app.descendants(matching: .any)["display-hardware-picPak"].firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 3))
        XCTAssertTrue(badge.label.contains("PicPak 4.2"))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "PicPak Code 20 Before Connection"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["Continue"].tap()
        app.buttons["Enter 6-Digit Code"].tap()
        XCTAssertTrue(app.buttons["nearby-screen-mode"].waitForExistence(timeout: 4))
    }

    func testPicPakMaintenanceAutomaticallyMarksMatchingServerDisplay() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 5))
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        let initialBadge = app.descendants(matching: .any)["display-hardware-picPak"].firstMatch
        XCTAssertTrue(initialBadge.waitForExistence(timeout: 3))
        XCTAssertTrue(initialBadge.label.contains("PicPak 4.2"))
        XCTAssertFalse(app.staticTexts["Custom display"].exists)
        app.buttons["Continue"].tap()
        app.buttons["Enter 6-Digit Code"].tap()
        let mode = app.buttons["nearby-screen-mode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 4))
        mode.tap()
        app.buttons["Manual (Bluetooth)"].tap()
        XCTAssertEqual(mode.value as? String, "Manual (Bluetooth)")
        app.buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars["Nearby Devices"].waitForExistence(timeout: 4))
        app.navigationBars["Nearby Devices"].buttons.firstMatch.tap()
        // Reopening a known device uses its remembered model before reconnecting.
        nearby.tap()
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        let knownBadge = app.descendants(matching: .any)["display-hardware-picPak"].firstMatch
        XCTAssertTrue(knownBadge.waitForExistence(timeout: 3))
        XCTAssertTrue(knownBadge.label.contains("PicPak 4.2"))
        app.buttons["Close"].tap()
        app.navigationBars["Nearby Devices"].buttons.firstMatch.tap()
        let demo = app.onboardingShortcut("onboarding-demo")
        XCTAssertTrue(demo.waitForExistence(timeout: 4))
        for _ in 0..<3 where !demo.isHittable { app.swipeUp() }
        demo.tap()
        let display = app.buttons["display-card-picpak-kitchen"]
        XCTAssertTrue(display.waitForExistence(timeout: 8))
        XCTAssertTrue(display.label.contains("Bluetooth Mode"))
        XCTAssertTrue(app.staticTexts["Bluetooth"].exists)
        XCTAssertTrue(app.staticTexts["Wi-Fi"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'dBm'")).firstMatch.exists)
        let connectionLabels = XCTAttachment(screenshot: app.screenshot())
        connectionLabels.name = "Bluetooth and Wi-Fi Connection Labels"
        connectionLabels.lifetime = .keepAlways
        add(connectionLabels)
        display.tap()
        XCTAssertFalse(app.staticTexts["Mode Confirmed"].exists)
        XCTAssertFalse(app.staticTexts["Last Bluetooth Battery"].exists)
        XCTAssertFalse(app.buttons["bluetooth-record-link-picpak-kitchen"].exists)
        let details = app.buttons["display-device-details-picpak-kitchen"]
        for _ in 0..<3 where !details.isHittable { app.swipeUp() }
        details.tap()
        XCTAssertEqual(details.value as? String, "Expanded")
        let firmware = app.staticTexts["display-firmware-picpak-kitchen"]
        XCTAssertTrue(firmware.waitForExistence(timeout: 3))
        XCTAssertEqual(firmware.label, "0.9.3")
        XCTAssertFalse(app.buttons["bluetooth-record-link-picpak-kitchen"].exists)
        XCTAssertFalse(app.buttons["Forget Bluetooth Record"].exists)
        app.swipeUp()
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Automatic MAC Association and Compact Details"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testConfirmedWiFiRestoresServerPreviewWithoutANewServerImage() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_SAVED_BLUETOOTH_PHOTO"] = "1"
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 5))
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        app.buttons["Continue"].tap()
        app.buttons["Enter 6-Digit Code"].tap()
        let mode = app.buttons["nearby-screen-mode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 4))
        XCTAssertEqual(mode.value as? String, "Manual (Bluetooth)")
        mode.tap()
        app.buttons["Automatic (Wi-Fi)"].tap()
        XCTAssertEqual(mode.value as? String, "Automatic (Wi-Fi)")
        app.buttons["Close"].tap()
        app.navigationBars["Nearby Devices"].buttons.firstMatch.tap()
        let demo = app.onboardingShortcut("onboarding-demo")
        XCTAssertTrue(demo.waitForExistence(timeout: 4))
        for _ in 0..<3 where !demo.isHittable { app.swipeUp() }
        demo.tap()
        let display = app.buttons["display-card-picpak-kitchen"]
        XCTAssertTrue(display.waitForExistence(timeout: 8))
        XCTAssertFalse(display.label.contains("Bluetooth Mode"))
        let cardPreview = app.descendants(matching: .any)["display-preview-picpak-kitchen"].firstMatch
        XCTAssertTrue(cardPreview.exists)
        XCTAssertNotEqual(cardPreview.label, "Last Bluetooth Send")
        display.tap()
        let detailPreview = app.descendants(matching: .any)["display-detail-preview-picpak-kitchen"].firstMatch
        XCTAssertTrue(detailPreview.waitForExistence(timeout: 3))
        XCTAssertNotEqual(detailPreview.label, "Last Bluetooth Send")
        XCTAssertFalse(app.buttons["bluetooth-record-link-picpak-kitchen"].exists)
        XCTAssertFalse(app.buttons["Forget Bluetooth Record"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Confirmed WiFi Uses Server Preview"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testPicPakPhotoSessionOpensSendSheetAndReceivesImage() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_PHOTO"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_CONNECTION_DELAY_MS"] = "6000"
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 5))
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        let originalNearbyTitleFrame = app.navigationBars["Nearby Devices"].frame
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        let invitation = app.staticTexts["Ready to Receive"]
        XCTAssertTrue(invitation.waitForExistence(timeout: 4))
        XCTAssertFalse(app.navigationBars["Send to PicPak"].exists)
        XCTAssertFalse(app.buttons["ble-send-photo"].exists)
        XCTAssertGreaterThan(invitation.frame.minY, app.frame.height / 2)
        let invitationShot = XCTAttachment(screenshot: app.screenshot())
        invitationShot.name = "PicPak Photo Invitation"; invitationShot.lifetime = .keepAlways; add(invitationShot)
        app.buttons["ble-photo-start"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["ble-photo-status"].waitForExistence(timeout: 3))
        let connectingShot = XCTAttachment(screenshot: app.screenshot())
        connectingShot.name = "PicPak Centered Connection"; connectingShot.lifetime = .keepAlways; add(connectingShot)
        XCTAssertTrue(app.navigationBars["Send to PicPak"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.navigationBars["Maintenance"].exists)
        XCTAssertTrue(app.buttons["ble-change-photo"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.staticTexts["Image Fit"].exists)
        let deviceInfo = app.buttons["ble-photo-device-info"]
        XCTAssertTrue(deviceInfo.exists)
        XCTAssertTrue(app.staticTexts["Battery: 65%"].exists)
        let voltage = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "3.90 V")).firstMatch
        XCTAssertFalse(voltage.exists)
        deviceInfo.tap()
        XCTAssertTrue(voltage.waitForExistence(timeout: 2))
        deviceInfo.tap()
        XCTAssertTrue(app.staticTexts["Refresh speed: 5 s"].exists)
        deviceInfo.tap()
        let infoShot = XCTAttachment(screenshot: app.screenshot())
        infoShot.name = "PicPak Photo Device Info"; infoShot.lifetime = .keepAlways; add(infoShot)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Manual (Bluetooth)"))
            .firstMatch.waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "0.9.3"))
            .firstMatch.exists)
        deviceInfo.tap()
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "PicPak Bluetooth Photo Sheet"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["ble-send-photo"].tap()
        let progress = app.buttons["send-progress-button"]
        XCTAssertTrue(progress.waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["ble-send-photo"].exists)
        XCTAssertTrue(progress.label.contains("%"))
        XCTAssertTrue(progress.label.contains("Tesserae-A1B2C3"))
        let progressShot = XCTAttachment(screenshot: app.screenshot())
        progressShot.name = "Nearby transfer progress"; progressShot.lifetime = .keepAlways; add(progressShot)
        let nearbyNavigation = app.navigationBars["Nearby Devices"]
        XCTAssertEqual(nearbyNavigation.frame.minY, originalNearbyTitleFrame.minY, accuracy: 1)
        XCTAssertEqual(nearbyNavigation.frame.height, originalNearbyTitleFrame.height, accuracy: 1)
        XCTAssertFalse(progress.frame.intersects(nearbyNavigation.buttons["Back"].frame))
        XCTAssertTrue(progress.isHittable)
        let progressFrame = progress.frame
        XCTAssertGreaterThan(progressFrame.midY, app.frame.midY)
        XCTAssertGreaterThan(progressFrame.midX, app.frame.midX)
        let confirmation = app.descendants(matching: .any)["ble-photo-sent"].firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 12))
        let confirmationFrame = confirmation.frame
        let navigationFrame = app.navigationBars["Nearby Devices"].frame
        XCTAssertEqual(navigationFrame.minY, originalNearbyTitleFrame.minY, accuracy: 1)
        XCTAssertEqual(navigationFrame.height, originalNearbyTitleFrame.height, accuracy: 1)
        XCTAssertEqual(confirmationFrame.midY, progressFrame.midY, accuracy: 1)
        XCTAssertEqual(confirmationFrame.midX, progressFrame.midX, accuracy: 1)
        let geometry = XCTAttachment(string: "capsule=\(confirmationFrame)\nnavigationBefore=\(originalNearbyTitleFrame)\nnavigationDuring=\(navigationFrame)")
        geometry.name = "Bluetooth Receipt Capsule Geometry"; geometry.lifetime = .keepAlways; add(geometry)
        XCTAssertFalse(app.buttons["ble-send-photo"].exists)
        XCTAssertTrue(confirmation.label.contains("Tesserae-A1B2C3"))
        let completionShot = XCTAttachment(screenshot: app.screenshot())
        completionShot.name = "PicPak Sent Confirmation"; completionShot.lifetime = .keepAlways; add(completionShot)
        XCTAssertFalse(app.staticTexts["Sending photo…"].exists)
        XCTAssertTrue(app.navigationBars["Nearby Devices"].waitForExistence(timeout: 4))
        app.navigationBars["Nearby Devices"].buttons.firstMatch.tap()
        let demo = app.onboardingShortcut("onboarding-demo")
        XCTAssertTrue(demo.waitForExistence(timeout: 4))
        for _ in 0..<3 where !demo.isHittable { app.swipeUp() }
        demo.tap()
        let display = app.buttons["display-card-picpak-kitchen"]
        XCTAssertTrue(display.waitForExistence(timeout: 8))
        display.tap()
        // The full MAC associates the BLE record without opening the advanced picker.
        XCTAssertFalse(app.buttons["bluetooth-record-link-picpak-kitchen"].exists)
        let savedPreview = app.descendants(matching: .any)["display-detail-preview-picpak-kitchen"].firstMatch
        let savedPhotoShown = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND label == %@", "Last Bluetooth Send"),
            object: savedPreview
        )
        XCTAssertEqual(XCTWaiter.wait(for: [savedPhotoShown], timeout: 4), .completed)
        XCTAssertFalse(app.staticTexts["Mode Confirmed"].exists)
        XCTAssertFalse(app.staticTexts["Last Bluetooth Battery"].exists)
        XCTAssertFalse(app.staticTexts["Bluetooth Record"].exists)
        let savedShot = XCTAttachment(screenshot: app.screenshot())
        savedShot.name = "Linked Bluetooth Display Record"; savedShot.lifetime = .keepAlways; add(savedShot)
        app.navigationBars["Kitchen"].buttons.firstMatch.tap()
        XCTAssertTrue(display.waitForExistence(timeout: 4))
        XCTAssertTrue(display.label.contains("Bluetooth Mode"))
        let cardShot = XCTAttachment(screenshot: app.screenshot())
        cardShot.name = "Bluetooth Mode Display Card"; cardShot.lifetime = .keepAlways; add(cardShot)
    }

    func testPicPakChromaMaintenanceRequiresManualModeAndConfirmsSelection() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_CHROMA16"] = "A"
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 5))
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        app.buttons["Continue"].tap()
        app.buttons["Enter 6-Digit Code"].tap()
        let mode = app.buttons["nearby-screen-mode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 4))
        mode.tap()
        app.buttons["Manual (Bluetooth)"].tap()
        let speed = app.buttons["nearby-refresh-speed"]
        XCTAssertTrue(speed.waitForExistence(timeout: 4))
        speed.tap()
        app.buttons["Chroma 16 (~30 s)"].tap()
        let saved = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@ AND isEnabled == true", "Chroma 16 (~30 s)"), object: speed)
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 4), .completed)
        XCTAssertFalse(app.staticTexts["Fast refresh may cause ghosting."].exists)
        let profile = app.buttons["ble-chroma-profile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 4))
        XCTAssertEqual(profile.value as? String, "Profile A")
        profile.tap()
        app.buttons["Profile C"].tap()
        XCTAssertEqual(profile.value as? String, "Profile C")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Chroma 16 manual display mode"; shot.lifetime = .keepAlways; add(shot)
        mode.tap()
        app.buttons["Automatic (Wi-Fi)"].tap()
        XCTAssertTrue(profile.waitForNonExistence(timeout: 4))
        mode.tap()
        app.buttons["Manual (Bluetooth)"].tap()
        XCTAssertTrue(profile.waitForExistence(timeout: 4))
        XCTAssertEqual(profile.value as? String, "Profile C")
    }

    func testPicPakChromaPhotoUsesDefaultProfileAndRecoversDroppedPacket() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_PHOTO"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_AUTO_DISCOVERY"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_FAST_PHOTO"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DROP_PHOTO_PACKET"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_CHROMA16"] = "A"
        app.launch()
        XCTAssertTrue(app.buttons["ble-photo-start"].waitForExistence(timeout: 5))
        app.buttons["ble-photo-start"].tap()
        XCTAssertTrue(app.buttons["ble-send-photo"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["ble-chroma-profile"].exists)
        app.buttons["ble-send-photo"].tap()
        let confirmation = app.descendants(matching: .any)["ble-photo-sent"].firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 120))
        XCTAssertTrue(confirmation.label.contains("已接收"))
    }

    func testNearbyDisconnectOffersEditingWithoutResending() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_PHOTO"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_AUTO_DISCOVERY"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PHOTO_DISCONNECT"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["ble-photo-start"].waitForExistence(timeout: 5))
        app.buttons["ble-photo-start"].tap()
        let send = app.buttons["ble-send-photo"]
        XCTAssertTrue(send.waitForExistence(timeout: 8))
        let canvas = app.descendants(matching: .any)["ble-photo-image"]
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        start.press(forDuration: 0, thenDragTo: start.withOffset(CGVector(dx: 20, dy: 0)))
        let reset = app.buttons["send-framing-reset"]
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: reset)
        waitForExpectations(timeout: 4)
        send.tap()
        XCTAssertTrue(send.waitForNonExistence(timeout: 2))
        let edit = app.buttons["Edit Photo"]
        XCTAssertTrue(edit.waitForExistence(timeout: 8))
        XCTAssertGreaterThan(edit.frame.midY, app.frame.midY)
        let failure = XCTAttachment(screenshot: app.screenshot())
        failure.name = "Bluetooth transfer recovery"; failure.lifetime = .keepAlways; add(failure)
        XCTAssertFalse(app.descendants(matching: .any)["ble-photo-sent"].firstMatch.exists)
        edit.tap()
        let reconnect = app.buttons["ble-photo-reconnect"]
        XCTAssertTrue(reconnect.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["ble-change-photo"].exists)
        XCTAssertTrue(reset.isEnabled, "Returning to the selected still must preserve the crop.")
        XCTAssertFalse(send.exists)
        reconnect.tap()
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        XCTAssertTrue(send.isEnabled)
        XCTAssertFalse(app.buttons["send-progress-button"].exists)
    }

    func testPicPakFastPhotoResynchronizesAfterAMissingPacket() {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_PHOTO"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_AUTO_DISCOVERY"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_FAST_PHOTO"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DROP_PHOTO_PACKET"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PHOTO_MAX_WRITE"] = "90"
        app.launch()
        XCTAssertTrue(app.buttons["ble-photo-start"].waitForExistence(timeout: 4))
        app.buttons["ble-photo-start"].tap()
        XCTAssertTrue(app.buttons["ble-send-photo"].waitForExistence(timeout: 8))
        app.buttons["ble-send-photo"].tap()
        let confirmation = app.descendants(matching: .any)["ble-photo-sent"].firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["ble-send-photo"].exists)
        XCTAssertTrue(confirmation.label.contains("已接收"))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "PicPak Sent Confirmation Chinese"; shot.lifetime = .keepAlways; add(shot)
        XCTAssertFalse(app.staticTexts["Sending photo…"].exists)
    }

    func testUnifiedMaintenanceOffersModeWithoutPicPakRefreshControls() {
        assertUnifiedMaintenanceOffersMode(e1003: false)
    }

    func testE1003PhotoFirmwareOffersModeWithoutPicPakRefreshControls() {
        assertUnifiedMaintenanceOffersMode(e1003: true)
    }

    private func assertUnifiedMaintenanceOffersMode(e1003: Bool) {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_UNIFIED_BLE"] = "1"
        if e1003 { app.launchEnvironment["TESSERAE_UI_TEST_E1003_BLE"] = "1" }
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 5))
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        app.buttons["Continue"].tap()
        app.buttons["Enter 6-Digit Code"].tap()
        let mode = app.buttons["nearby-screen-mode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["nearby-refresh-speed"].exists)
        mode.tap()
        app.buttons["Manual (Bluetooth)"].tap()
        let saved = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@ AND isEnabled == true", "Manual (Bluetooth)"), object: mode)
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 4), .completed)
        XCTAssertFalse(app.buttons["Allow This Device"].exists)
        XCTAssertTrue(app.staticTexts["nearby-bluetooth-photo-help"].exists)
        XCTAssertFalse(app.buttons["Repair or Change Wi-Fi"].exists)
        XCTAssertFalse(app.buttons["nearby-change-server"].exists)
        XCTAssertFalse(app.staticTexts["Connect to this display’s self-hosted server to choose its Wi-Fi content."].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = e1003 ? "E1003 Bluetooth Mode Authorization" : "Unified Bluetooth Mode Authorization"
        shot.lifetime = .keepAlways; add(shot)
    }

    func testUnreadablePhotoModeCanRestoreAutomaticWithoutFactoryReset() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_UNIFIED_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_CORRUPT_PHOTO_MODE"] = "1"
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 5))
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        app.buttons["Continue"].tap()
        app.buttons["Enter 6-Digit Code"].tap()
        let restore = app.buttons["nearby-restore-automatic"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["nearby-screen-mode"].exists)
        restore.tap()
        let mode = app.buttons["nearby-screen-mode"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        XCTAssertEqual(mode.value as? String, "Automatic (Wi-Fi)")
        XCTAssertFalse(restore.exists)
    }

    func testUnifiedPhotoSessionUsesNegotiatedPortraitPanelAndReceivesFrame() {
        assertUnifiedPhotoSessionReceivesFrame(e1003: false)
    }

    func testE1003PhotoSessionUsesNegotiatedGrayLandscapePanelAndReceivesFrame() {
        assertUnifiedPhotoSessionReceivesFrame(e1003: true)
    }

    func testUnifiedPhotoWindowRecoversWhenAllFirstWindowACKsAreLost() {
        assertUnifiedPhotoSessionReceivesFrame(e1003: false, dropACKs: true)
    }

    private func assertUnifiedPhotoSessionReceivesFrame(e1003: Bool, dropACKs: Bool = false) {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_UNIFIED_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_UNIFIED_PHOTO"] = "1"
        if e1003 { app.launchEnvironment["TESSERAE_UI_TEST_E1003_BLE"] = "1" }
        if dropACKs { app.launchEnvironment["TESSERAE_UI_TEST_DROP_PHOTO_ACKS"] = "1" }
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 5))
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        XCTAssertTrue(app.buttons["ble-photo-start"].waitForExistence(timeout: 4))
        app.buttons["ble-photo-start"].tap()
        XCTAssertTrue(app.navigationBars["Send Photo over Bluetooth"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["Send to PicPak"].exists)
        XCTAssertTrue(app.staticTexts["Battery: 65%"].exists)
        let resolution = app.descendants(matching: .any)["ble-photo-resolution"].firstMatch
        XCTAssertTrue(resolution.waitForExistence(timeout: 3))
        if e1003 {
            XCTAssertTrue(resolution.label.contains("1872") || resolution.label.contains("1,872"))
            XCTAssertTrue(resolution.label.contains("1404") || resolution.label.contains("1,404"))
        } else {
            XCTAssertTrue(resolution.label.contains("1600") || resolution.label.contains("1,600"))
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = e1003 ? "E1003 Negotiated Gray Bluetooth Photo Editor" : "E1004 Negotiated Bluetooth Photo Editor"
        shot.lifetime = .keepAlways; add(shot)
        app.buttons["ble-send-photo"].tap()
        let confirmation = app.descendants(matching: .any)["ble-photo-sent"].firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 45))
        XCTAssertFalse(app.buttons["ble-send-photo"].exists)
        XCTAssertTrue(confirmation.label.contains("Tesserae-A1B2C3"))
        let completionShot = XCTAttachment(screenshot: app.screenshot())
        completionShot.name = e1003 ? "E1003 Sent Confirmation" : "E1004 Sent Confirmation"
        completionShot.lifetime = .keepAlways; add(completionShot)
        XCTAssertFalse(app.staticTexts["Sending photo…"].exists)
    }

    func testPicPakPhotoDiscoveryWaitsForSendAndRespondsToShortDrag() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_PHOTO"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_AUTO_DISCOVERY"] = "1"
        app.launch()
        XCTAssertTrue(app.buttons["ble-photo-start"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["ble-send-photo"].exists)
        app.buttons["Close"].tap()
        XCTAssertFalse(app.buttons["ble-photo-start"].exists)

        // Dismissing an invitation still allows a deliberate selection from Nearby Displays.
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        for _ in 0..<3 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        XCTAssertTrue(app.buttons["ble-photo-start"].waitForExistence(timeout: 3))
        app.buttons["ble-photo-start"].tap()
        let canvas = app.descendants(matching: .any)["ble-photo-image"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 4))
        let originalFrame = canvas.frame
        let reset = app.buttons["send-framing-reset"]
        XCTAssertFalse(reset.isEnabled)
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        start.press(forDuration: 0, thenDragTo: start.withOffset(CGVector(dx: 8, dy: 0)))
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: reset)
        waitForExpectations(timeout: 4)
        XCTAssertEqual(canvas.frame.minY, originalFrame.minY, accuracy: 1)
        XCTAssertEqual(canvas.frame.height, originalFrame.height, accuracy: 1)
        // The shared editor hides its controls briefly while finishing a crop gesture.
        expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: reset)
        waitForExpectations(timeout: 4)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "PicPak Short Crop Drag"; shot.lifetime = .keepAlways; add(shot)
        let fitToggle = app.buttons["photo-fit-toggle"]
        fitToggle.tap()
        XCTAssertFalse(reset.exists)
        XCTAssertTrue(fitToggle.exists)
        fitToggle.tap()
        XCTAssertTrue(reset.isEnabled, "Returning to Fill must retain the manual crop.")
        reset.tap()
        XCTAssertFalse(reset.isEnabled)
    }

    func testDemoGalleryBrowsesFoldersAndHandsPhotoToSend() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_AUTO_FRAMING"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "0"
        app.launchEnvironment["TESSERAE_UI_TEST_GALLERY_GRID_MODE"] = "square"
        // Start above the phone's three-column minimum so a pinch can change density.
        app.launchEnvironment["TESSERAE_UI_TEST_GALLERY_GRID_COLUMNS"] = "5"
        app.launch()

        XCTAssertTrue(
            app.segmentedControls["connection-type"].waitForExistence(timeout: 3)
        )
        app.onboardingShortcut("onboarding-demo").tap()

        let galleryTab = app.tabBars.firstMatch.buttons["Library"]
        XCTAssertTrue(galleryTab.waitForExistence(timeout: 3))
        galleryTab.tap()

        let family = app.buttons["gallery-folder-folder_family"]
        let archive = app.buttons["gallery-folder-folder_archive"]
        XCTAssertTrue(family.waitForExistence(timeout: 3))
        XCTAssertTrue(archive.exists)
        XCTAssertTrue(app.buttons["gallery-create-folder"].exists)

        let foldersScreenshot = XCTAttachment(screenshot: app.screenshot())
        foldersScreenshot.name = "Gallery Folders"
        foldersScreenshot.lifetime = .keepAlways
        add(foldersScreenshot)

        family.tap()
        let image = app.buttons["gallery-image-image_family_01"]
        XCTAssertTrue(image.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["gallery-add-photos"].exists)
        XCTAssertTrue(app.buttons["gallery-grid-options"].exists)

        let squareFrame = image.frame
        XCTAssertEqual(squareFrame.width, squareFrame.height, accuracy: 1)

        let gridScreenshot = XCTAttachment(screenshot: app.screenshot())
        gridScreenshot.name = "Gallery Square Photo Grid"
        gridScreenshot.lifetime = .keepAlways
        add(gridScreenshot)

        let photoGrid = app.descendants(matching: .any)
            .matching(identifier: "gallery-photo-grid").firstMatch
        XCTAssertTrue(photoGrid.exists)
        let gridFrame = photoGrid.frame
        let folderScroll = app.scrollViews["gallery-folder-scroll"]
        XCTAssertTrue(folderScroll.exists)
        folderScroll.pinch(withScale: 2, velocity: 1)
        let gridZoomed = XCTNSPredicateExpectation(
            predicate: NSPredicate { evaluated, _ in
                guard let element = evaluated as? XCUIElement else { return false }
                return element.frame.height > gridFrame.height * 1.5
            },
            object: photoGrid
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [gridZoomed], timeout: 2),
            .completed
        )
        XCTAssertFalse(
            app.descendants(matching: .any)[
                "gallery-photo-page-image_family_01"
            ].exists
        )

        app.buttons["gallery-grid-options"].tap()
        let aspectRatioGrid = app.buttons["Aspect Ratio Grid"]
        XCTAssertTrue(aspectRatioGrid.waitForExistence(timeout: 2))
        aspectRatioGrid.tap()

        let aspectFrameExpectation = XCTNSPredicateExpectation(
            predicate: NSPredicate { evaluated, _ in
                guard let element = evaluated as? XCUIElement else { return false }
                let frame = element.frame
                guard frame.width > 0, frame.height > 0 else { return false }
                return abs(frame.width / frame.height - 0.75) < 0.05
            },
            object: image
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [aspectFrameExpectation], timeout: 2),
            .completed
        )
        XCTAssertTrue(image.isHittable)

        let aspectScreenshot = XCTAttachment(screenshot: app.screenshot())
        aspectScreenshot.name = "Gallery Aspect Ratio Grid"
        aspectScreenshot.lifetime = .keepAlways
        add(aspectScreenshot)

        image.tap()

        let firstPage = app.descendants(matching: .any)[
            "gallery-photo-page-image_family_01"
        ]
        XCTAssertTrue(firstPage.waitForExistence(timeout: 3))
        XCTAssertTrue(
            app.staticTexts["gallery-photo-position-image_family_01"].exists
        )

        firstPage.swipeLeft()
        let secondPage = app.descendants(matching: .any)[
            "gallery-photo-page-image_family_02"
        ]
        XCTAssertTrue(secondPage.waitForExistence(timeout: 3))
        XCTAssertTrue(secondPage.isHittable)

        let previewScreenshot = XCTAttachment(screenshot: app.screenshot())
        previewScreenshot.name = "Gallery Paged Photo Preview"
        previewScreenshot.lifetime = .keepAlways
        add(previewScreenshot)

        let secondPreview = app.buttons[
            "gallery-image-preview-image_family_02"
        ]
        XCTAssertTrue(secondPreview.waitForExistence(timeout: 3))
        secondPreview.tap()

        let immersive = app.descendants(matching: .any)["gallery-immersive-view"]
        XCTAssertTrue(immersive.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["gallery-immersive-close"].exists)
        XCTAssertFalse(app.staticTexts["gallery-immersive-position"].exists)
        let secondImmersivePhoto = app.descendants(matching: .any)[
            "gallery-immersive-photo-image_family_02"
        ]
        XCTAssertTrue(secondImmersivePhoto.waitForExistence(timeout: 3))
        let restingFrame = secondImmersivePhoto.frame
        let start = immersive.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 60)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(immersive.exists)
        XCTAssertTrue(secondImmersivePhoto.wait(for: \.frame, toEqual: restingFrame, timeout: 2))
        secondImmersivePhoto.pinch(withScale: 2, velocity: 1)
        XCTAssertNotEqual(secondImmersivePhoto.value as? String, "1.00×")
        XCTAssertTrue(secondImmersivePhoto.isHittable)
        XCTAssertFalse(
            app.descendants(matching: .any)[
                "gallery-immersive-photo-image_family_03"
            ].isHittable
        )
        secondImmersivePhoto.pinch(withScale: 0.5, velocity: -1)
        if secondImmersivePhoto.value as? String != "1.00×" {
            secondImmersivePhoto.doubleTap()
        }
        let zoomReset = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "1.00×"),
            object: secondImmersivePhoto
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [zoomReset], timeout: 2),
            .completed
        )

        secondImmersivePhoto.swipeLeft()
        let thirdImmersivePhoto = app.descendants(matching: .any)[
            "gallery-immersive-photo-image_family_03"
        ]
        XCTAssertTrue(thirdImmersivePhoto.waitForExistence(timeout: 3))
        XCTAssertTrue(thirdImmersivePhoto.isHittable)
        let renderedPhoto = app.images["gallery-immersive-photo-image_family_03"]
        XCTAssertTrue(renderedPhoto.waitForExistence(timeout: 3))
        XCTAssertEqual(renderedPhoto.label, "Photo")

        let immersiveScreenshot = XCTAttachment(screenshot: app.screenshot())
        immersiveScreenshot.name = "Gallery Immersive Photo"
        immersiveScreenshot.lifetime = .keepAlways
        add(immersiveScreenshot)

        immersive.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            .press(
                forDuration: 0.05,
                thenDragTo: immersive.coordinate(
                    withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)
                )
            )
        let immersiveDismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: immersive
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [immersiveDismissed], timeout: 2),
            .completed
        )
        XCTAssertTrue(app.buttons["gallery-image-preview-image_family_03"].waitForExistence(timeout: 3))

        let sendImage = app.buttons["gallery-send-image"]
        XCTAssertTrue(sendImage.waitForExistence(timeout: 3))
        sendImage.tap()
        XCTAssertTrue(
            app.buttons["send-change-photo"].waitForExistence(timeout: 3)
        )
        XCTAssertTrue(app.buttons["Send to Displays"].exists)
        let framingAuto = app.buttons["send-auto-framing"]
        XCTAssertTrue(framingAuto.waitForExistence(timeout: 4))
        XCTAssertEqual(framingAuto.value as? String, "Adjusted")
        XCTAssertEqual(app.staticTexts["send-framing-zoom"].label, "2.0×")
    }

    func testDemoGalleryFolderLoadingLabelStaysReadable() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "3000"
        app.launch()

        XCTAssertTrue(
            app.segmentedControls["connection-type"].waitForExistence(timeout: 3)
        )
        app.onboardingShortcut("onboarding-demo").tap()

        let galleryTab = app.tabBars.firstMatch.buttons
            .matching(identifier: "Library").firstMatch
        XCTAssertTrue(galleryTab.waitForExistence(timeout: 8))
        galleryTab.tap()

        let family = app.buttons["gallery-folder-folder_family"]
        XCTAssertTrue(family.waitForExistence(timeout: 8))
        family.tap()

        let loadingLabel = app.staticTexts["Loading Photos…"]
        XCTAssertTrue(loadingLabel.waitForExistence(timeout: 1))
        XCTAssertGreaterThan(loadingLabel.frame.width, 80)
        XCTAssertLessThan(loadingLabel.frame.height, 40)
    }

    func testDemoGalleryUploadStartsCollapsedAndOpensDetailsOnTap() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "0"
        app.launch()
        app.onboardingShortcut("onboarding-demo").tap()
        XCTAssertTrue(app.navigationBars["Displays"].waitForExistence(timeout: 5))
        let originalNavigationFrame = app.navigationBars["Displays"].frame
        let originalSendFrame = app.buttons["root-send-action"].frame
        let originalCardFrame = app.buttons["display-card-e1004-desk"].frame
        readabilityAttachment(app, "Gallery Layout Without Message")
        app.terminate()
        app.launchEnvironment["TESSERAE_UI_TEST_GALLERY_UPLOAD_CAPSULE"] = "1"
        app.launch()

        XCTAssertTrue(
            app.segmentedControls["connection-type"].waitForExistence(timeout: 3)
        )
        app.onboardingShortcut("onboarding-demo").tap()

        let upload = app.buttons["gallery-upload-button"]
        XCTAssertTrue(upload.waitForExistence(timeout: 3))
        XCTAssertEqual(upload.label, "Uploading 2 of 5")
        XCTAssertFalse(app.buttons["gallery-upload-capsule"].exists)
        XCTAssertFalse(app.navigationBars["Upload Details"].exists)
        let sendAction = app.buttons["root-send-action"]
        XCTAssertTrue(sendAction.isHittable)
        XCTAssertEqual(upload.frame.maxX, sendAction.frame.minX - 10, accuracy: 1)
        XCTAssertEqual(upload.frame.midY, sendAction.frame.midY, accuracy: 1)
        readabilityAttachment(app, "Gallery Upload Preview")
        XCTAssertTrue(upload.wait(for: \.frame.size.width, toEqual: 48, timeout: 5))
        XCTAssertEqual(upload.frame.height, 48, accuracy: 1)
        XCTAssertEqual(upload.frame.maxX, sendAction.frame.minX - 10, accuracy: 1)
        XCTAssertEqual(upload.frame.midY, sendAction.frame.midY, accuracy: 1)
        XCTAssertEqual(sendAction.frame.minY, originalSendFrame.minY, accuracy: 1)
        XCTAssertEqual(sendAction.frame.minX, originalSendFrame.minX, accuracy: 1)
        let navigationFrame = app.navigationBars["Displays"].frame
        XCTAssertEqual(navigationFrame.minY, originalNavigationFrame.minY, accuracy: 1)
        XCTAssertEqual(navigationFrame.height, originalNavigationFrame.height, accuracy: 1)
        XCTAssertEqual(app.buttons["display-card-e1004-desk"].frame.minY, originalCardFrame.minY, accuracy: 1)
        XCTAssertLessThanOrEqual(upload.frame.maxY, app.tabBars.firstMatch.frame.minY)
        readabilityAttachment(app, "Gallery Upload Circles")
        sendAction.tap()
        XCTAssertTrue(app.buttons["root-send-close"].waitForExistence(timeout: 3))
        app.buttons["root-send-close"].tap()
        XCTAssertTrue(upload.waitForExistence(timeout: 2))
        upload.tap()

        XCTAssertTrue(
            app.navigationBars["Upload Details"].waitForExistence(timeout: 3)
        )
        XCTAssertTrue(app.staticTexts["family"].exists)
        XCTAssertTrue(app.staticTexts["2 of 5 finished"].exists)
        let detailsScreenshot = XCTAttachment(screenshot: app.screenshot())
        detailsScreenshot.name = "Upload details paper background"
        detailsScreenshot.lifetime = .keepAlways
        add(detailsScreenshot)
        app.buttons["Done"].tap()
        XCTAssertTrue(upload.waitForExistence(timeout: 2))
        app.buttons["root-settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
        app.buttons["Done"].tap()
    }

    func testDisplayManufacturerBadges() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_COLOR_SCHEME"] = "light"
        app.launch()

        assertDisplayManufacturerBadges(in: app, screenshotName: "Light Manufacturer Badges")
    }

    func testDisplayManufacturerBadgesInDarkMode() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_COLOR_SCHEME"] = "dark"
        app.launch()

        assertDisplayManufacturerBadges(in: app, screenshotName: "Dark Manufacturer Badges")
    }

    private func assertDisplayManufacturerBadges(
        in app: XCUIApplication,
        screenshotName: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(
            app.segmentedControls["connection-type"].waitForExistence(timeout: 3),
            file: file,
            line: line
        )
        app.onboardingShortcut("onboarding-demo").tap()

        XCTAssertTrue(
            app.staticTexts["Kitchen"].waitForExistence(timeout: 3),
            file: file,
            line: line
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["display-hardware-picPak"].exists,
            file: file,
            line: line
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["display-hardware-seeedStudio"].exists,
            file: file,
            line: line
        )
        XCTAssertFalse(app.staticTexts["picpak"].exists, file: file, line: line)
        XCTAssertFalse(
            app.staticTexts["reterminal_e1004"].exists,
            file: file,
            line: line
        )

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = screenshotName
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testDemoActivityUsesCompactPreviewCards() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_COLOR_SCHEME"] = "dark"
        app.launch()

        XCTAssertTrue(
            app.segmentedControls["connection-type"].waitForExistence(timeout: 3)
        )
        app.onboardingShortcut("onboarding-demo").tap()
        app.tabBars.firstMatch.buttons["Activity"].tap()

        let historyStatus = app.descendants(matching: .any)[
            "history-status-history-demo-photo"
        ]
        let historyPreview = app.descendants(matching: .any)[
            "history-preview-history-demo-photo"
        ]
        let historyResend = app.buttons[
            "history-resend-history-demo-photo"
        ]
        XCTAssertTrue(historyStatus.waitForExistence(timeout: 3))
        XCTAssertEqual(historyStatus.label, "Ready for Display")
        XCTAssertEqual(
            app.descendants(matching: .any)[
                "history-status-history-demo-dashboard"
            ].label,
            "Action Sent"
        )
        XCTAssertTrue(historyPreview.exists)
        XCTAssertFalse(historyResend.exists)
        assertPreview(
            historyPreview,
            hasAspectRatio: 1_200.0 / 1_600.0
        )
        assertPreview(
            app.descendants(matching: .any)[
                "history-preview-history-demo-dashboard"
            ],
            hasAspectRatio: 800.0 / 480.0
        )

        let sharedPhotoTitle = app.staticTexts["Shared Photo"].firstMatch
        XCTAssertGreaterThan(
            historyPreview.frame.minX,
            sharedPhotoTitle.frame.maxX
        )
        XCTAssertLessThan(historyStatus.frame.midX, historyPreview.frame.minX)
        let historyCard = app.buttons["history-card-history-demo-photo"]
        let photoTarget = historyCard.staticTexts["Desk"]
        XCTAssertLessThanOrEqual(sharedPhotoTitle.frame.maxY, photoTarget.frame.minY)
        XCTAssertLessThanOrEqual(photoTarget.frame.maxY, historyStatus.frame.minY)
        let time = app.descendants(matching: .any)["history-summary-history-demo-photo"]
        let summary = [sharedPhotoTitle, photoTarget, historyStatus, time, historyPreview]
        let frames = summary.map(\.frame)
        let shortTime = time.label
        historyCard.tap()
        XCTAssertTrue(historyResend.waitForExistence(timeout: 2))
        XCTAssertEqual(time.label, shortTime)
        XCTAssertEqual(summary.map(\.frame), frames)
        XCTAssertGreaterThan(historyResend.frame.minY, historyPreview.frame.maxY)
        XCTAssertLessThan(historyResend.frame.width, 112)
        XCTAssertEqual(historyResend.label, "Resend")
        XCTAssertFalse(app.buttons["Resend to Original Displays"].exists)

        let nextCard = app.buttons["history-card-history-demo-dashboard"]
        let nextPreview = app.descendants(matching: .any)["history-preview-history-demo-dashboard"]
        let dashboard = nextCard.staticTexts["Pantry"]
        let display = nextCard.staticTexts["Kitchen"]
        let action = app.descendants(matching: .any)["history-status-history-demo-dashboard"]
        XCTAssertLessThanOrEqual(dashboard.frame.maxY, display.frame.minY)
        XCTAssertLessThanOrEqual(display.frame.maxY, action.frame.minY)
        let dashboardFrame = dashboard.frame
        let nextFrame = nextPreview.frame
        nextCard.tap()
        XCTAssertTrue(app.buttons["history-resend-history-demo-dashboard"].waitForExistence(timeout: 2))
        XCTAssertEqual(app.staticTexts.matching(identifier: "Pantry").count, 1)
        XCTAssertEqual(dashboard.frame, dashboardFrame)
        XCTAssertTrue(historyResend.exists)
        XCTAssertEqual(nextPreview.frame, nextFrame)
        XCTAssertEqual(summary.map(\.frame), frames)
        nextPreview.tap()
        XCTAssertTrue(app.buttons["history-resend-history-demo-dashboard"].waitForNonExistence(timeout: 2))
        XCTAssertTrue(historyResend.exists)
        historyCard.tap()
        XCTAssertTrue(historyResend.waitForNonExistence(timeout: 2))
        XCTAssertEqual(summary.map(\.frame), frames)

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Activity Compact Cards Dark"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testActivityShowsTruncatedDisplayNameBelowSummary() throws {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_LONG_DISPLAY_NAMES"] = "1"
        app.launch()
        XCTAssertTrue(app.onboardingShortcut("onboarding-demo").waitForExistence(timeout: 4))
        app.onboardingShortcut("onboarding-demo").tap()
        app.tabBars.firstMatch.buttons["Activity"].tap()
        let card = app.buttons["history-card-history-demo-photo"]
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        try XCTSkipIf(card.frame.width > 500, "This fixture needs a narrow layout to truncate the name.")
        let target = card.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Desk Planning Display'")).firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 2))
        let label = target.label
        let original = target.frame
        let preview = app.descendants(matching: .any)["history-preview-history-demo-photo"]
        card.tap()
        let fullName = app.staticTexts["history-card-history-demo-photo-targets"]
        XCTAssertTrue(fullName.waitForExistence(timeout: 2))
        XCTAssertEqual(fullName.label, label)
        XCTAssertEqual(target.frame, original)
        XCTAssertGreaterThan(fullName.frame.minY, preview.frame.maxY)
        XCTAssertGreaterThan(fullName.frame.height, target.frame.height)
        target.tap()
        XCTAssertTrue(fullName.waitForNonExistence(timeout: 2))
    }

    func testRootToolbarsKeepSettingsAndContextActionsConsistent() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launch()

        XCTAssertTrue(
            app.segmentedControls["connection-type"].waitForExistence(timeout: 3)
        )
        app.onboardingShortcut("onboarding-demo").tap()

        let settings = app.buttons["root-settings"]

        func checkToolbar(contextID: String, name: String) -> CGRect {
            let actions = [
                app.buttons[contextID],
                settings,
            ]
            var bounds = CGRect.null
            for action in actions {
                XCTAssertTrue(action.waitForExistence(timeout: 3))
                XCTAssertTrue(action.isHittable)
                XCTAssertGreaterThanOrEqual(action.frame.width, 44 - 0.01)
                XCTAssertGreaterThanOrEqual(action.frame.height, 44 - 0.01)
                XCTAssertTrue(app.frame.contains(action.frame))
                bounds = bounds.union(action.frame)
            }
            XCTAssertLessThanOrEqual(actions[0].frame.maxX, actions[1].frame.minX + 0.5)
            XCTAssertLessThanOrEqual(bounds.width, 100)
            let send = app.buttons["root-send-action"]
            XCTAssertTrue(send.waitForExistence(timeout: 3))
            XCTAssertTrue(send.isHittable)
            XCTAssertEqual(app.buttons.matching(identifier: "root-send-action").count, 1)
            XCTAssertEqual(send.frame.width, 56, accuracy: 0.5)
            XCTAssertEqual(send.frame.height, 56, accuracy: 0.5)
            XCTAssertEqual(app.frame.maxX - send.frame.maxX, 16, accuracy: 1)
            XCTAssertGreaterThan(send.frame.minY, app.frame.midY)
            XCTAssertLessThanOrEqual(send.frame.maxY + 8, app.tabBars.firstMatch.frame.minY)
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = name
            screenshot.lifetime = .keepAlways
            add(screenshot)
            return bounds
        }

        XCTAssertTrue(settings.waitForExistence(timeout: 2))
        XCTAssertTrue(settings.isHittable)
        XCTAssertLessThanOrEqual(settings.frame.maxX, app.frame.maxX)
        XCTAssertFalse(app.buttons["dashboard-layout-toggle"].exists)
        XCTAssertFalse(app.buttons["clear-local-activity"].exists)
        let displaysToolbar = checkToolbar(contextID: "manage-lineups", name: "Displays Root Toolbar")
        let floatingSendFrame = app.buttons["root-send-action"].frame

        app.buttons["display-card-picpak-kitchen"].tap()
        XCTAssertTrue(app.buttons["root-send-action"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons.matching(identifier: "root-settings").count, 1)
        for action in [app.buttons["root-send-action"], settings] {
            XCTAssertGreaterThanOrEqual(action.frame.width, 44 - 0.01)
            XCTAssertGreaterThanOrEqual(action.frame.height, 44 - 0.01)
        }
        XCTAssertEqual(app.buttons["root-send-action"].frame.minY, floatingSendFrame.minY, accuracy: 1)
        let displayDetailShot = XCTAttachment(screenshot: app.screenshot())
        displayDetailShot.name = "Display detail shared toolbar"
        displayDetailShot.lifetime = .keepAlways
        add(displayDetailShot)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["root-send-action"].isHittable)
        XCTAssertEqual(app.buttons["root-send-action"].frame.minY, floatingSendFrame.minY, accuracy: 1)

        app.buttons["Library"].firstMatch.tap()
        let libraryToolbar = checkToolbar(contextID: "gallery-create-folder", name: "Library Root Toolbar")
        XCTAssertEqual(libraryToolbar.width, displaysToolbar.width, accuracy: 0.5)
        XCTAssertEqual(libraryToolbar.minX, displaysToolbar.minX, accuracy: 0.5)

        app.buttons["gallery-folder-folder_family"].tap()
        let folderActions = [app.buttons["gallery-grid-options"], app.buttons["gallery-add-photos"]]
        XCTAssertTrue(folderActions[0].waitForExistence(timeout: 3))
        let folderSend = app.buttons["root-send-action"]
        XCTAssertTrue(folderSend.isHittable)
        XCTAssertEqual(app.buttons.matching(identifier: "root-send-action").count, 1)
        XCTAssertEqual(folderSend.frame.minY, floatingSendFrame.minY, accuracy: 1)
        for action in folderActions {
            XCTAssertGreaterThanOrEqual(action.frame.width, 44 - 0.01)
            XCTAssertGreaterThanOrEqual(action.frame.height, 44 - 0.01)
        }
        XCTAssertEqual(folderActions[0].frame.midY, folderActions[1].frame.midY, accuracy: 0.5)
        let folderShot = XCTAttachment(screenshot: app.screenshot())
        folderShot.name = "Library folder shared toolbar"
        folderShot.lifetime = .keepAlways
        add(folderShot)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["gallery-create-folder"].tap()
        XCTAssertTrue(app.navigationBars["New Folder"].waitForExistence(timeout: 3))
        let folderScreenshot = XCTAttachment(screenshot: app.screenshot())
        folderScreenshot.name = "New Folder paper background"
        folderScreenshot.lifetime = .keepAlways
        add(folderScreenshot)
        let createFolder = app.buttons["Create"]
        XCTAssertFalse(createFolder.isEnabled)
        app.textFields["Family photos"].tap()
        app.textFields["Family photos"].typeText("Snapshots")
        XCTAssertTrue(createFolder.isEnabled)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 3))

        app.buttons["Dashboards"].firstMatch.tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 2))
        XCTAssertTrue(settings.isHittable)
        XCTAssertLessThanOrEqual(settings.frame.maxX, app.frame.maxX)
        XCTAssertTrue(
            app.buttons["dashboard-layout-toggle"]
                .waitForExistence(timeout: 2)
        )
        XCTAssertGreaterThan(
            settings.frame.minX,
            app.buttons["dashboard-layout-toggle"].frame.maxX
        )
        XCTAssertFalse(app.buttons["clear-local-activity"].exists)
        let dashboardsToolbar = checkToolbar(contextID: "dashboard-layout-toggle", name: "Dashboards Root Toolbar")
        XCTAssertEqual(dashboardsToolbar.width, displaysToolbar.width, accuracy: 0.5)
        XCTAssertEqual(dashboardsToolbar.minX, displaysToolbar.minX, accuracy: 0.5)

        XCTAssertFalse(app.tabBars.buttons["Send"].exists)
        app.buttons["root-send-action"]
            .coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
            .tap()
        let sendSettingsQuery = app.buttons.matching(
            identifier: "root-settings"
        )
        XCTAssertTrue(app.buttons["root-send-close"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons.matching(identifier: "root-send-action").allElementsBoundByIndex.contains { $0.isHittable })
        XCTAssertFalse(sendSettingsQuery.allElementsBoundByIndex.contains { $0.isHittable })
        XCTAssertFalse(app.buttons["dashboard-layout-toggle"].isHittable)
        XCTAssertFalse(app.buttons["clear-local-activity"].isHittable)

        let sendScreenshot = XCTAttachment(screenshot: app.screenshot())
        sendScreenshot.name = "Send without Settings"
        sendScreenshot.lifetime = .keepAlways
        add(sendScreenshot)

        app.buttons["root-send-close"].tap()
        app.buttons["Activity"].firstMatch.tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 2))
        XCTAssertTrue(settings.isHittable)
        XCTAssertLessThanOrEqual(settings.frame.maxX, app.frame.maxX)
        XCTAssertFalse(app.buttons["clear-local-activity"].exists)
        XCTAssertFalse(app.buttons["dashboard-layout-toggle"].exists)
        let activityToolbar = checkToolbar(contextID: "activity-filter", name: "Activity Root Toolbar")
        XCTAssertEqual(activityToolbar.width, displaysToolbar.width, accuracy: 0.5)
        XCTAssertEqual(activityToolbar.minX, displaysToolbar.minX, accuracy: 0.5)
        app.buttons["activity-filter"]
            .coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
            .tap()
        let needsAttention = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == %@ OR label == %@", "activity-filter-needs-attention", "Needs Attention")
        ).firstMatch
        XCTAssertTrue(needsAttention.waitForExistence(timeout: 3))
        needsAttention.tap()
        XCTAssertEqual(app.buttons["activity-filter"].value as? String, "Needs Attention")

        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
        let settingsScreenshot = XCTAttachment(screenshot: app.screenshot())
        settingsScreenshot.name = "Settings icon actions"
        settingsScreenshot.lifetime = .keepAlways
        add(settingsScreenshot)
        app.buttons["Done"].tap()
        XCTAssertTrue(settings.waitForExistence(timeout: 3))
    }

    func testDashboardGroupCollapseAndExpand() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launch()

        XCTAssertTrue(
            app.segmentedControls["connection-type"].waitForExistence(timeout: 3)
        )
        app.onboardingShortcut("onboarding-demo").tap()
        app.buttons["Dashboards"].firstMatch.tap()

        let layoutToggle = app.buttons["dashboard-layout-toggle"]
        XCTAssertTrue(layoutToggle.waitForExistence(timeout: 2))
        if layoutToggle.label == "Use Card View" {
            layoutToggle.tap()
        }

        let group = app.buttons[
            "dashboard-section-toggle-display-picpak-kitchen"
        ]
        // Search and earlier launches can leave this group collapsed.
        XCTAssertTrue(group.waitForExistence(timeout: 3))
        if group.value as? String == "Collapsed" { group.tap() }
        XCTAssertEqual(group.value as? String, "Expanded")
        let pantryTitle = app.staticTexts[
            "dashboard-title-pantry-display-picpak-kitchen"
        ]
        let pantryPushButton = app.buttons[
            "dashboard-push-pantry-display-picpak-kitchen"
        ]
        for _ in 0..<4 where !pantryTitle.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(pantryTitle.isHittable)
        XCTAssertTrue(pantryPushButton.isHittable)

        let pantryPreviewButton = app.buttons[
            "dashboard-preview-button-pantry-display-picpak-kitchen"
        ]
        XCTAssertTrue(pantryPreviewButton.waitForExistence(timeout: 2))

        layoutToggle.tap()
        XCTAssertEqual(layoutToggle.label, "Use Card View")
        XCTAssertFalse(pantryPreviewButton.exists)
        XCTAssertFalse(pantryPushButton.exists)
        XCTAssertFalse(app.staticTexts["1200 × 1600"].exists)
        XCTAssertFalse(app.staticTexts["800 × 480"].exists)
        let pantryListRow = app.buttons[
            "dashboard-row-pantry-display-picpak-kitchen"
        ]
        XCTAssertTrue(pantryListRow.isHittable)
        let listLayoutScreenshot = XCTAttachment(screenshot: app.screenshot())
        listLayoutScreenshot.name = "Dashboard List Layout"
        listLayoutScreenshot.lifetime = .keepAlways
        add(listLayoutScreenshot)

        pantryListRow.tap()
        XCTAssertTrue(app.textFields["dashboard-settings-name"].waitForExistence(timeout: 3))
        app.buttons["dashboard-settings-push"].tap()
        XCTAssertTrue(
            app.staticTexts["dashboard-push-sheet-title"]
                .waitForExistence(timeout: 2)
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["dashboard-push-preview-pantry"]
                .waitForExistence(timeout: 2)
        )
        app.buttons["Cancel"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(layoutToggle.waitForExistence(timeout: 2))

        layoutToggle.tap()
        XCTAssertEqual(layoutToggle.label, "Use List View")
        XCTAssertTrue(pantryPreviewButton.waitForExistence(timeout: 2))
        for _ in 0..<4 where !pantryPushButton.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(pantryPushButton.isHittable)
        let cardLayoutScreenshot = XCTAttachment(screenshot: app.screenshot())
        cardLayoutScreenshot.name = "Dashboard Card Layout"
        cardLayoutScreenshot.lifetime = .keepAlways
        add(cardLayoutScreenshot)

        // At the bottom, removing two cards can clamp the scroll offset.
        // Check the header at the top of the list, independent of display order.
        app.swipeDown()
        XCTAssertTrue(group.isHittable)
        let headerFrame = group.frame
        group.tap()
        XCTAssertEqual(group.value as? String, "Collapsed")
        XCTAssertEqual(group.frame, headerFrame)
        XCTAssertFalse(pantryPreviewButton.exists)
        XCTAssertFalse(
            app.staticTexts["dashboard-push-sheet-title"].exists
        )

        group.tap()
        XCTAssertEqual(group.value as? String, "Expanded")
        XCTAssertEqual(group.frame, headerFrame)
        for _ in 0..<4 where !pantryPushButton.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(pantryPushButton.isHittable)
    }

    func testDemoJourneyAcrossMainTabs() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launch()

        XCTAssertTrue(app.segmentedControls["connection-type"].waitForExistence(timeout: 3))
        app.onboardingShortcut("onboarding-demo").tap()

        XCTAssertTrue(app.buttons["Displays"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Kitchen"].exists)
        assertPreview(
            app.descendants(matching: .any)["display-preview-picpak-kitchen"],
            hasAspectRatio: 800.0 / 480.0
        )
        XCTAssertTrue(
            app.descendants(matching: .any)[
                "display-pending-indicator-picpak-kitchen"
            ].exists
        )

        let kitchenCard = app.buttons["display-card-picpak-kitchen"]
        XCTAssertTrue(kitchenCard.exists)
        kitchenCard.tap()
        XCTAssertTrue(
            app.navigationBars["Kitchen"].waitForExistence(timeout: 2)
        )
        let displaysBack = app.navigationBars["Kitchen"].buttons["Displays"]
        XCTAssertTrue(displaysBack.exists || kitchenCard.isHittable)
        XCTAssertFalse(app.navigationBars["Kitchen"].buttons["Close"].exists)
        XCTAssertTrue(app.staticTexts["Current Screen"].exists)
        XCTAssertFalse(
            app.descendants(matching: .any)[
                "display-pending-status-picpak-kitchen"
            ].exists
        )
        XCTAssertFalse(app.staticTexts["Device ID"].exists)
        assertPreview(
            app.descendants(matching: .any)[
                "display-detail-preview-picpak-kitchen"
            ],
            hasAspectRatio: 800.0 / 480.0
        )
        let screenCarousel = app.descendants(matching: .any)[
            "display-screen-carousel-picpak-kitchen"
        ]
        XCTAssertTrue(screenCarousel.exists)
        screenCarousel.swipeLeft()
        XCTAssertTrue(
            app.staticTexts["Next Screen"].waitForExistence(timeout: 2)
        )
        assertPreview(
            app.descendants(matching: .any)[
                "display-detail-pending-preview-picpak-kitchen"
            ],
            hasAspectRatio: 800.0 / 480.0
        )
        if displaysBack.exists { displaysBack.tap() }
        XCTAssertTrue(
            app.staticTexts["Kitchen"].waitForExistence(timeout: 2)
        )

        let deskPreview = app.descendants(matching: .any)["display-preview-e1004-desk"]
        for _ in 0..<4 where !deskPreview.exists {
            app.swipeUp()
        }
        assertPreview(deskPreview, hasAspectRatio: 1_200.0 / 1_600.0)

        app.buttons["Dashboards"].firstMatch.tap()
        let dashboardLayoutToggle = app.buttons["dashboard-layout-toggle"]
        XCTAssertTrue(dashboardLayoutToggle.waitForExistence(timeout: 2))
        if dashboardLayoutToggle.label == "Use Card View" {
            dashboardLayoutToggle.tap()
        }
        let kitchenDashboardGroup = app.buttons[
            "dashboard-section-toggle-display-picpak-kitchen"
        ]
        XCTAssertTrue(kitchenDashboardGroup.waitForExistence(timeout: 2))
        if kitchenDashboardGroup.value as? String == "Collapsed" {
            kitchenDashboardGroup.tap()
        }
        XCTAssertEqual(kitchenDashboardGroup.value as? String, "Expanded")
        let pantryTitle = app.staticTexts[
            "dashboard-title-pantry-display-picpak-kitchen"
        ]
        let collapsedPantryPushButton = app.buttons[
            "dashboard-push-pantry-display-picpak-kitchen"
        ]
        for _ in 0..<4 where !pantryTitle.exists {
            app.swipeUp()
        }
        XCTAssertTrue(pantryTitle.waitForExistence(timeout: 2))
        kitchenDashboardGroup.tap()
        XCTAssertEqual(kitchenDashboardGroup.value as? String, "Collapsed")
        XCTAssertFalse(
            app.staticTexts["dashboard-push-sheet-title"].exists
        )
        kitchenDashboardGroup.tap()
        XCTAssertEqual(kitchenDashboardGroup.value as? String, "Expanded")
        for _ in 0..<4 where !collapsedPantryPushButton.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(collapsedPantryPushButton.isHittable)
        let dashboardPreviewButton = app.buttons[
            "dashboard-preview-button-pantry-display-picpak-kitchen"
        ]
        XCTAssertTrue(dashboardPreviewButton.waitForExistence(timeout: 2))
        let previewLoaded = NSPredicate(format: "isEnabled == true")
        expectation(
            for: previewLoaded,
            evaluatedWith: dashboardPreviewButton
        )
        waitForExpectations(timeout: 2)
        XCTAssertEqual(
            dashboardPreviewButton.value as? String,
            "Collapsed"
        )
        dashboardPreviewButton.tap()
        XCTAssertEqual(
            dashboardPreviewButton.value as? String,
            "Expanded"
        )
        let expandedDashboardPreview = app.descendants(matching: .any)[
            "dashboard-preview-expanded-pantry-display-picpak-kitchen"
        ]
        XCTAssertTrue(
            expandedDashboardPreview.waitForExistence(timeout: 2)
        )
        XCTAssertGreaterThan(expandedDashboardPreview.frame.height, 0)
        let expandedDashboardScreenshot = XCTAttachment(
            screenshot: app.screenshot()
        )
        expandedDashboardScreenshot.name = "Inline Dashboard Preview"
        expandedDashboardScreenshot.lifetime = .keepAlways
        add(expandedDashboardScreenshot)
        dashboardPreviewButton.tap()
        XCTAssertEqual(
            dashboardPreviewButton.value as? String,
            "Collapsed"
        )
        XCTAssertFalse(app.buttons["Add to favourites"].exists)
        XCTAssertFalse(app.buttons["Remove from favourites"].exists)
        XCTAssertTrue(app.buttons["Push"].exists)
        XCTAssertFalse(app.buttons["Send Now"].exists)

        let pantryPushButton = app.buttons[
            "dashboard-push-pantry-display-picpak-kitchen"
        ]
        XCTAssertTrue(pantryPushButton.exists)
        pantryPushButton.tap()
        let pushDashboardTitle = app.staticTexts[
            "dashboard-push-sheet-title"
        ]
        XCTAssertTrue(pushDashboardTitle.waitForExistence(timeout: 2))
        XCTAssertTrue(pushDashboardTitle.isHittable)
        XCTAssertFalse(
            app.staticTexts[
                "Choose one or more displays already bound to this dashboard."
            ].exists
        )
        let pantryPushPreview = app.descendants(matching: .any)[
            "dashboard-push-preview-pantry"
        ]
        XCTAssertTrue(pantryPushPreview.exists)
        let pantryPushCaption = app.staticTexts[
            "dashboard-push-preview-caption-pantry"
        ]
        XCTAssertTrue(pantryPushCaption.waitForExistence(timeout: 2))
        XCTAssertEqual(pantryPushCaption.label, "Pantry · 800 × 480")
        XCTAssertGreaterThan(
            pantryPushCaption.frame.minY,
            pantryPushPreview.frame.maxY,
            "Dashboard name and resolution should sit below the preview."
        )
        XCTAssertFalse(app.staticTexts["Bound Displays"].exists)
        XCTAssertFalse(
            app.descendants(matching: .any)[
                "dashboard-push-device-e1004-desk"
            ].exists
        )
        XCTAssertFalse(
            app.descendants(matching: .any)[
                "dashboard-push-single-target-picpak-kitchen"
            ].exists
        )
        let pushToSelectedDisplays = app.buttons[
            "Push to Kitchen"
        ]
        XCTAssertTrue(pushToSelectedDisplays.isEnabled)
        XCTAssertLessThan(
            pushToSelectedDisplays.frame.maxY,
            app.frame.maxY,
            "The dashboard detail must keep its primary action fully visible."
        )
        let dashboardPushScreenshot = XCTAttachment(
            screenshot: app.screenshot()
        )
        dashboardPushScreenshot.name = "Single Display Dashboard Push Sheet"
        dashboardPushScreenshot.lifetime = .keepAlways
        add(dashboardPushScreenshot)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(pantryPushButton.waitForExistence(timeout: 2))

        let sharedPushButton = app.buttons[
            "dashboard-push-photo-frame-shared"
        ]
        for _ in 0..<5 where !sharedPushButton.exists {
            app.swipeUp()
        }
        XCTAssertTrue(sharedPushButton.waitForExistence(timeout: 2))
        sharedPushButton.tap()
        XCTAssertTrue(app.staticTexts["Bound Displays"].waitForExistence(timeout: 2))
        XCTAssertTrue(
            app.descendants(matching: .any)[
                "dashboard-push-device-picpak-kitchen"
            ].exists
        )
        XCTAssertTrue(
            app.descendants(matching: .any)[
                "dashboard-push-device-e1004-desk"
            ].exists
        )
        XCTAssertTrue(app.buttons["Push to 2 Displays"].isEnabled)
        let sharedSheetTitleY = pushDashboardTitle.frame.minY
        let deskSelection = app.buttons[
            "dashboard-push-device-e1004-desk"
        ]
        XCTAssertTrue(deskSelection.isHittable)
        deskSelection.tap()
        XCTAssertTrue(app.buttons["Push to Kitchen"].waitForExistence(timeout: 2))
        XCTAssertEqual(
            pushDashboardTitle.frame.minY,
            sharedSheetTitleY,
            accuracy: 1,
            "Changing a display selection must not resize or jolt the sheet."
        )
        deskSelection.tap()
        XCTAssertTrue(
            app.buttons["Push to 2 Displays"].waitForExistence(timeout: 2)
        )
        app.buttons["Cancel"].tap()

        let dashboardScreenshot = XCTAttachment(screenshot: app.screenshot())
        dashboardScreenshot.name = "Dashboard Compact Previews"
        dashboardScreenshot.lifetime = .keepAlways
        add(dashboardScreenshot)

        app.buttons["root-send-action"].tap()
        let samplePhoto = app.buttons["Use Sample"]
        scrollToButton(samplePhoto, app: app)
        samplePhoto.tap()
        let sendButton = app.buttons["Send to Displays"]
        scrollToButton(sendButton, app: app)
        XCTAssertTrue(sendButton.isEnabled)
        sendButton.tap()

        let sentBanner = app.descendants(matching: .any)[
            "send-success-banner"
        ]
        XCTAssertTrue(sentBanner.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["root-send-close"].waitForNonExistence(timeout: 3))
        app.buttons["Activity"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Shared Photo"].waitForExistence(timeout: 2))
        let historyStatus = app.descendants(matching: .any)[
            "history-status-history-demo-photo"
        ]
        let historyPreview = app.descendants(matching: .any)[
            "history-preview-history-demo-photo"
        ]
        let historyResend = app.buttons[
            "history-resend-history-demo-photo"
        ]
        XCTAssertTrue(historyStatus.exists)
        XCTAssertEqual(historyStatus.label, "Ready for Display")
        XCTAssertTrue(historyPreview.exists)
        XCTAssertFalse(historyResend.exists)
        let historyCard = app.buttons["history-card-history-demo-photo"]
        let sharedPhotoTitle = historyCard.staticTexts["Shared Photo"].firstMatch
        XCTAssertGreaterThan(
            historyPreview.frame.minX,
            sharedPhotoTitle.frame.maxX
        )
        XCTAssertLessThan(historyStatus.frame.midX, historyPreview.frame.minX)
        XCTAssertGreaterThan(historyStatus.frame.midY, sharedPhotoTitle.frame.midY)
        historyCard.tap()
        XCTAssertTrue(historyResend.waitForExistence(timeout: 2))
        XCTAssertLessThan(historyResend.frame.width, 112)
        XCTAssertEqual(historyResend.label, "Resend")
        XCTAssertFalse(app.buttons["Resend to Original Displays"].exists)
        historyCard.tap()
        XCTAssertTrue(historyResend.waitForNonExistence(timeout: 2))

        let compactActivityScreenshot = XCTAttachment(
            screenshot: app.screenshot()
        )
        compactActivityScreenshot.name = "Activity Compact Cards"
        compactActivityScreenshot.lifetime = .keepAlways
        add(compactActivityScreenshot)

        let collapsedCard = app.buttons.matching(
            NSPredicate(
                format: "identifier BEGINSWITH %@",
                "activity-photo-card-"
            )
        ).firstMatch
        XCTAssertTrue(collapsedCard.waitForExistence(timeout: 2))
        let restingCardMinY = collapsedCard.frame.minY
        let activityScrollView = app.scrollViews.firstMatch
        XCTAssertTrue(activityScrollView.exists)
        activityScrollView.swipeDown()
        XCTAssertTrue(collapsedCard.waitForExistence(timeout: 2))
        XCTAssertEqual(
            collapsedCard.frame.minY,
            restingCardMinY,
            accuracy: 3
        )

        let collapsedHeight = collapsedCard.frame.height
        XCTAssertEqual(collapsedCard.value as? String, "Collapsed")
        collapsedCard.tap()

        XCTAssertEqual(collapsedCard.value as? String, "Expanded")
        XCTAssertGreaterThan(collapsedCard.frame.height, collapsedHeight)

        let activityScreenshot = XCTAttachment(screenshot: app.screenshot())
        activityScreenshot.name = "Expanded Activity Photo"
        activityScreenshot.lifetime = .keepAlways
        add(activityScreenshot)

        let localActivityCardIdentifier = collapsedCard.identifier
        XCTAssertTrue(
            app.descendants(matching: .any).matching(
                NSPredicate(
                    format: "identifier BEGINSWITH %@",
                    "history-card-"
                )
            ).firstMatch.exists
        )

        app.buttons["root-settings"].tap()
        XCTAssertTrue(
            app.staticTexts["Data & Privacy"].waitForExistence(timeout: 2)
        )
        XCTAssertFalse(app.buttons["clear-local-activity"].exists)
        app.buttons["settings-local-activity"].tap()
        XCTAssertTrue(app.navigationBars["Local Activity"].waitForExistence(timeout: 3))
        let clearLocalActivityButton = app.buttons["clear-local-activity"]
        XCTAssertTrue(clearLocalActivityButton.waitForExistence(timeout: 2))
        XCTAssertTrue(clearLocalActivityButton.isHittable)
        clearLocalActivityButton.tap()

        let confirmation = app.alerts["Clear Local Activity?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 2))
        confirmation.buttons["Clear Local Activity"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 4))
        app.buttons["Done"].tap()

        XCTAssertFalse(
            app.buttons[localActivityCardIdentifier]
                .waitForExistence(timeout: 1)
        )
        XCTAssertFalse(
            app.descendants(matching: .any).matching(
                NSPredicate(
                    format: "identifier BEGINSWITH %@",
                    "history-card-"
                )
            ).firstMatch.exists
        )
        XCTAssertTrue(
            app.staticTexts["No Activity Yet"].waitForExistence(timeout: 2)
        )

        let clearedActivityScrollView = app.scrollViews.firstMatch
        XCTAssertTrue(clearedActivityScrollView.exists)
        clearedActivityScrollView.swipeDown()
        XCTAssertTrue(
            app.staticTexts["No Activity Yet"].waitForExistence(timeout: 2)
        )
        XCTAssertFalse(
            app.descendants(matching: .any).matching(
                NSPredicate(
                    format: "identifier BEGINSWITH %@",
                    "history-card-"
                )
            ).firstMatch.exists
        )
    }

    func testLCDNativePreviewAndSquareFallback() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "0"
        app.launchEnvironment["TESSERAE_UI_TEST_LCD"] = "1"
        app.launchArguments += ["-AppleLocale", "zh_CN", "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        let demo = app.onboardingShortcut("onboarding-demo")
        XCTAssertTrue(demo.waitForExistence(timeout: 6))
        demo.tap()
        let card = app.buttons["display-card-qa-lcd"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        let all = app.descendants(matching: .any)
        let badge = all["display-hardware-guition"].firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 3))
        XCTAssertTrue(badge.label.contains("Guition"))
        XCTAssertTrue(badge.label.contains("JC8012P4A1 V1"))
        attachLCDScreen(app, "LCD display cards")
        card.tap()
        let native = all["display-detail-preview-qa-lcd"].firstMatch
        assertPreview(native, hasAspectRatio: 1.6)
        XCTAssertTrue(native.wait(for: \.label, toEqual: "原生屏幕", timeout: 4))
        XCTAssertTrue(app.staticTexts["原生屏幕"].exists)
        XCTAssertFalse(app.staticTexts["电量"].exists)
        XCTAssertFalse(app.buttons["待显示画面"].exists)
        attachLCDScreen(app, "Native panel")
        let details = app.buttons["display-device-details-qa-lcd"]
        for _ in 0..<4 where !details.isHittable { app.swipeUp() }
        details.tap()
        for _ in 0..<4 where !app.staticTexts["全彩 · 16 位 RGB"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["Guition"].exists)
        XCTAssertTrue(app.staticTexts["JC8012P4A1 V1"].exists)
        XCTAssertTrue(app.staticTexts["全彩 · 16 位 RGB"].exists)
        attachLCDScreen(app, "LCD specifications")
        let back = app.navigationBars["Study"].buttons["显示屏"]
        if back.exists { back.tap() }
        let square = app.buttons["display-card-qa-square"]
        XCTAssertTrue(square.waitForExistence(timeout: 3))
        square.tap()
        assertPreview(all["display-detail-preview-qa-square"].firstMatch, hasAspectRatio: 1)
        XCTAssertTrue(app.staticTexts["当前画面"].exists)
        attachLCDScreen(app, "Square display without a frame")
    }

    private func attachLCDScreen(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testDisplayPreviewPagingAndPortraitPanelEnglish() {
        exerciseDisplayPreviewPaging(language: "en")
    }

    func testDisplayPreviewPagingAndPortraitPanelChinese() {
        exerciseDisplayPreviewPaging(language: "zh-Hans")
    }

    func testDisplayPreviewPagingAndPortraitPanelWide() {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        exerciseDisplayPreviewPaging(language: "en", wide: true)
    }

    private func exerciseDisplayPreviewPaging(language: String, wide: Bool = false) {
        let app = XCUIApplication()
        let english = language == "en"
        func snapshot(_ name: String) {
            let attachment = XCTAttachment(screenshot: wide ? XCUIScreen.main.screenshot() : app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "0"
        app.launchArguments += ["-AppleLocale", english ? "en_GB" : "zh_CN", "-AppleLanguages", "(\(language))"]
        app.launch()
        let demo = app.onboardingShortcut("onboarding-demo")
        XCTAssertTrue(demo.waitForExistence(timeout: 5))
        demo.tap()
        let kitchen = app.buttons["display-card-picpak-kitchen"]
        XCTAssertTrue(kitchen.waitForExistence(timeout: 3))
        kitchen.tap()
        if wide { XCTAssertTrue(kitchen.isHittable) }
        let current = app.buttons[english ? "Current Screen" : "当前画面"]
        let next = app.buttons[english ? "Next Screen" : "待显示画面"]
        XCTAssertTrue(current.waitForExistence(timeout: 3))
        XCTAssertTrue(current.isSelected)
        for selector in [current, next] {
            XCTAssertGreaterThanOrEqual(selector.frame.height, 44 - 0.01)
            XCTAssertGreaterThanOrEqual(selector.frame.width, 44 - 0.01)
        }
        let currentArtwork = app.descendants(matching: .any)["display-detail-preview-picpak-kitchen"].firstMatch
        assertPreview(currentArtwork, hasAspectRatio: 800.0 / 480.0)
        snapshot("Restored display current screen \(language)")
        next.tap()
        let selectedNext = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: next)
        XCTAssertEqual(XCTWaiter.wait(for: [selectedNext], timeout: 3), .completed)
        let nextArtwork = app.descendants(matching: .any)["display-detail-pending-preview-picpak-kitchen"].firstMatch
        assertPreview(nextArtwork, hasAspectRatio: 800.0 / 480.0)
        XCTAssertFalse(currentArtwork.isHittable)
        snapshot("Restored display next screen \(language)")
        let carousel = app.descendants(matching: .any)["display-screen-carousel-picpak-kitchen"].firstMatch
        carousel.swipeRight()
        let selectedCurrent = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: current)
        XCTAssertEqual(XCTWaiter.wait(for: [selectedCurrent], timeout: 3), .completed)
        XCTAssertTrue(app.staticTexts[english ? "Connection & Power" : "连接与电源"].exists)
        XCTAssertTrue(app.staticTexts[english ? "Next in Line" : "接下来"].exists)
        let back = app.navigationBars["Kitchen"].buttons[english ? "Displays" : "显示屏"]
        if back.exists { back.tap() }
        let desk = app.buttons["display-card-e1004-desk"]
        for _ in 0..<4 where !desk.isHittable { app.swipeUp() }
        XCTAssertTrue(desk.isHittable)
        desk.tap()
        let portrait = app.descendants(matching: .any)["display-detail-preview-e1004-desk"].firstMatch
        XCTAssertTrue(portrait.waitForExistence(timeout: 3))
        XCTAssertTrue(portrait.isHittable)
        XCTAssertFalse(app.descendants(matching: .any)["display-screen-page-indicator-e1004-desk"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["display-detail-pending-preview-e1004-desk"].exists)
        snapshot("Restored portrait display without queue \(language)")
    }

    func testUnscheduledDisplaySkipsEmptyCardAndScrollsBehindSend() {
        let app = XCUIApplication()
        let id = "e1004-desk"
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "0"
        app.launchEnvironment["TESSERAE_UI_TEST_UNSCHEDULED_DISPLAY"] = id
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.onboardingShortcut("onboarding-demo").tap()
        let card = app.buttons["display-card-\(id)"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        let connection = app.staticTexts["Connection & Power"]
        let next = app.staticTexts["Next in Line"]
        let send = app.buttons["root-send-action"]
        let detailsID = "display-device-details-\(id)"
        let details = app.buttons[detailsID]
        let scroll = app.scrollViews.containing(.button, identifier: detailsID).firstMatch
        for attempt in 0...1 {
            card.tap()
            XCTAssertTrue(connection.waitForExistence(timeout: 4))
            let initialY = connection.frame.minY
            XCTAssertFalse(next.exists)
            XCTAssertFalse(next.waitForExistence(timeout: 3.2))
            XCTAssertEqual(connection.frame.minY, initialY, accuracy: 1)
            if attempt == 0 {
                if card.isHittable {
                    app.buttons["display-card-picpak-kitchen"].tap()
                    XCTAssertTrue(app.navigationBars["Kitchen"].waitForExistence(timeout: 4))
                } else {
                    app.navigationBars["Desk"].buttons.firstMatch.tap()
                }
                XCTAssertTrue(card.waitForExistence(timeout: 4))
            }
        }
        XCTAssertTrue(send.isHittable)
        XCTAssertGreaterThan(scroll.frame.maxY, send.frame.midY)
        scroll.swipeUp()
        XCTAssertTrue(details.isHittable)
        XCTAssertLessThanOrEqual(details.frame.maxY, send.frame.minY + 1)
    }

    func testDisplayDetailsOpenInNavigation() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "0"
        app.launch()

        XCTAssertTrue(
            app.segmentedControls["connection-type"].waitForExistence(timeout: 3)
        )
        app.onboardingShortcut("onboarding-demo").tap()

        let kitchenCard = app.buttons["display-card-picpak-kitchen"]
        XCTAssertTrue(kitchenCard.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Wi-Fi"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'dBm'")).firstMatch.exists)
        kitchenCard.tap()

        let detailNavigation = app.navigationBars["Kitchen"]
        XCTAssertTrue(detailNavigation.waitForExistence(timeout: 2))
        XCTAssertFalse(detailNavigation.buttons["Close"].exists)
        XCTAssertTrue(detailNavigation.buttons["Displays"].exists)
        XCTAssertTrue(app.staticTexts["Current Screen"].exists)
        XCTAssertTrue(
            app.descendants(matching: .any)[
                "display-screen-page-indicator-picpak-kitchen"
            ].exists
        )
        XCTAssertTrue(app.staticTexts["Connection & Power"].exists)
        XCTAssertTrue(app.staticTexts["Battery"].exists)
        let signal = app.staticTexts["display-signal-picpak-kitchen"]
        XCTAssertTrue(signal.exists)
        XCTAssertEqual(signal.label, "-54 dBm")
        XCTAssertFalse(app.staticTexts["Device ID"].exists)
        XCTAssertFalse(app.staticTexts["Device Type"].exists)
        XCTAssertFalse(app.staticTexts["Colour Gamut"].exists)

        let overviewScreenshot = XCTAttachment(screenshot: app.screenshot())
        overviewScreenshot.name = "Display Details Overview"
        overviewScreenshot.lifetime = .keepAlways
        add(overviewScreenshot)

        let details = app.buttons["display-device-details-picpak-kitchen"]
        XCTAssertTrue(details.exists)
        for _ in 0..<4 where !details.isHittable { app.swipeUp() }
        XCTAssertTrue(details.isHittable)
        details.tap()
        XCTAssertTrue(app.staticTexts["Device ID"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Manufacturer"].exists)
        XCTAssertTrue(app.staticTexts["Model"].exists)
        XCTAssertTrue(app.staticTexts["Firmware"].exists)
        XCTAssertEqual(app.staticTexts["display-firmware-picpak-kitchen"].label, "1.8.0")
        XCTAssertTrue(app.staticTexts["Device Type"].exists)
        XCTAssertTrue(app.staticTexts["800 × 480"].exists)
        XCTAssertTrue(app.staticTexts["Spectra 6 · 6-color"].exists)
        XCTAssertFalse(app.staticTexts["Waveshare E6"].exists)
        for _ in 0..<3 where !app.staticTexts["Colour Gamut"].isHittable {
            app.swipeUp()
        }

        let hardwareScreenshot = XCTAttachment(screenshot: app.screenshot())
        hardwareScreenshot.name = "Display Details Expanded"
        hardwareScreenshot.lifetime = .keepAlways
        add(hardwareScreenshot)

        for _ in 0..<4 where !details.isHittable { app.swipeDown() }
        XCTAssertTrue(details.isHittable)
        details.tap()
        XCTAssertFalse(app.staticTexts["Device ID"].exists)
        XCTAssertFalse(app.staticTexts["Colour Gamut"].exists)

        detailNavigation.buttons["Displays"].tap()
        XCTAssertTrue(kitchenCard.waitForExistence(timeout: 2))
    }

    func testDisplayCardsReorderWithLongPressDrag() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launch()

        XCTAssertTrue(
            app.segmentedControls["connection-type"].waitForExistence(timeout: 3)
        )
        app.onboardingShortcut("onboarding-demo").tap()

        let kitchen = app.buttons["display-card-picpak-kitchen"]
        let desk = app.buttons["display-card-e1004-desk"]
        XCTAssertTrue(kitchen.waitForExistence(timeout: 3))
        XCTAssertTrue(desk.waitForExistence(timeout: 3))
        XCTAssertFalse(kitchen.label.isEmpty)
        XCTAssertFalse(desk.label.isEmpty)
        XCTAssertTrue((kitchen.value as? String)?.hasPrefix("Display ") == true)
        XCTAssertTrue((desk.value as? String)?.hasPrefix("Display ") == true)

        for _ in 0..<3 where !kitchen.isHittable || !desk.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(kitchen.isHittable)
        XCTAssertTrue(desk.isHittable)

        let upper = kitchen.frame.minY < desk.frame.minY ? kitchen : desk
        let lower = kitchen.frame.minY < desk.frame.minY ? desk : kitchen
        let cardWidth = upper.frame.width

        lower.coordinate(
            withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)
        ).press(
            forDuration: 0.45,
            thenDragTo: upper.coordinate(
                withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)
            )
        )

        let reordered = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                lower.frame.minY < upper.frame.minY
            },
            object: nil
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [reordered], timeout: 2),
            .completed
        )
        XCTAssertEqual(lower.frame.width, cardWidth, accuracy: 1)
        XCTAssertEqual(lower.frame.minX, upper.frame.minX, accuracy: 1)
        XCTAssertTrue(lower.isHittable, "Dropping a display must leave its card in the list.")
        XCTAssertTrue(upper.isHittable)
        XCTAssertFalse(app.staticTexts["Current Screen"].exists)

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Reordered Display Cards"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        let draggedDisplayID = lower.identifier.replacingOccurrences(of: "display-card-", with: "")
        lower.tap()
        XCTAssertTrue(app.buttons["display-device-details-\(draggedDisplayID)"].waitForExistence(timeout: 3))
    }

    func testDisplayLongPressWithoutMovingDoesNotOpenDetails() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "0"
        app.launch()
        let demo = app.onboardingShortcut("onboarding-demo")
        XCTAssertTrue(demo.waitForExistence(timeout: 3))
        demo.tap()

        let kitchen = app.buttons["display-card-picpak-kitchen"]
        let desk = app.buttons["display-card-e1004-desk"]
        XCTAssertTrue(kitchen.waitForExistence(timeout: 3))
        XCTAssertTrue(desk.waitForExistence(timeout: 3))
        let originalPosition = kitchen.value as? String

        kitchen.press(forDuration: 0.45)

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Display List After Long Press"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        XCTAssertTrue(kitchen.isHittable, "Releasing a recognized long press must not open details.")
        XCTAssertTrue(desk.isHittable)
        XCTAssertEqual(kitchen.value as? String, originalPosition)
        XCTAssertFalse(app.staticTexts["Current Screen"].exists)

        kitchen.tap()
        XCTAssertTrue(app.buttons["display-device-details-picpak-kitchen"].waitForExistence(timeout: 3))
    }

    func testDashboardPushClosesSheetAndExpandsFromSendButton() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "1100"
        app.launchEnvironment["TESSERAE_UI_TEST_GALLERY_UPLOAD_CAPSULE"] = "1"
        app.launchArguments += ["-dashboardLayoutMode", "cards", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.onboardingShortcut("onboarding-demo").tap()
        let dashboards = app.tabBars.buttons["Dashboards"].firstMatch
        XCTAssertTrue(dashboards.waitForExistence(timeout: 12))
        dashboards.tap()
        let group = app.buttons["dashboard-section-toggle-display-e1004-desk"]
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        if group.value as? String == "Collapsed" { group.tap() }
        let push = app.buttons["dashboard-push-morning-display-e1004-desk"]
        scrollToButton(push, app: app)
        let sendFrame = app.buttons["root-send-action"].frame
        push.tap()
        let submit = app.buttons["dashboard-push-submit"]
        XCTAssertTrue(submit.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        submit.tap()
        XCTAssertTrue(submit.waitForNonExistence(timeout: 2))
        let progress = app.buttons["send-progress-button"]
        XCTAssertTrue(progress.waitForExistence(timeout: 3))
        XCTAssertEqual(progress.frame.midX, sendFrame.midX, accuracy: 1)
        XCTAssertEqual(progress.frame.midY, sendFrame.midY, accuracy: 1)
        XCTAssertFalse(progress.label.contains("%"))
        let details = app.buttons["send-progress-details"]
        XCTAssertFalse(details.exists)
        progress.tap()
        XCTAssertTrue(details.waitForExistence(timeout: 2))
        XCTAssertTrue(details.label.contains("Desk"))
        XCTAssertLessThanOrEqual(details.frame.maxX, progress.frame.minX + 1)
        let upload = app.buttons["gallery-upload-button"]
        XCTAssertTrue(upload.isHittable)
        XCTAssertLessThanOrEqual(upload.frame.maxX, details.frame.minX)
        XCTAssertEqual(upload.frame.midY, progress.frame.midY, accuracy: 1)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Dashboard Push status"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTAssertTrue(app.buttons["send-success-banner"].waitForExistence(timeout: 15))
    }

    func testUnconfirmedLinkOpensActivityInsteadOfRetrying() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "0"
        app.launchEnvironment["TESSERAE_UI_TEST_UNCONFIRMED_SEND"] = "1"
        app.launch()
        app.onboardingShortcut("onboarding-demo").tap()
        app.buttons["root-send-action"].tap()
        app.buttons["Link"].tap()
        let link = app.textFields["send-link-url"]
        link.tap()
        link.typeText("https://example.com/news\n")
        let send = app.buttons["send-submit"]
        scrollToButton(send, app: app)
        send.tap()
        let review = app.buttons["send-review-capsule"]
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(review.frame.midY, app.frame.midY)
        XCTAssertFalse(app.buttons["Retry"].exists)
        app.buttons["View"].tap()
        XCTAssertTrue(app.navigationBars["Activity"].waitForExistence(timeout: 5))
        let jobs = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'activity-photo-card-job_'"))
        XCTAssertTrue(jobs.firstMatch.waitForExistence(timeout: 4))
        let revealed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "Expanded"), object: jobs.firstMatch
        )
        XCTAssertEqual(XCTWaiter.wait(for: [revealed], timeout: 3), .completed)
        XCTAssertEqual(jobs.count, 1)
    }

    func testDemoSendSupportsLinkActions() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "1700"
        app.launch()

        XCTAssertTrue(
            app.segmentedControls["connection-type"].waitForExistence(timeout: 3)
        )
        app.onboardingShortcut("onboarding-demo").tap()
        let send = app.buttons["root-send-action"]
        XCTAssertTrue(send.waitForExistence(timeout: 8))
        let originalSend = send.frame
        let navigation = app.navigationBars["Displays"].frame
        send.tap()

        XCTAssertTrue(app.buttons["Link"].waitForExistence(timeout: 2))
        app.buttons["Link"].tap()
        XCTAssertTrue(app.buttons["Image URL"].exists)
        XCTAssertTrue(app.buttons["Webpage Snapshot"].exists)

        let linkField = app.textFields["send-link-url"]
        XCTAssertTrue(linkField.exists)
        linkField.tap()
        linkField.typeText("https://example.com/news\n")

        let sendButton = app.buttons["Send to Displays"]
        scrollToButton(sendButton, app: app)
        XCTAssertTrue(sendButton.isEnabled)
        sendButton.tap()

        let progress = app.buttons["send-progress-button"]
        XCTAssertTrue(progress.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["root-send-close"].waitForNonExistence(timeout: 2))
        XCTAssertFalse(send.exists)
        XCTAssertFalse(progress.label.contains("%"))
        XCTAssertEqual(progress.frame.midX, originalSend.midX, accuracy: 1)
        XCTAssertEqual(progress.frame.midY, originalSend.midY, accuracy: 1)
        let details = app.buttons["send-progress-details"]
        XCTAssertFalse(details.exists)
        let spinner = XCTAttachment(screenshot: app.screenshot())
        spinner.name = "Self-host send spinner"; spinner.lifetime = .keepAlways; add(spinner)
        progress.tap()
        XCTAssertTrue(details.waitForExistence(timeout: 2))
        XCTAssertTrue(details.label.contains("Sending to"))
        XCTAssertLessThanOrEqual(details.frame.maxX, progress.frame.minX + 1)
        XCTAssertEqual(app.navigationBars["Displays"].frame.minY, navigation.minY, accuracy: 1)
        let expanded = XCTAttachment(screenshot: app.screenshot())
        expanded.name = "Self-host send details"; expanded.lifetime = .keepAlways; add(expanded)

        let sentBanner = app.descendants(matching: .any)[
            "send-success-banner"
        ]
        XCTAssertTrue(sentBanner.waitForExistence(timeout: 15))
        XCTAssertEqual(sentBanner.frame.midY, originalSend.midY, accuracy: 1)
        XCTAssertTrue(
            sentBanner.label.contains("Ready for next wake") || sentBanner.label.contains("displays ready")
        )

        XCTAssertTrue(app.buttons["root-send-close"].waitForNonExistence(timeout: 3))
        let transientMessageDismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: sentBanner
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [transientMessageDismissed], timeout: 4),
            .completed
        )
        app.buttons["Activity"].firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["example.com/news"].waitForExistence(timeout: 3)
        )
        XCTAssertFalse(app.staticTexts["Webpage"].exists)
        app.staticTexts["example.com/news"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Webpage"].waitForExistence(timeout: 2))
    }

    func testSlowActivityRefreshReturnsListToRestingPosition() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "1500"
        app.launch()

        XCTAssertTrue(
            app.segmentedControls["connection-type"].waitForExistence(timeout: 3)
        )
        app.onboardingShortcut("onboarding-demo").tap()

        let activityTab = app.tabBars.firstMatch.buttons["Activity"]
        XCTAssertTrue(activityTab.waitForExistence(timeout: 15))
        activityTab.tap()

        let historyCard = app.buttons[
            "history-card-history-demo-photo"
        ].firstMatch
        XCTAssertTrue(historyCard.waitForExistence(timeout: 15))
        let restingMinY = historyCard.frame.minY

        let scrollView = app.scrollViews.firstMatch
        XCTAssertTrue(scrollView.exists)
        scrollView.swipeDown()

        XCTAssertTrue(historyCard.waitForExistence(timeout: 2))
        XCTAssertEqual(
            historyCard.frame.minY,
            restingMinY,
            accuracy: 3,
            "The list must return before the delayed server refresh finishes."
        )
    }

    func testDashboardCardsReorderWithLongPressDrag() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchArguments += ["-dashboardLayoutMode", "cards"]
        app.launch()
        XCTAssertTrue(app.onboardingShortcut("onboarding-demo").waitForExistence(timeout: 3))
        app.onboardingShortcut("onboarding-demo").tap()
        app.buttons["Dashboards"].firstMatch.tap()

        let photoFrame = app.staticTexts["dashboard-title-photo-frame-display-picpak-kitchen"]
        let pantry = app.staticTexts["dashboard-title-pantry-display-picpak-kitchen"]
        let list = app.scrollViews["dashboard-list"]
        for _ in 0..<5 where !photoFrame.isHittable || !pantry.isHittable {
            list.swipeUp()
        }
        XCTAssertTrue(photoFrame.isHittable)
        XCTAssertTrue(pantry.isHittable)
        func precedes(_ first: XCUIElement, _ second: XCUIElement) -> Bool {
            let a = first.frame
            let b = second.frame
            return abs(a.minY - b.minY) < 1 ? a.minX < b.minX : a.minY < b.minY
        }
        let first = precedes(photoFrame, pantry) ? photoFrame : pantry
        let second = precedes(photoFrame, pantry) ? pantry : photoFrame
        second.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.45,
            thenDragTo: first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        )
        let reordered = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in precedes(second, first) }, object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [reordered], timeout: 5), .completed)
    }

    private func scrollToButton(_ button: XCUIElement, app: XCUIApplication) {
        let identifier = button.identifier.isEmpty ? button.label : button.identifier
        let region = app.scrollViews.containing(.button, identifier: identifier).firstMatch
        for _ in 0..<6 where !button.isHittable {
            let start = region.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.8))
            let end = region.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.15))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(button.isHittable)
    }

    private func assertPreview(
        _ preview: XCUIElement,
        hasAspectRatio expectedRatio: CGFloat,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertTrue(preview.waitForExistence(timeout: 2), file: file, line: line)
        XCTAssertGreaterThan(preview.frame.height, 0, file: file, line: line)
        XCTAssertEqual(
            preview.frame.width / preview.frame.height,
            expectedRatio,
            accuracy: 0.03,
            file: file,
            line: line
        )
    }

    func testChineseAccessibilityScreensInDarkMode() {
        exerciseReadabilityScreens(app: readabilityApp(), largeText: true, prefix: "Chinese AX5 dark")
    }

    func testAccessibilitySemanticsAndHitRegions() throws {
        let app = readabilityApp(largeText: false)
        app.launch()
        func audit(_ name: String) throws {
            readabilityAttachment(app, "Accessibility audit \(name)")
            // Font/contrast audits flag native glass, search fields and hidden icon
            // glyphs. Cover those separately with AX5 screenshots and VoiceOver.
            try app.performAccessibilityAudit(for: [.hitRegion, .sufficientElementDescription, .trait])
        }
        XCTAssertTrue(app.onboardingShortcut("onboarding-demo").waitForExistence(timeout: 5))
        try audit("onboarding")
        app.onboardingShortcut("onboarding-demo").tap()
        XCTAssertTrue(app.buttons["root-settings"].waitForExistence(timeout: 5))
        try audit("displays")
        app.buttons["root-settings"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 3))
        try audit("settings")
        app.buttons["完成"].tap()
        app.tabBars.firstMatch.buttons["图库"].tap()
        XCTAssertTrue(app.buttons["gallery-folder-folder_family"].waitForExistence(timeout: 4))
        try audit("gallery")
        app.tabBars.firstMatch.buttons["显示屏"].tap()
        app.buttons["manage-lineups"].tap()
        XCTAssertTrue(app.buttons["lineup-card-kitchen-deck"].waitForExistence(timeout: 4))
        try audit("lineups")
        app.buttons["lineup-card-kitchen-deck"].tap()
        XCTAssertTrue(app.switches["lineup-enabled-on"].waitForExistence(timeout: 4))
        try audit("lineup detail")
        app.tabBars.firstMatch.buttons["图库"].tap()
        XCTAssertTrue(app.buttons["root-send-action"].waitForExistence(timeout: 4))
        app.buttons["root-send-action"].tap()
        XCTAssertTrue(app.buttons["root-send-close"].waitForExistence(timeout: 4))
        try audit("send")
    }

    func testVoiceOverPrimaryFlow() throws {
#if compiler(>=6.4)
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver service requires iOS 27.") }
        let voiceOver = XCUIDevice.shared.voiceOverService
        restoreVoiceOverEnabled = voiceOver.isEnabled
        try voiceOver.disable()
        let app = readabilityApp(largeText: false)
        app.launch()
        XCTAssertTrue(app.onboardingShortcut("onboarding-demo").waitForExistence(timeout: 5))
        app.onboardingShortcut("onboarding-demo").tap()
        XCTAssertTrue(app.buttons["root-settings"].waitForExistence(timeout: 5))
        try voiceOver.enable()
        var speech = [try voiceOver.currentSpeech().utterance]
        for _ in 0..<16 {
            let next = try voiceOver.moveForward().utterance
            print("VOICEOVER_NEXT", next)
            speech.append(next)
            if next.contains("活动") && next.contains("4 of 4") { break }
        }
        XCTAssertEqual(speech.filter { $0.contains("Desk") }.count, 1, speech.joined(separator: "\n"))
        XCTAssertEqual(speech.filter { $0.contains("Kitchen") }.count, 1, speech.joined(separator: "\n"))
        XCTAssertTrue(speech.contains { $0.contains("管理播放队列") })
        XCTAssertTrue(speech.contains { $0.contains("显示屏") && $0.contains("selected") })
        XCTAssertFalse(speech.joined().unicodeScalars.contains { (0xE000...0xF8FF).contains($0.value) })
        var settingsFocused = false
        for _ in 0..<16 {
            let previous = try voiceOver.moveBackward().utterance
            if previous.contains("设置") {
                settingsFocused = true
                break
            }
        }
        XCTAssertTrue(settingsFocused)
        app.buttons["root-settings"].doubleTap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 4))
        let modalSpeech = try voiceOver.currentSpeech().utterance
        print("VOICEOVER_MODAL_FOCUS", modalSpeech)
        XCTAssertFalse(modalSpeech.contains("Kitchen") || modalSpeech.contains("Desk"))
#else
        throw XCTSkip("VoiceOver service requires the iOS 27 SDK.")
#endif
    }

    func testVoiceOverGalleryPhotoSemantics() throws {
#if compiler(>=6.4)
        guard #available(iOS 27.0, *) else { throw XCTSkip("VoiceOver service requires iOS 27.") }
        let voiceOver = XCUIDevice.shared.voiceOverService
        restoreVoiceOverEnabled = voiceOver.isEnabled
        try voiceOver.disable()
        let app = readabilityApp(largeText: false)
        app.launchEnvironment["TESSERAE_UI_TEST_GALLERY_GRID_MODE"] = "square"
        app.launchEnvironment["TESSERAE_UI_TEST_GALLERY_GRID_COLUMNS"] = "3"
        app.launch()
        XCTAssertTrue(app.onboardingShortcut("onboarding-demo").waitForExistence(timeout: 5))
        app.onboardingShortcut("onboarding-demo").tap()
        XCTAssertTrue(app.buttons["root-settings"].waitForExistence(timeout: 5))
        // The native tab bar briefly exposes its outgoing label and final button
        // during the onboarding transition. Wait for an unambiguous target.
        let galleryTabs = app.tabBars.firstMatch.buttons.matching(identifier: "图库")
        let settledTabs = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "count == 1"), object: galleryTabs
        )
        XCTAssertEqual(XCTWaiter.wait(for: [settledTabs], timeout: 5), .completed)
        galleryTabs.element.tap()
        let family = app.buttons["gallery-folder-folder_family"]
        XCTAssertTrue(family.waitForExistence(timeout: 4))
        family.tap()
        let thumbnail = app.buttons["gallery-image-image_family_01"]
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 4))
        thumbnail.tap()
        let preview = app.buttons["gallery-image-preview-image_family_01"]
        XCTAssertTrue(preview.waitForExistence(timeout: 4))
        preview.tap()
        let photo = app.descendants(matching: .any)["gallery-immersive-photo-image_family_01"]
        XCTAssertTrue(photo.waitForExistence(timeout: 4))
        try voiceOver.enable()
        var spoken = try voiceOver.currentSpeech().utterance
        for _ in 0..<8 where !spoken.contains("1.00") {
            spoken = try voiceOver.moveForward().utterance
        }
        print("VOICEOVER_PHOTO", spoken)
        XCTAssertTrue(spoken.contains("1.00"))
        XCTAssertTrue(spoken.contains("照片"))
        XCTAssertTrue(spoken.localizedCaseInsensitiveContains("adjustable") || spoken.contains("可调整"), spoken)
#else
        throw XCTSkip("VoiceOver service requires the iOS 27 SDK.")
#endif
    }

    func testLongDisplayNamesAtAccessibilitySize() {
        exerciseLongDisplayNames(largeText: true)
    }

    func testLongDisplayNamesAtStandardSize() {
        exerciseLongDisplayNames(largeText: false)
    }

    private func exerciseLongDisplayNames(largeText: Bool) {
        let app = readabilityApp(largeText: largeText)
        app.launchEnvironment["TESSERAE_UI_TEST_LONG_DISPLAY_NAMES"] = "1"
        app.launch()
        let demo = app.onboardingShortcut("onboarding-demo")
        XCTAssertTrue(demo.waitForExistence(timeout: 5))
        for _ in 0..<10 where !demo.isHittable { app.swipeUp() }
        demo.tap()
        XCTAssertTrue(app.buttons["root-settings"].waitForExistence(timeout: 5))
        let desk = app.buttons["display-card-e1004-desk"]
        // A persisted reorder can put the other long card first. LazyVStack
        // creates the second card only after scrolling near it.
        for _ in 0..<12 where !desk.exists { app.swipeUp() }
        XCTAssertTrue(desk.exists)
        XCTAssertTrue(desk.label.contains("第二工作区"))
        let prefix = largeText ? "SE AX5 long names" : "SE standard long names"
        readabilityAttachment(app, "\(prefix) displays")
        if largeText {
            app.swipeUp()
            readabilityAttachment(app, "\(prefix) display name wrapping")
            app.swipeUp()
            readabilityAttachment(app, "\(prefix) display hardware")
        }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let portrait = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in app.frame.height > app.frame.width }, object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [portrait], timeout: 5), .completed)
        XCTAssertTrue(app.buttons["root-send-action"].firstMatch.isHittable)
        readabilityAttachment(app, "\(prefix) portrait after device turn")
        XCUIDevice.shared.orientation = .portrait

        app.buttons["root-send-action"].tap()
        let deskTarget = app.buttons["send-display-e1004-desk"]
        let kitchenTarget = app.buttons["send-display-picpak-kitchen"]
        XCTAssertTrue(deskTarget.waitForExistence(timeout: 4))
        XCTAssertTrue(deskTarget.label.contains("第二工作区"))
        XCTAssertTrue(deskTarget.isSelected || kitchenTarget.isSelected)
        for _ in 0..<10 where !kitchenTarget.isHittable { app.swipeUp() }
        XCTAssertTrue(kitchenTarget.isHittable)
        XCTAssertTrue(kitchenTarget.label.contains("东侧窗边"))
        let wasSelected = kitchenTarget.isSelected
        kitchenTarget.tap()
        XCTAssertEqual(kitchenTarget.isSelected, !wasSelected)
        if wasSelected {
            kitchenTarget.tap()
            XCTAssertTrue(kitchenTarget.isSelected)
        }
        readabilityAttachment(app, "\(prefix) selected targets")
        app.buttons["root-send-close"].tap()

        let manage = app.buttons["manage-lineups"]
        for _ in 0..<12 where !manage.isHittable { app.swipeDown() }
        manage.tap()
        let lineup = app.buttons["lineup-card-kitchen-deck"]
        XCTAssertTrue(lineup.waitForExistence(timeout: 4))
        for _ in 0..<8 where !lineup.isHittable { app.swipeUp() }
        lineup.tap()
        app.buttons["lineup-edit"].tap()
        let name = app.textFields["lineup-editor-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        name.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(name.isHittable)
        readabilityAttachment(app, "\(prefix) editor keyboard")
        XCTAssertTrue(app.buttons["lineup-editor-exit"].isHittable)
    }

    func testChineseScreensInLightMode() {
        exerciseReadabilityScreens(app: readabilityApp(largeText: false, scheme: "light"), largeText: false, prefix: "Chinese standard light")
    }

    private func exerciseReadabilityScreens(app: XCUIApplication, largeText: Bool, prefix: String) {
        app.launch()
        let demo = app.onboardingShortcut("onboarding-demo")
        XCTAssertTrue(demo.waitForExistence(timeout: 5))
        for _ in 0..<10 where !demo.isHittable { app.swipeUp() }
        readabilityAttachment(app, "\(prefix) onboarding actions")
        XCTAssertTrue(demo.isHittable)
        demo.tap()
        let settings = app.buttons["root-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        readabilityAttachment(app, "\(prefix) displays")
        if largeText {
            app.swipeUp()
            readabilityAttachment(app, "\(prefix) display metrics")
        }
        settings.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["触感反馈"].exists)
        readabilityAttachment(app, "\(prefix) settings")
        app.swipeUp()
        readabilityAttachment(app, "\(prefix) settings privacy")
        app.buttons["完成"].tap()

        app.tabBars.firstMatch.buttons["图库"].tap()
        let family = app.buttons["gallery-folder-folder_family"]
        XCTAssertTrue(family.waitForExistence(timeout: 4))
        if largeText { XCTAssertGreaterThan(family.frame.width, app.frame.width * 0.8) }
        readabilityAttachment(app, "\(prefix) gallery folders")
        family.tap()
        XCTAssertTrue(app.buttons["gallery-add-photos"].waitForExistence(timeout: 4))
        readabilityAttachment(app, "\(prefix) gallery photos")

        app.tabBars.firstMatch.buttons["显示屏"].tap()
        app.buttons["manage-lineups"].tap()
        let lineup = app.buttons["lineup-card-kitchen-deck"]
        XCTAssertTrue(lineup.waitForExistence(timeout: 4))
        for _ in 0..<6 where !lineup.isHittable { app.swipeUp() }
        if largeText { XCTAssertGreaterThan(lineup.frame.height, 100) }
        readabilityAttachment(app, "\(prefix) Lineups")
        lineup.tap()
        let enabled = app.switches["lineup-enabled-on"]
        XCTAssertTrue(enabled.waitForExistence(timeout: 4))
        enabled.tap()
        XCTAssertTrue(app.switches["lineup-enabled-off"].waitForExistence(timeout: 3))
        readabilityAttachment(app, "\(prefix) Lineup detail")
        app.buttons["lineup-edit"].tap()
        XCTAssertTrue(app.textFields["lineup-editor-name"].waitForExistence(timeout: 4))
        readabilityAttachment(app, "\(prefix) Lineup editor")
        app.buttons["lineup-editor-exit"].tap()
    }

    func testChineseAccessibilityBluetoothMaintenanceInDarkMode() {
        let app = readabilityApp()
        app.launchEnvironment["TESSERAE_UI_TEST_PICPAK_BLE"] = "1"
        app.launch()
        let nearby = app.onboardingShortcut("onboarding-nearby-devices")
        XCTAssertTrue(nearby.waitForExistence(timeout: 4))
        for _ in 0..<10 where !nearby.isHittable { app.swipeUp() }
        nearby.tap()
        XCTAssertTrue(app.navigationBars["附近设备"].waitForExistence(timeout: 4))
        readabilityAttachment(app, "Chinese AX5 dark nearby displays")
        let guide = app.buttons["nearby-maintenance-guide"]
        XCTAssertTrue(guide.isHittable)
        guide.tap()
        let instructions = app.staticTexts["刷新键长按 3 秒，PicPak 按键长按 10 秒。"]
        XCTAssertTrue(instructions.waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["请在 20 秒前松手。"].isHittable)
        readabilityAttachment(app, "Chinese AX5 dark Maintenance Mode guide")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
        XCTAssertTrue(instructions.waitForNonExistence(timeout: 3))
        app.buttons.containing(.staticText, identifier: "Tesserae-A1B2C3").firstMatch.tap()
        let proceed = app.buttons["继续"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 4))
        for _ in 0..<4 where !proceed.isHittable { app.swipeUp() }
        XCTAssertTrue(proceed.isHittable)
        readabilityAttachment(app, "Chinese AX5 dark Bluetooth introduction")
        proceed.tap()
        let code = app.buttons["输入 6 位验证码"]
        XCTAssertTrue(code.waitForExistence(timeout: 3))
        for _ in 0..<4 where !code.isHittable { app.swipeUp() }
        assertVerificationButtonsMatch(app.buttons["扫描验证码"], code)
        readabilityAttachment(app, "Chinese AX5 dark Bluetooth verification")
        code.tap()
        XCTAssertTrue(app.navigationBars["维护"].waitForExistence(timeout: 4))
        let speed = app.buttons["nearby-refresh-speed"]
        for _ in 0..<6 where !speed.isHittable { app.swipeUp() }
        XCTAssertTrue(speed.isHittable)
        readabilityAttachment(app, "Chinese AX5 dark Bluetooth maintenance")
        speed.tap()
        XCTAssertTrue(app.buttons["10 秒"].waitForExistence(timeout: 3))
        app.buttons["10 秒"].tap()
        XCTAssertTrue(app.navigationBars["维护"].exists)
    }

    private func assertVerificationButtonsMatch(_ scan: XCUIElement, _ code: XCUIElement) {
        XCTAssertTrue(scan.waitForExistence(timeout: 3))
        XCTAssertTrue(code.waitForExistence(timeout: 3))
        let scanFrame = scan.frame
        let codeFrame = code.frame
        XCTAssertEqual(scanFrame.minX, codeFrame.minX, accuracy: 1)
        XCTAssertEqual(scanFrame.width, codeFrame.width, accuracy: 1)
        XCTAssertEqual(scanFrame.height, codeFrame.height, accuracy: 1)
        XCTAssertGreaterThanOrEqual(scanFrame.height.rounded(), 44)
        XCTAssertGreaterThanOrEqual(codeFrame.height.rounded(), 44)
    }

    private func readabilityApp(largeText: Bool = true, scheme: String = "dark") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "0"
        app.launchEnvironment["TESSERAE_UI_TEST_COLOR_SCHEME"] = scheme
        app.launchArguments += [
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
        ]
        if largeText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        return app
    }

    private func readabilityAttachment(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testSimplifiedChineseOnboarding() {
        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(zh-Hans)",
            "-AppleLocale", "zh_CN",
        ]
        let verifiesAppleEntry = ProcessInfo.processInfo.environment["TESSERAE_VERIFY_APPLE_BETA_ENTRY"] == "1"
        if verifiesAppleEntry {
            app.launchEnvironment["TESSERAE_CLOUD_TEST_NAMESPACE"] = UUID().uuidString
        } else {
            app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        }
        app.launchEnvironment["TESSERAE_UI_TEST_COLOR_SCHEME"] = "dark"
        app.launch()

        let connectionType = app.segmentedControls["connection-type"]
        XCTAssertTrue(connectionType.waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Tesserae 伴侣"].exists)
        let nearby = app.buttons["onboarding-nearby-devices"]
        let demo = app.buttons["onboarding-demo"]
        XCTAssertTrue(nearby.isHittable)
        XCTAssertEqual(nearby.label, "附近设备")
        XCTAssertTrue(demo.isHittable)
        XCTAssertEqual(demo.label, "演示模式")
        XCTAssertFalse(app.buttons["展开更多"].exists)
        XCTAssertFalse(app.buttons["更多选项"].exists)
        XCTAssertTrue(connectionType.buttons["自建"].isSelected)
        let manualAddress = app.buttons["输入服务器地址"]
        XCTAssertTrue(manualAddress.exists)
        let manualAddressHeight = manualAddress.frame.height
        XCTAssertFalse(app.buttons["cloud-signin"].exists)
        XCTAssertFalse(app.buttons["扫描配对二维码"].exists)
        readabilityAttachment(app, "Self-hosted onboarding in Simplified Chinese")

        connectionType.buttons["云端"].tap()
        XCTAssertTrue(connectionType.buttons["云端"].isSelected)
        let email = app.buttons["cloud-signin"]
        XCTAssertTrue(email.isHittable)
        XCTAssertEqual(email.label, "通过邮箱继续")
        XCTAssertEqual(email.frame.height, manualAddressHeight, accuracy: 1)
        if verifiesAppleEntry {
            let apple = app.buttons["cloud-signin-apple"]
            XCTAssertTrue(apple.isHittable)
            XCTAssertEqual(apple.frame.width, email.frame.width, accuracy: 1)
            XCTAssertEqual(apple.frame.height, email.frame.height, accuracy: 1)
        }
        XCTAssertFalse(app.buttons["输入服务器地址"].exists)
        readabilityAttachment(app, "Cloud onboarding in Simplified Chinese dark mode")

        app.onboardingShortcut("onboarding-demo").tap()
        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.buttons["显示屏"].waitForExistence(timeout: 3))
        XCTAssertTrue(tabBar.buttons["仪表盘"].exists)
        XCTAssertTrue(tabBar.buttons["图库"].exists)
        XCTAssertTrue(tabBar.buttons["活动"].exists)
        XCTAssertTrue(app.buttons["root-send-action"].exists)
        XCTAssertFalse(app.staticTexts["演示数据"].exists)
        XCTAssertTrue(
            app.descendants(matching: .any)["最近在线"].exists
        )
    }

    func testDemoSendShowsPreviewAndRecordsActivity() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launch()

        XCTAssertTrue(app.segmentedControls["connection-type"].waitForExistence(timeout: 3))
        app.onboardingShortcut("onboarding-demo").tap()

        XCTAssertTrue(
            app.buttons["root-send-action"].waitForExistence(timeout: 3)
        )
        app.buttons["root-send-action"].tap()

        let deskTarget = app.buttons["send-display-e1004-desk"]
        let kitchenTarget = app.buttons["send-display-picpak-kitchen"]
        XCTAssertTrue(deskTarget.waitForExistence(timeout: 2))
        XCTAssertTrue(kitchenTarget.exists)
        XCTAssertFalse(app.staticTexts["Image Fit"].exists)
        XCTAssertFalse(app.buttons["Stretch"].exists)
        XCTAssertFalse(app.buttons["Center"].exists)
        XCTAssertFalse(app.buttons["More"].exists)
        let previewPicker = app.descendants(matching: .any)[
            "send-preview-display-picker"
        ]
        let previewPickerButton = app.buttons["send-preview-display-picker"]
        XCTAssertTrue(previewPicker.waitForExistence(timeout: 2))
        XCTAssertFalse(previewPickerButton.exists)
        for _ in 0..<4 where !deskTarget.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(deskTarget.isHittable)
        let targetList = app.staticTexts["Displays"].firstMatch
        XCTAssertTrue(targetList.waitForExistence(timeout: 2))
        let initialTargetListY = targetList.frame.minY
        let initiallySelectedTarget = previewPicker.label.contains("Kitchen")
            ? kitchenTarget
            : deskTarget
        let secondTarget = previewPicker.label.contains("Kitchen")
            ? deskTarget
            : kitchenTarget
        XCTAssertTrue(initiallySelectedTarget.isHittable)
        initiallySelectedTarget.tap()
        XCTAssertTrue(previewPicker.label.contains("None selected"))
        XCTAssertFalse(previewPickerButton.exists)
        XCTAssertEqual(
            targetList.frame.minY,
            initialTargetListY,
            accuracy: 1
        )
        initiallySelectedTarget.tap()
        XCTAssertFalse(previewPicker.label.contains("None selected"))
        secondTarget.tap()
        XCTAssertEqual(
            targetList.frame.minY,
            initialTargetListY,
            accuracy: 1
        )
        XCTAssertTrue(previewPickerButton.waitForExistence(timeout: 2))
        let previewPickerFrame = previewPicker.frame
        let previewWasKitchen = previewPicker.label.contains("Kitchen")
        previewPickerButton.tap()
        let otherPreviewOption = app.buttons[
            previewWasKitchen
                ? "send-preview-display-e1004-desk"
                : "send-preview-display-picpak-kitchen"
        ]
        XCTAssertTrue(otherPreviewOption.waitForExistence(timeout: 2))
        otherPreviewOption.tap()
        XCTAssertEqual(
            previewPicker.frame.midX,
            previewPickerFrame.midX,
            accuracy: 1
        )
        XCTAssertTrue(
            previewPicker.label.contains(
                previewWasKitchen ? "Desk" : "Kitchen"
            )
        )
        XCTAssertTrue(previewPicker.label.contains("·"))
        XCTAssertTrue(previewPicker.label.contains("×"))
        for _ in 0..<4 where kitchenTarget.frame.minY < 110 {
            app.swipeDown()
        }
        XCTAssertGreaterThanOrEqual(kitchenTarget.frame.minY, 110)
        let targetListYBeforeKitchenToggle = targetList.frame.minY
        kitchenTarget.tap()
        XCTAssertEqual(
            targetList.frame.minY,
            targetListYBeforeKitchenToggle,
            accuracy: 1
        )
        XCTAssertTrue(previewPickerButton.waitForNonExistence(timeout: 2))
        kitchenTarget.tap()
        XCTAssertTrue(previewPickerButton.waitForExistence(timeout: 2))
        previewPickerButton.tap()
        let deskPreviewOption = app.buttons[
            "send-preview-display-e1004-desk"
        ]
        XCTAssertTrue(deskPreviewOption.waitForExistence(timeout: 2))
        deskPreviewOption.tap()

        app.buttons["Use Sample"].tap()
        let changePhoto = app.buttons["send-change-photo"]
        XCTAssertTrue(changePhoto.waitForExistence(timeout: 2))
        XCTAssertFalse(
            app.descendants(matching: .any)["send-preview-metadata"].exists
        )
        XCTAssertTrue(previewPicker.label.contains("Desk"))
        XCTAssertTrue(previewPicker.label.contains("·"))
        XCTAssertTrue(previewPicker.label.contains("×"))
        XCTAssertFalse(app.staticTexts["Previewing on"].exists)
        XCTAssertLessThan(changePhoto.frame.maxY, previewPicker.frame.minY)
        let panelPreview = app.descendants(matching: .any)["send-panel-preview"]
        XCTAssertTrue(panelPreview.waitForExistence(timeout: 2))
        let portraitPreviewValue = (
            panelPreview.value as? String ?? ""
        ).replacingOccurrences(of: ",", with: "")
        XCTAssertTrue(portraitPreviewValue.contains("fill"))
        XCTAssertTrue(
            portraitPreviewValue.contains("1200 by 1600")
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["selected-image-preview"]
                .waitForExistence(timeout: 2)
        )
        let imagePreview = app.descendants(matching: .any)[
            "selected-image-preview"
        ]
        XCTAssertGreaterThanOrEqual(
            imagePreview.frame.minX,
            panelPreview.frame.minX - 1
        )
        XCTAssertLessThanOrEqual(
            imagePreview.frame.maxX,
            panelPreview.frame.maxX + 1
        )
        let fitToggle = app.buttons["photo-fit-toggle"]
        XCTAssertEqual(fitToggle.value as? String, "Fill Display")
        fitToggle.tap()
        XCTAssertTrue((panelPreview.value as? String)?.contains("fit") == true)
        fitToggle.tap()
        XCTAssertTrue((panelPreview.value as? String)?.contains("fill") == true)
        XCTAssertTrue(
            app.descendants(matching: .any)["send-framing-hint"]
                .waitForExistence(timeout: 2)
        )
        let framingZoom = app.descendants(matching: .any)[
            "send-framing-zoom"
        ]
        let resetFraming = app.descendants(matching: .any)[
            "send-framing-reset"
        ]
        XCTAssertTrue(framingZoom.exists)
        XCTAssertTrue(resetFraming.exists)
        let initialZoom = framingZoom.label
        XCTAssertFalse(resetFraming.isEnabled)
        let leadingPreviewGutter = imagePreview.frame.minX
            - panelPreview.frame.minX
        XCTAssertGreaterThan(leadingPreviewGutter, 4)
        let framingBeforeOutsideDrag = panelPreview.value as? String
        let outsideDragStart = panelPreview.coordinate(
            withNormalizedOffset: CGVector(dx: 0, dy: 0)
        ).withOffset(
            CGVector(
                dx: leadingPreviewGutter / 2,
                dy: imagePreview.frame.midY - panelPreview.frame.minY
            )
        )
        let outsideDragEnd = outsideDragStart.withOffset(
            CGVector(dx: min(20, leadingPreviewGutter / 3), dy: 0)
        )
        outsideDragStart.press(
            forDuration: 0.05,
            thenDragTo: outsideDragEnd
        )
        XCTAssertEqual(
            panelPreview.value as? String,
            framingBeforeOutsideDrag
        )
        imagePreview.pinch(withScale: 1.6, velocity: 1)
        expectation(
            for: NSPredicate(format: "isHittable == true"),
            evaluatedWith: resetFraming
        )
        waitForExpectations(timeout: 3)
        XCTAssertNotEqual(framingZoom.label, initialZoom)
        let portraitZoom = framingZoom.label
        XCTAssertTrue(resetFraming.isEnabled)
        XCTAssertGreaterThanOrEqual(
            imagePreview.frame.minX,
            panelPreview.frame.minX - 1
        )
        XCTAssertLessThanOrEqual(
            imagePreview.frame.maxX,
            panelPreview.frame.maxX + 1
        )
        previewPickerButton.tap()
        let kitchenFramingOption = app.buttons[
            "send-preview-display-picpak-kitchen"
        ]
        XCTAssertTrue(kitchenFramingOption.waitForExistence(timeout: 2))
        kitchenFramingOption.tap()
        XCTAssertTrue(previewPicker.label.contains("Kitchen"))
        XCTAssertEqual(framingZoom.label, initialZoom)
        XCTAssertFalse(resetFraming.isEnabled)

        previewPickerButton.tap()
        let deskFramingOption = app.buttons[
            "send-preview-display-e1004-desk"
        ]
        XCTAssertTrue(deskFramingOption.waitForExistence(timeout: 2))
        deskFramingOption.tap()
        XCTAssertTrue(previewPicker.label.contains("Desk"))
        XCTAssertEqual(framingZoom.label, portraitZoom)
        XCTAssertTrue(resetFraming.isEnabled)
        let previewScreenshot = XCTAttachment(screenshot: app.screenshot())
        previewScreenshot.name = "Send Fill Preview"
        previewScreenshot.lifetime = .keepAlways
        add(previewScreenshot)
        let previewSendButton = app.buttons["Send to Displays"]
        XCTAssertFalse(app.switches["send-override-quiet-hours"].exists)
        XCTAssertTrue(previewSendButton.isEnabled)
        previewSendButton.tap()

        let sentBanner = app.descendants(matching: .any)[
            "send-success-banner"
        ]
        XCTAssertTrue(sentBanner.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["root-send-close"].waitForNonExistence(timeout: 3))
        app.buttons["Activity"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Shared Photo"].waitForExistence(timeout: 2))
        XCTAssertTrue(
            app.descendants(matching: .any).matching(
                NSPredicate(
                    format: "identifier BEGINSWITH %@",
                    "history-status-"
                )
            ).firstMatch.exists
        )
    }

    func testAutoFramingAppliesResetsAndSends() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_AUTO_FRAMING"] = "1"
        app.launch()
        XCTAssertTrue(app.onboardingShortcut("onboarding-demo").waitForExistence(timeout: 5))
        app.onboardingShortcut("onboarding-demo").tap()
        XCTAssertTrue(app.buttons["root-send-action"].waitForExistence(timeout: 5))
        app.buttons["root-send-action"].tap()
        let picker = app.descendants(matching: .any)["send-preview-display-picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 3))
        if !picker.label.contains("Desk") { app.buttons["send-display-e1004-desk"].tap() }
        let sample = app.buttons["Use Sample"]
        for _ in 0..<3 where !sample.isHittable { app.swipeUp() }
        sample.tap()
        let auto = app.buttons["send-auto-framing"]
        XCTAssertTrue(auto.waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(auto.frame.width, 44 - 0.01)
        XCTAssertGreaterThanOrEqual(auto.frame.height, 44 - 0.01)
        let reset = app.buttons["send-framing-reset"]
        XCTAssertGreaterThanOrEqual(reset.frame.width, 44 - 0.01)
        XCTAssertGreaterThanOrEqual(reset.frame.height, 44 - 0.01)
        XCTAssertEqual(auto.value as? String, "Adjusted")
        let hint = app.descendants(matching: .any)["send-framing-hint"]
        XCTAssertTrue(hint.exists)
        let zoom = app.staticTexts["send-framing-zoom"]
        XCTAssertEqual(zoom.label, "2.0×")
        XCTAssertTrue(reset.isEnabled)
        let controls = app.descendants(matching: .any)["send-framing-controls"]
        let controlsHeight = controls.frame.height
        XCTAssertEqual(controlsHeight, 44, accuracy: 0.5)
        XCTAssertLessThanOrEqual(controls.frame.width, app.descendants(matching: .any)["send-panel-preview"].frame.width)
        XCTAssertLessThanOrEqual(hint.frame.maxX, auto.frame.minX + 1)
        XCTAssertLessThanOrEqual(auto.frame.maxX, zoom.frame.minX)
        XCTAssertFalse(app.staticTexts["Image Fit"].exists)
        let fitToggle = app.buttons["photo-fit-toggle"]
        XCTAssertGreaterThanOrEqual(fitToggle.frame.width, 44 - 0.01)
        let canvas = app.descendants(matching: .any)["selected-image-preview"]
        XCTAssertLessThanOrEqual(controls.frame.maxX, canvas.frame.maxX)
        XCTAssertGreaterThanOrEqual(controls.frame.minX, canvas.frame.minX)
        XCTAssertLessThanOrEqual(fitToggle.frame.maxX, canvas.frame.maxX)
        XCTAssertGreaterThanOrEqual(fitToggle.frame.minX, canvas.frame.minX)
        fitToggle.tap()
        let menuShot = XCTAttachment(screenshot: app.screenshot())
        menuShot.name = "Whole photo after one tap"
        menuShot.lifetime = .keepAlways
        add(menuShot)
        XCTAssertFalse(app.buttons["Blur"].exists)
        XCTAssertFalse(reset.exists)
        XCTAssertEqual(fitToggle.value as? String, "Show Entire Photo")
        fitToggle.tap()
        XCTAssertEqual(zoom.label, "2.0×")
        XCTAssertTrue(reset.isEnabled)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Auto Frame applied"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertFalse(app.staticTexts["send-auto-framing-feedback"].exists)
        XCTAssertFalse(app.buttons["send-framing-hint"].exists)
        reset.tap()
        XCTAssertFalse(reset.isEnabled)
        XCTAssertEqual(auto.value as? String, "Manual")
        XCTAssertEqual(controls.frame.height, controlsHeight, accuracy: 0.5)
        auto.tap()
        XCTAssertTrue(reset.isEnabled)
        auto.tap()
        XCTAssertEqual(auto.value as? String, "Unchanged")
        XCTAssertEqual(controls.frame.height, controlsHeight, accuracy: 0.5)
        XCTAssertLessThanOrEqual(hint.frame.maxX, auto.frame.minX + 1)
        XCTAssertLessThanOrEqual(auto.frame.maxX, zoom.frame.minX)
        let send = app.buttons["Send to Displays"]
        for _ in 0..<3 where !send.isHittable { app.swipeUp() }
        send.tap()
        XCTAssertTrue(app.descendants(matching: .any)["send-success-banner"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["root-send-close"].waitForNonExistence(timeout: 3))
    }

    func testLibraryReturnsToCurrentThumbnailAfterPaging() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "0"
        app.launchEnvironment["TESSERAE_UI_TEST_GALLERY_GRID_MODE"] = "square"
        app.launchEnvironment["TESSERAE_UI_TEST_GALLERY_GRID_COLUMNS"] = "3"
        app.launch()
        let demo = app.onboardingShortcut("onboarding-demo")
        XCTAssertTrue(demo.waitForExistence(timeout: 5))
        demo.tap()
        app.buttons["Library"].firstMatch.tap()
        let folder = app.buttons["gallery-folder-folder_family"]
        XCTAssertTrue(folder.waitForExistence(timeout: 3))
        folder.tap()
        let destination = app.buttons["gallery-image-image_family_03"]
        XCTAssertTrue(destination.waitForExistence(timeout: 3))
        let originalFrame = destination.frame
        app.buttons["gallery-image-image_family_02"].tap()
        let photo = app.buttons["gallery-image-preview-image_family_02"]
        XCTAssertTrue(photo.waitForExistence(timeout: 3))
        photo.swipeLeft()
        XCTAssertTrue(app.buttons["gallery-image-preview-image_family_03"].wait(for: \.isHittable, toEqual: true, timeout: 3))
        app.navigationBars["Photo"].buttons.firstMatch.tap()
        XCTAssertTrue(destination.waitForExistence(timeout: 3))
        XCTAssertTrue(destination.isHittable)
        XCTAssertEqual(destination.frame, originalFrame)
    }

    func testLibraryPhotoSendClosesBackToPhotoDetail() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "0"
        app.launch()
        XCTAssertTrue(app.onboardingShortcut("onboarding-demo").waitForExistence(timeout: 5))
        app.onboardingShortcut("onboarding-demo").tap()
        let library = app.buttons["Library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        library.tap()
        let folder = app.buttons["gallery-folder-folder_family"]
        XCTAssertTrue(folder.waitForExistence(timeout: 3))
        folder.tap()
        let photo = app.buttons["gallery-image-image_family_01"]
        XCTAssertTrue(photo.waitForExistence(timeout: 3))
        photo.tap()
        let sendPhoto = app.buttons["gallery-send-image"]
        XCTAssertTrue(sendPhoto.waitForExistence(timeout: 3))
        sendPhoto.tap()
        let send = app.buttons["send-submit"]
        XCTAssertTrue(send.waitForExistence(timeout: 3))
        scrollToButton(send, app: app)
        XCTAssertTrue(send.isEnabled)
        send.tap()
        XCTAssertTrue(app.buttons["root-send-close"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(sendPhoto.isHittable)
        app.navigationBars["Photo"].buttons.firstMatch.tap()
        XCTAssertTrue(photo.waitForExistence(timeout: 3))
        XCTAssertTrue(photo.isHittable)
    }

    func testFailedPhotoSendRetriesFromCapsuleAfterComposerCloses() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_DEMO_LATENCY_MS"] = "0"
        app.launchEnvironment["TESSERAE_UI_TEST_IMAGE_SEND_FAILURE_ONCE"] = "1"
        app.launch()
        XCTAssertTrue(app.onboardingShortcut("onboarding-demo").waitForExistence(timeout: 5))
        app.onboardingShortcut("onboarding-demo").tap()
        XCTAssertTrue(app.buttons["root-send-action"].waitForExistence(timeout: 5))
        app.buttons["root-send-action"].tap()

        let desk = app.buttons["send-display-e1004-desk"]
        let kitchen = app.buttons["send-display-picpak-kitchen"]
        XCTAssertTrue(desk.waitForExistence(timeout: 3))
        scrollToButton(desk, app: app)
        if !desk.isSelected { desk.tap() }
        if kitchen.isSelected { kitchen.tap() }
        XCTAssertTrue(desk.isSelected)
        XCTAssertFalse(kitchen.isSelected)

        let sample = app.buttons["Use Sample"]
        scrollToButton(sample, app: app)
        sample.tap()
        let image = app.descendants(matching: .any)["selected-image-preview"]
        XCTAssertTrue(image.waitForExistence(timeout: 3))
        image.pinch(withScale: 1.6, velocity: 1)
        let reset = app.buttons["send-framing-reset"]
        XCTAssertTrue(reset.waitForExistence(timeout: 3))
        XCTAssertTrue(reset.isEnabled)
        let preview = app.descendants(matching: .any)["send-panel-preview"]
        XCTAssertNotNil(preview.value as? String)

        let send = app.buttons["send-submit"]
        scrollToButton(send, app: app)
        send.tap()
        XCTAssertTrue(app.buttons["root-send-close"].waitForNonExistence(timeout: 3))
        let failure = app.descendants(matching: .any)["send-error-capsule"].firstMatch
        XCTAssertTrue(failure.waitForExistence(timeout: 5))
        XCTAssertEqual(failure.label, "Test send failed. Try again.")
        XCTAssertGreaterThan(failure.frame.midY, app.frame.midY)
        XCTAssertTrue(app.buttons["send-dismiss-error"].isHittable)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any)["send-success-banner"].exists)
        app.buttons["Retry"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["send-success-banner"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["root-send-close"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["root-send-action"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["root-send-action"].isHittable)
        app.buttons["root-send-action"].tap()
        XCTAssertTrue(app.buttons["Use Sample"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["send-change-photo"].exists,
            "A completed draft must not reappear when opening Send again.")
        XCTAssertFalse(app.buttons["send-submit"].isEnabled)
    }

    func testAutoFramingChineseAccessibilityLayout() {
        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_AUTO_FRAMING"] = "1"
        app.launchEnvironment["TESSERAE_UI_TEST_COLOR_SCHEME"] = "dark"
        app.launchArguments += [
            "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        XCTAssertTrue(app.onboardingShortcut("onboarding-demo").waitForExistence(timeout: 5))
        app.onboardingShortcut("onboarding-demo").tap()
        XCTAssertTrue(app.buttons["root-send-action"].waitForExistence(timeout: 5))
        app.buttons["root-send-action"].tap()
        let sample = app.buttons["使用示例"]
        for _ in 0..<6 where !sample.isHittable { app.swipeUp() }
        XCTAssertTrue(sample.isHittable)
        sample.tap()
        let auto = app.buttons["send-auto-framing"]
        XCTAssertTrue(auto.waitForExistence(timeout: 3))
        for _ in 0..<6 where !auto.isHittable { app.swipeDown() }
        XCTAssertTrue(auto.isHittable)
        XCTAssertEqual(auto.value as? String, "已调整")
        XCTAssertFalse(app.staticTexts["send-auto-framing-feedback"].exists)
        let panel = app.descendants(matching: .any)["send-panel-preview"]
        let image = app.descendants(matching: .any)["selected-image-preview"]
        let reset = app.buttons["send-framing-reset"]
        let controls = app.descendants(matching: .any)["send-framing-controls"]
        let hint = app.descendants(matching: .any)["send-framing-hint"]
        let zoom = app.staticTexts["send-framing-zoom"]
        XCTAssertGreaterThanOrEqual(auto.frame.minX, panel.frame.minX)
        XCTAssertGreaterThan(auto.frame.minY, image.frame.maxY)
        XCTAssertLessThanOrEqual(auto.frame.maxX, panel.frame.maxX)
        XCTAssertLessThanOrEqual(reset.frame.maxX, panel.frame.maxX)
        XCTAssertLessThanOrEqual(hint.frame.maxX, auto.frame.minX + 1)
        XCTAssertLessThanOrEqual(auto.frame.maxX, zoom.frame.minX)
        XCTAssertLessThanOrEqual(zoom.frame.maxX, reset.frame.minX)
        // Accessibility can round the shared bottom edge to slightly different values.
        XCTAssertLessThanOrEqual(controls.frame.maxY, panel.frame.maxY + 0.5)
        let target = app.descendants(matching: .any)["send-preview-display-picker"]
        XCTAssertGreaterThan(target.frame.minY, controls.frame.maxY)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Auto Frame Chinese accessibility"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertFalse(app.buttons["send-framing-hint"].exists)
        XCTAssertTrue(auto.isHittable)
        let fit = app.buttons["photo-fit-toggle"]
        for _ in 0..<8 where !fit.isHittable {
            // Scroll outside the photo, where a drag intentionally edits its crop.
            let isAbove = fit.frame.midY < app.frame.midY
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.75))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(
                    withNormalizedOffset: CGVector(dx: 0.96, dy: isAbove ? 0.95 : 0.25)
                ))
        }
        XCTAssertTrue(fit.isHittable)
        readabilityAttachment(app, "Chinese AX5 preview target full text")
        fit.tap()
        XCTAssertEqual(fit.value as? String, "显示完整照片")
        readabilityAttachment(app, "Chinese AX5 whole photo after one tap")
        XCTAssertFalse(app.buttons["send-auto-framing"].exists)
        XCTAssertTrue(fit.exists)
        fit.tap()
        XCTAssertTrue(auto.exists)
        XCTAssertEqual(zoom.label, "2.0×")
    }

    func testNativePanelPreviewAgainstFixtureServer() throws {
        let app = try makeFixtureApp()
        app.launchArguments += ["-AppleLocale", "en_GB", "-AppleLanguages", "(en)"]
        app.launch()
        connectUsingPrefilledFixtureAddress(in: app)
        let card = app.buttons["display-card-study"]
        for _ in 0..<4 where !card.waitForExistence(timeout: 2) || !card.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(card.isHittable)
        let all = app.descendants(matching: .any)
        let thumbnail = all["display-preview-study"].firstMatch
        XCTAssertTrue(thumbnail.wait(for: \.label, toEqual: "Server preview for Study", timeout: 10))
        attachLCDScreen(app, "Paired LCD display")
        card.tap()
        let preview = all["display-detail-preview-study"].firstMatch
        XCTAssertTrue(preview.wait(for: \.label, toEqual: "Native Screen", timeout: 10))
        XCTAssertTrue(app.staticTexts["Native Screen"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'First page of'")).firstMatch.exists)
        XCTAssertFalse(app.buttons["Next Screen"].exists)
        attachLCDScreen(app, "Paired LCD panel preview")
    }

    func testManualConnectionAgainstFixtureServer() throws {
        let app = try launchFixtureConnectedApp()
        XCTAssertFalse(app.staticTexts["Connected through Companion API"].exists)
    }

    func testRepairingSameFixtureServerResetsLibraryNavigation() throws {
        let app = try launchFixtureConnectedApp()
        let tabBar = app.tabBars.firstMatch
        let libraryTab = tabBar.buttons["Library"]
        XCTAssertTrue(libraryTab.waitForExistence(timeout: 5))
        libraryTab.tap()

        let family = app.buttons["gallery-folder-folder_family"]
        XCTAssertTrue(family.waitForExistence(timeout: 5))
        family.tap()
        let photo = app.buttons["gallery-image-image_family_01"]
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        photo.tap()
        let photoPager = app.descendants(matching: .any)["gallery-photo-pager"]
        XCTAssertTrue(photoPager.waitForExistence(timeout: 5))

        let displaysTab = tabBar.buttons["Displays"]
        displaysTab.tap()
        let settings = app.buttons["root-settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 3))
        settings.tap()
        let otherServers = app.buttons["choose-connection"]
        XCTAssertTrue(otherServers.waitForExistence(timeout: 3))
        otherServers.tap()
        XCTAssertTrue(app.navigationBars["Tesserae Connections"].waitForExistence(timeout: 3))

        // The same fixture returns the same instance ID. Only a fresh session
        // identity can reset the old Library path and the Settings presentation.
        connectUsingPrefilledFixtureAddress(in: app)
        let navigationReset = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                displaysTab.isSelected && displaysTab.isHittable
                    && !app.navigationBars["Settings"].exists
                    && !app.navigationBars["Connect Manually"].exists
            },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [navigationReset], timeout: 8), .completed)

        libraryTab.tap()
        XCTAssertTrue(family.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["gallery-create-folder"].exists)
        XCTAssertFalse(photoPager.exists)
        XCTAssertFalse(app.buttons["gallery-add-photos"].exists)
    }

    private func makeFixtureApp(savedConnections: Bool = false) throws -> XCUIApplication {
        let baseURL = "http://127.0.0.1:18765"
        guard
            let probeURL = URL(string: "\(baseURL)/api/app/v1"),
            (try? Data(contentsOf: probeURL)) != nil
        else {
            throw XCTSkip("Start Contracts/fixture_server.py on port 18765.")
        }

        let app = XCUIApplication()
        app.launchEnvironment["TESSERAE_SERVER_URL"] = baseURL
        app.launchEnvironment["TESSERAE_PAIRING_CODE"] = "482193"
        if savedConnections {
            app.launchEnvironment["TESSERAE_CLOUD_TEST_NAMESPACE"] = UUID().uuidString
        } else {
            app.launchEnvironment["TESSERAE_USE_IN_MEMORY_CREDENTIALS"] = "1"
        }
        return app
    }

    private func launchFixtureConnectedApp(savedConnections: Bool = false) throws -> XCUIApplication {
        let app = try makeFixtureApp(savedConnections: savedConnections)
        app.launch()

        connectUsingPrefilledFixtureAddress(in: app)

        let kitchen = app.buttons["display-card-picpak-kitchen"]
        if !kitchen.waitForExistence(timeout: 5) {
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = "Fixture connection hierarchy"
            hierarchy.lifetime = .keepAlways
            add(hierarchy)
            let alert = app.alerts["Something Went Wrong"]
            let details = alert.staticTexts.allElementsBoundByIndex
                .map { element in element.label }
                .joined(separator: " ")
            XCTFail(details.isEmpty ? "Live connection did not complete." : details)
        }
        return app
    }

    private func connectUsingPrefilledFixtureAddress(in app: XCUIApplication) {
        let selfHosted = app.segmentedControls["connection-type"].buttons["Self-Hosted"]
        XCTAssertTrue(selfHosted.waitForExistence(timeout: 3))
        selfHosted.tap()
        let enterAddress = app.buttons["Enter Server Address"]
        XCTAssertTrue(enterAddress.waitForExistence(timeout: 3))
        enterAddress.tap()
        XCTAssertTrue(app.textFields["Pairing code"].waitForExistence(timeout: 3))
        app.buttons["Connect"].tap()
    }

    func testLivePreviewsAgainstPairedServer() throws {
        guard ProcessInfo.processInfo.environment[
            "TESSERAE_EXPECT_LIVE_PREVIEWS"
        ] == "1" else {
            throw XCTSkip(
                "Set TESSERAE_EXPECT_LIVE_PREVIEWS on a paired physical device."
            )
        }

        let app = XCUIApplication()
        app.launch()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(
            tabBar.buttons["Displays"].waitForExistence(timeout: 10)
        )
        let displayPreview = app.descendants(matching: .any)
            .matching(
                NSPredicate(
                    format: "label BEGINSWITH %@",
                    "Server preview"
                )
            )
            .firstMatch
        XCTAssertTrue(displayPreview.waitForExistence(timeout: 10))

        tabBar.buttons["Dashboards"].tap()
        let dashboardPreview = app.descendants(matching: .any)
            .matching(
                NSPredicate(
                    format: "label BEGINSWITH %@",
                    "Cached visual preview"
                )
            )
            .firstMatch
        XCTAssertTrue(dashboardPreview.waitForExistence(timeout: 20))
    }

    func testBonjourDiscoveryAgainstAdvertisedFixture() throws {
        guard ProcessInfo.processInfo.environment[
            "TESSERAE_EXPECT_BONJOUR_FIXTURE"
        ] == "1" else {
            throw XCTSkip(
                "Set TESSERAE_EXPECT_BONJOUR_FIXTURE while advertising Tesserae Fixture."
            )
        }

        addUIInterruptionMonitor(withDescription: "Local Network") { alert in
            if alert.buttons["Allow"].exists {
                alert.buttons["Allow"].tap()
                return true
            }
            return false
        }

        let app = XCUIApplication()
        app.launch()
        let selfHosted = app.segmentedControls["connection-type"].buttons["Self-Hosted"]
        XCTAssertTrue(selfHosted.waitForExistence(timeout: 3))
        selfHosted.tap()
        app.tap()

        XCTAssertTrue(
            app.staticTexts["Tesserae Fixture"].waitForExistence(timeout: 8)
        )
    }
}
