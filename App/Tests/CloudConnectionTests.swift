import CryptoKit
import Foundation
import Security
import TesseraeKit
import UIKit
import XCTest
@testable import Tesserae_Companion

private struct CloudAppTestVault: SessionVault {
    let directory: URL
    func read(_ id: ConnectionID) throws -> Data? {
        let file = directory.appending(path: id.rawValue)
        return FileManager.default.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
    }
    func write(_ data: Data, for id: ConnectionID) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appending(path: id.rawValue), options: .atomic)
    }
}

private actor CloudAppHTTP: TesseraeHTTPTransporting {
    var bootstrap: [String: Any]
    var requests: [String] = []
    var status = 200
    private(set) var pairingRequest: URLRequest?
    var matchedDisplay: String?
    var held: [String: CheckedContinuation<Void, Never>] = [:]
    var blocked: Set<String> = []
    var png = Data([137, 80, 78, 71, 13, 10, 26, 10, 1])
    init(_ bootstrap: [String: Any]) { self.bootstrap = bootstrap }
    init(serializedBootstrap: Data) throws {
        guard let object = try JSONSerialization.jsonObject(with: serializedBootstrap) as? [String: Any] else {
            throw CloudReadError.invalidResponse
        }
        bootstrap = object
    }
    func matchDisplay(_ id: String) { matchedDisplay = id }
    func configure(status: Int) { self.status = status }
    func block(_ path: String) { blocked.insert(path) }
    func release(_ path: String) { blocked.remove(path); held.removeValue(forKey: path)?.resume() }
    func replacePreview() { png.append(2) }
    func setPreview(_ data: Data) { png = data }
    func deletePages() { bootstrap["pages"] = [] }
    func assignFirstPageToAllDisplays() {
        let page = (bootstrap["pages"] as! [[String: Any]])[0]
        let devices = bootstrap["devices"] as! [[String: Any]]
        bootstrap["devices"] = devices.map { device in
            var assigned = device
            assigned["page_id"] = page["id"]
            return assigned
        }
    }
    func deleteAllResources() { bootstrap["devices"] = []; bootstrap["pages"] = [] }
    func expandPages(_ count: Int) {
        let template = (bootstrap["pages"] as! [[String: Any]])[0]
        bootstrap["pages"] = (0..<count).map { index in
            var page = template; page["id"] = "cache-\(index)"; return page
        }
    }
    func reviseDevice() {
        var values = bootstrap["devices"] as! [[String: Any]]
        values[0]["name"] = "Latest device name"
        values[0]["last_seen_at"] = 1793770010
        bootstrap["devices"] = values
    }
    func revisePage() {
        var pages = bootstrap["pages"] as! [[String: Any]]
        pages[0]["updated_at"] = (pages[0]["updated_at"] as! Double) + 1
        bootstrap["pages"] = pages
        png.append(2)
    }
    func count(_ path: String) -> Int { requests.filter { $0 == path }.count }
    func send(_ request: URLRequest) async throws -> TesseraeHTTPResponse {
        let path = request.url!.path
        requests.append(path)
        let capturedStatus = status
        let capturedPreview = png
        if blocked.contains(path) { await withCheckedContinuation { held[path] = $0 } }
        if capturedStatus == -1 { throw URLError(.notConnectedToInternet) }
        if capturedStatus != 200 {
            return TesseraeHTTPResponse(data: Data(#"{"reason":"membership_removed"}"#.utf8), statusCode: capturedStatus, headers: ["Retry-After": "17"])
        }
        if path.hasSuffix("/device-pairing") {
            pairingRequest = request
            return TesseraeHTTPResponse(data: Data(#"{"code":"1234567890abcdefghijklmnopqrstuv"}"#.utf8),
                statusCode: 201)
        }
        if path.hasSuffix("/device-pairings") {
            pairingRequest = request
            let pairing = FirmwareDevicePairing(code: "482917", expiresAt: Date().addingTimeInterval(60))
            return TesseraeHTTPResponse(data: try TesseraeJSON.encoder().encode(pairing), statusCode: 201)
        }
        if path.hasSuffix("/devices/lookup") {
            let match: [String: Any] = ["device_id": matchedDisplay as Any? ?? NSNull()]
            return TesseraeHTTPResponse(data: try JSONSerialization.data(withJSONObject: match), statusCode: 200)
        }
        if path.hasSuffix(".png") { return TesseraeHTTPResponse(data: capturedPreview, statusCode: 200) }
        let body: [String: Any]
        if path.hasSuffix("/devices") { body = ["devices": bootstrap["devices"]!] }
        else if path.hasSuffix("/pages") { body = ["pages": bootstrap["pages"]!] }
        else { body = bootstrap }
        return TesseraeHTTPResponse(data: try JSONSerialization.data(withJSONObject: body), statusCode: 200)
    }
}

private final class CloudTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date()
    func now() -> Date { lock.withLock { date } }
    func advance(_ seconds: TimeInterval) { lock.withLock { date.addTimeInterval(seconds) } }
}

@MainActor
final class CloudConnectionTests: XCTestCase {
    private let issuer = URL(string: "http://localhost:9000")!
    private func vault() -> CloudLoginVault {
        CloudLoginVault(directory: URL.temporaryDirectory.appending(path: UUID().uuidString), service: "test.cloud.oauth.\(UUID())")
    }
    private func callback(_ attempt: PendingCloudLogin, extra: String = "code=one") -> URL {
        URL(string: PendingCloudLogin.callback + "?state=\(attempt.state)&" + extra)!
    }
    func testPKCEAndAtomicPersistentSingleUseCallback() throws {
        let store = vault()
        let attempt = try PendingCloudLogin(issuer: issuer)
        try store.replace(attempt)
        let query = Dictionary(uniqueKeysWithValues: URLComponents(url: attempt.authorizationURL, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value!) })
        XCTAssertEqual(query["redirect_uri"], PendingCloudLogin.callback)
        XCTAssertEqual(query["code_challenge_method"], "S256")
        XCTAssertEqual(query["resource"], issuer.appending(path: "api/t").absoluteString)
        XCTAssertEqual(query["scope"], PendingCloudLogin.scopes)
        XCTAssertNil(query["client_secret"])
        let otherProcessStore = CloudLoginVault(directory: store.directory, service: store.service)
        XCTAssertEqual(try store.claim(callback(attempt), issuer: issuer)?.0.id, attempt.id)
        XCTAssertNil(try otherProcessStore.claim(callback(attempt), issuer: issuer))
        XCTAssertTrue(try otherProcessStore.pending()!.consumed)
        try store.invalidate()
    }
    func testWrongStateDuplicateFieldsAndWrongCallbackLeaveAttemptUsable() throws {
        let store = vault(); let attempt = try PendingCloudLogin(issuer: issuer)
        try store.replace(attempt)
        for url in [URL(string: PendingCloudLogin.callback + "?state=wrong&code=x")!,
                    callback(attempt, extra: "code=x&code=y"),
                    URL(string: "com.charmmmz.tesseraecompanion://oauth/callback?state=\(attempt.state)&code=x")!] {
            XCTAssertThrowsError(try store.claim(url, issuer: issuer))
            XCTAssertFalse(try store.pending()!.consumed)
        }
        XCTAssertNotNil(try store.claim(callback(attempt), issuer: issuer))
        try store.invalidate()
    }
    func testDeniedIsPersistentlyConsumedAndExpiredCannotExchange() throws {
        let store = vault(); let attempt = try PendingCloudLogin(issuer: issuer)
        try store.replace(attempt)
        XCTAssertThrowsError(try store.claim(callback(attempt, extra: "error=access_denied"), issuer: issuer))
        XCTAssertTrue(try store.pending()!.consumed)
        XCTAssertNil(try store.claim(callback(attempt), issuer: issuer))
        let expired = try PendingCloudLogin(issuer: issuer, now: Date().addingTimeInterval(-901))
        try store.replace(expired)
        XCTAssertThrowsError(try store.claim(callback(expired), issuer: issuer))
        try store.invalidate()
    }

    private func fixture(
        clock: CloudTestClock = CloudTestClock(), preferences: UserDefaults = .standard
    ) async throws -> (CloudBrowseModel, CloudAppHTTP) {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let body = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appending(path: "Contracts/Fixtures/cloud-bootstrap.json"))) as! [String: Any]
        let http = CloudAppHTTP(body)
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let sessions = SharedSessionStore(directory: directory, vault: CloudAppTestVault(directory: directory.appending(path: "vault")), transport: http)
        let runtime = ConnectionRuntime(directory: directory, identity: TesseraeClientIdentity(appVersion: "test", installationID: "test"),
            credentials: InMemoryCredentialStore(), sessions: sessions, legacy: InMemoryCompanionStateStore(), isPrimary: true, transport: http)
        let response = try JSONDecoder().decode(CloudTokenResponse.self, from: Data("""
        {"access_token":"synthetic","token_type":"Bearer","expires_in":3600,"refresh_token":"synthetic-refresh","refresh_expires_in":86400,"scope":"app:read app:send app:refresh","resource":"http://localhost:9000/api/t","grant_id":"g1","generation":0,"user":{"id":"u1","email":"u@example.invalid"},"tenant":{"id":"t1","name":"Test"},"role":"member"}
        """.utf8))
        let fence = try await runtime.installCloud(issuer: issuer, response: response)
        let client = try await CloudReadClient(transport: runtime.cloudTransport(for: fence.connectionID))
        return (CloudBrowseModel(client: client, preferences: preferences, now: clock.now), http)
    }
    private struct DevicePairingFixture {
        let host: ConnectionHost
        let runtime: ConnectionRuntime
        let http: CloudAppHTTP
        let local: TesseraeInstance
        let cloud: ConnectionID
        let issuer: URL

        func device(id: String = "nearby-e1003") -> BLESetupDeviceInfo {
            BLESetupDeviceInfo(protocol: 1, id: id, sid: "session", connectionNonce: "nonce", hardware: 3,
                model: "seeed_reterminal_e1003", firmware: "test", mode: "maintenance",
                wifiMAC: "02:01:02:03:04:05", cloudPairingURL: issuer)
        }
    }

    private func devicePairingFixture() async throws -> DevicePairingFixture {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "Contracts/Fixtures/cloud-bootstrap.json"))
        var bootstrap = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var account = try XCTUnwrap(bootstrap["me"] as? [String: Any])
        var auth = try XCTUnwrap(account["auth"] as? [String: Any])
        let cloudIssuer = URL(string: "https://cloud.example.invalid")!
        let scope = CloudTokenResponse.devicePairingScope
        auth["resource"] = cloudIssuer.appending(path: "api/t").absoluteString
        auth["scopes"] = ["app:read", scope]
        account["issuer"] = cloudIssuer.absoluteString
        account["role"] = "owner"
        account["auth"] = auth
        bootstrap["me"] = account

        let http = try CloudAppHTTP(serializedBootstrap: JSONSerialization.data(withJSONObject: bootstrap))
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let sessions = SharedSessionStore(directory: directory,
            vault: CloudAppTestVault(directory: directory.appending(path: "vault")), transport: http)
        let credentials = InMemoryCredentialStore()
        let runtime = ConnectionRuntime(directory: directory,
            identity: TesseraeClientIdentity(appVersion: "test", installationID: "test"),
            credentials: credentials, sessions: sessions, legacy: InMemoryCompanionStateStore(),
            isPrimary: true, transport: http)
        let local = AppModel(liveClient: runtime.bootstrapClient(), connectionRuntime: runtime,
            demoClient: MockTesseraeClient(latency: .zero), credentials: credentials, stateStore: runtime.stateStore,
            sendPreferences: InMemoryCompanionSendPreferencesStore(), shareQueue: InMemoryShareQueueStore(),
            linkShareQueue: InMemoryLinkShareQueueStore(), activityThumbnails: InMemoryActivityThumbnailStore(),
            discovery: StaticDiscoveryService(results: []))
        let host = ConnectionHost(local: local, runtime: runtime, vault: vault(), issuer: cloudIssuer,
                                  submissionDirectory: directory.appending(path: "submissions"))
        let instance = TesseraeInstance(id: "local", name: "Home",
            baseURL: URL(string: "https://local.example.invalid:8443")!, serverVersion: "1.0",
            timezone: "UTC", webURL: "https://local.example.invalid:8443")
        _ = try await runtime.installLocal(PairedSession(instance: instance, token: "local-token",
            tokenID: "local-grant", scopes: ["device_setup:write"], createdAt: .now))
        let tokens = try JSONDecoder().decode(CloudTokenResponse.self, from: Data("""
        {"access_token":"cloud-token","token_type":"Bearer","expires_in":3600,"refresh_token":"synthetic-refresh","refresh_expires_in":86400,"scope":"app:read \(scope)","resource":"\(cloudIssuer.absoluteString)/api/t","grant_id":"g1","generation":0,"user":{"id":"u1","email":"u@example.invalid"},"tenant":{"id":"t1","name":"Test"},"role":"owner"}
        """.utf8))
        let cloud = try await runtime.installCloud(issuer: cloudIssuer, response: tokens)
        return .init(host: host, runtime: runtime, http: http, local: instance,
                     cloud: cloud.connectionID, issuer: cloudIssuer)
    }

    func testSavedConnectionFeedbackTracksOnlyTheRequestedConnection() async throws {
        let fixture = try await devicePairingFixture()
        let host = fixture.host
        let missing = ConnectionID(rawValue: "missing")
        await host.select(missing)
        XCTAssertEqual(host.failedSwitchID, missing)
        XCTAssertNil(host.loginError)
        XCTAssertNil(host.pendingSwitch)
        XCTAssertEqual(try fixture.runtime.registry.selectedID(), fixture.local.connectionIdentity.id)

        await fixture.http.block("/api/t/bootstrap")
        let selection = Task { await host.select(fixture.cloud) }
        try await waitForRequest(fixture.http, path: "/api/t/bootstrap")
        XCTAssertEqual(host.pendingSwitch?.to, fixture.cloud)
        XCTAssertNil(host.failedSwitchID)
        await fixture.http.release("/api/t/bootstrap")
        await selection.value
        XCTAssertNil(host.pendingSwitch)
        XCTAssertEqual(host.cloud?.fence.connectionID, fixture.cloud)

        let cancelled = Task { await host.select(missing) }
        cancelled.cancel()
        await cancelled.value
        XCTAssertNil(host.pendingSwitch)
        XCTAssertNil(host.failedSwitchID)
        XCTAssertEqual(try fixture.runtime.registry.selectedID(), fixture.cloud)
    }

    func testSavedSessionClosedAfterListingKeepsCurrentWorkspaceUsable() async throws {
        let fixture = try await devicePairingFixture()
        await fixture.host.select(fixture.cloud)
        let id = fixture.local.connectionIdentity.id
        let localFence = try await fixture.runtime.sessions.fence(for: id)
        try await fixture.runtime.closeConnection(XCTUnwrap(localFence))

        await fixture.host.select(id)

        XCTAssertEqual(fixture.host.failedSwitchID, id)
        XCTAssertNil(fixture.host.loginError)
        XCTAssertNil(fixture.host.pendingSwitch)
        XCTAssertEqual(fixture.host.cloud?.fence.connectionID, fixture.cloud)
        XCTAssertEqual(try fixture.runtime.registry.selectedID(), fixture.cloud)
        XCTAssertTrue(fixture.host.canUseCloudSubmissions)
    }

    func testNearbyPairingCanUseSavedSelfHostedServerWhileCloudStaysSelected() async throws {
        let fixture = try await devicePairingFixture()
        try await fixture.runtime.activate(fixture.cloud)
        let code = try await fixture.host.createSavedFirmwareDevicePairing(
            for: fixture.local.connectionIdentity.id, instance: fixture.local)
        let request = await fixture.http.pairingRequest
        XCTAssertEqual(code, "482917")
        XCTAssertEqual(request?.url?.host, "local.example.invalid")
        XCTAssertEqual(request?.url?.port, 8443)
        XCTAssertEqual(request?.value(forHTTPHeaderField: "Authorization"), "Bearer local-token")
        XCTAssertEqual(try fixture.runtime.registry.selectedID(), fixture.cloud)
    }

    func testNearbyPairingCanUseSavedCloudWhileSelfHostedStaysSelected() async throws {
        let fixture = try await devicePairingFixture()
        let code = try await fixture.host.createCloudDevicePairing(for: fixture.cloud, info: fixture.device())
        let request = await fixture.http.pairingRequest
        XCTAssertEqual(code, "1234567890abcdefghijklmnopqrstuv")
        XCTAssertEqual(request?.url?.host, "cloud.example.invalid")
        XCTAssertEqual(request?.value(forHTTPHeaderField: "Authorization"), "Bearer cloud-token")
        XCTAssertEqual(try fixture.runtime.registry.selectedID(), fixture.local.connectionIdentity.id)
    }

    func testNearbyPairingDoesNotIssueCloudCodeForRegisteredDisplay() async throws {
        let fixture = try await devicePairingFixture()
        do {
            _ = try await fixture.host.createCloudDevicePairing(for: fixture.cloud, info: fixture.device(id: "same-device"))
            XCTFail("Expected Cloud registration to prevent a pairing code for the same display ID")
        } catch NearbyDeviceSetupError.cloudAlreadyRegistered {}

        await fixture.http.matchDisplay("same-device")
        do {
            _ = try await fixture.host.createCloudDevicePairing(for: fixture.cloud, info: fixture.device())
            XCTFail("Expected a verified hardware match to prevent a pairing code even when the IDs differ")
        } catch NearbyDeviceSetupError.cloudAlreadyRegistered {}

        let request = await fixture.http.pairingRequest
        XCTAssertNil(request)
    }

    func testBootstrapDeduplicatesAndNeverRequestsRender() async throws {
        let (model, http) = try await fixture()
        await http.block("/api/t/bootstrap")
        let first = Task { await model.refresh() }; let second = Task { await model.refresh() }
        try await waitForRequest(http, path: "/api/t/bootstrap")
        await http.release("/api/t/bootstrap")
        await first.value; await second.value
        XCTAssertEqual(model.devices.count, 2)
        let requests = await http.requests
        XCTAssertEqual(requests, ["/api/t/bootstrap"])
    }
    func testCachedPageIsRevalidatedAndExpiresAfterSixtySeconds() async throws {
        let clock = CloudTestClock(); let (model, http) = try await fixture(clock: clock)
        await model.refresh()
        let id = try XCTUnwrap(model.pages.first?.id)
        let path = "/api/t/pages/\(id)/thumb.png"
        await model.openDetail(id: id, isDevice: false)
        await model.openDetail(id: id, isDevice: false)
        var count = await http.count(path); XCTAssertEqual(count, 1)
        clock.advance(61)
        await model.openDetail(id: id, isDevice: false)
        count = await http.count(path); XCTAssertEqual(count, 2)
        await http.revisePage()
        await model.openDetail(id: id, isDevice: false)
        count = await http.count(path); XCTAssertEqual(count, 3)
        await http.deletePages()
        await model.openDetail(id: id, isDevice: false)
        XCTAssertTrue(model.pages.isEmpty)
        XCTAssertFalse(model.verifiedDetails.contains(CloudBrowseModel.key(id, false)))
        count = await http.count(path); XCTAssertEqual(count, 3)
    }
    func testDisplayCardKeepsLastFrameWhileSameVersionReloads() async throws {
        let (model, http) = try await fixture()
        await model.refresh()
        let id = try XCTUnwrap(model.devices.first?.id)
        let version = try XCTUnwrap(model.previewVersion(id: id, isDevice: true))
        let path = "/api/t/devices/\(id)/frame.png"
        let first = await model.loadDisplayCardFrame(id: id, version: version)
        let oldFrame = try XCTUnwrap(first)
        XCTAssertEqual(model.deviceCardFrames[id], oldFrame)

        await http.block(path)
        await http.replacePreview()
        let refresh = Task { await model.loadDisplayCardFrame(id: id, version: version) }
        try await waitForRequest(http, path: path, atLeast: 2)
        XCTAssertEqual(model.deviceCardFrames[id], oldFrame)
        await http.release(path)

        let refreshedFrame = await refresh.value
        XCTAssertNotNil(refreshedFrame)
        XCTAssertNotEqual(refreshedFrame, oldFrame)
        XCTAssertEqual(model.deviceCardFrames[id], refreshedFrame)
    }
    func testDisplayCardKeepsFrameOnServiceFailureAndClearsItWhenMissing() async throws {
        let (model, http) = try await fixture()
        await model.refresh()
        let id = try XCTUnwrap(model.devices.first?.id)
        let version = try XCTUnwrap(model.previewVersion(id: id, isDevice: true))
        let first = await model.loadDisplayCardFrame(id: id, version: version)
        let oldFrame = try XCTUnwrap(first)

        await http.configure(status: 503)
        let unavailable = await model.loadDisplayCardFrame(id: id, version: version)
        XCTAssertNil(unavailable)
        XCTAssertEqual(model.deviceCardFrames[id], oldFrame)

        await http.configure(status: 404)
        let missing = await model.loadDisplayCardFrame(id: id, version: version)
        XCTAssertNil(missing)
        XCTAssertNil(model.deviceCardFrames[id])
    }
    func testDisplayCardClearsPrivateFramesAndRejectsLateResponses() async throws {
        for accessRevoked in [false, true] {
            let (model, http) = try await fixture()
            await model.refresh()
            let id = try XCTUnwrap(model.devices.first?.id)
            let version = try XCTUnwrap(model.previewVersion(id: id, isDevice: true))
            let path = "/api/t/devices/\(id)/frame.png"
            _ = await model.loadDisplayCardFrame(id: id, version: version)
            XCTAssertNotNil(model.deviceCardFrames[id])

            await http.block(path)
            let refresh = Task { await model.loadDisplayCardFrame(id: id, version: version) }
            try await waitForRequest(http, path: path, atLeast: 2)
            if accessRevoked {
                await http.configure(status: 403)
                await model.refresh()
                XCTAssertTrue(model.isRestricted)
            } else {
                model.invalidate()
            }
            XCTAssertTrue(model.deviceCardFrames.isEmpty)
            await http.release(path)
            let lateFrame = await refresh.value
            XCTAssertNil(lateFrame)
            XCTAssertTrue(model.deviceCardFrames.isEmpty)
        }
    }
    func testCloudDisplayOrderSurvivesRefreshAndReopeningWithinTheConnection() async throws {
        let suite = "cloud-displays-\(UUID())"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let (model, _) = try await fixture(preferences: preferences)
        await model.refresh()
        let original = model.sortedDisplays.map(\.id)
        XCTAssertEqual(original.count, 2)
        let first = try XCTUnwrap(original.first)
        model.moveDisplay(first, to: 1)
        let reordered = Array(original.reversed())
        XCTAssertEqual(model.sortedDisplays.map(\.id), reordered)
        let orders = DisplayOrderPreferences(defaults: preferences)
        XCTAssertEqual(orders.load(for: model.fence.connectionID.rawValue), reordered)
        XCTAssertEqual(orders.load(for: "another-workspace"), [])
        await model.refresh()
        XCTAssertEqual(model.sortedDisplays.map(\.id), reordered)
        let reopened = CloudBrowseModel(client: model.client, preferences: preferences)
        await reopened.refresh()
        XCTAssertEqual(reopened.sortedDisplays.map(\.id), reordered)
    }

    func testCloudDisplayOrderMigratesToSharedPreferencesWithoutChangingTheDefaultTarget() async throws {
        let legacySuite = "cloud-legacy-\(UUID())"
        let sharedSuite = "cloud-shared-\(UUID())"
        let legacy = try XCTUnwrap(UserDefaults(suiteName: legacySuite))
        let shared = try XCTUnwrap(UserDefaults(suiteName: sharedSuite))
        defer {
            legacy.removePersistentDomain(forName: legacySuite)
            shared.removePersistentDomain(forName: sharedSuite)
        }
        let (original, _) = try await fixture(preferences: legacy)
        await original.refresh()
        let key = original.fence.connectionID.rawValue
        let raw = original.devices.map(\.id)
        let reversed = Array(raw.reversed())
        DisplayOrderPreferences(defaults: legacy).save(reversed, for: key)
        let model = CloudBrowseModel(client: original.client, preferences: legacy,
                                     displayOrder: DisplayOrderPreferences(defaults: shared))
        await model.refresh()
        let extensionStore = DisplayOrderPreferences(defaults: shared)
        XCTAssertEqual(extensionStore.load(for: key), reversed)
        XCTAssertNil(legacy.array(forKey: "display-order." + key))
        XCTAssertEqual(model.sortedDisplays.map(\.id), reversed)
        XCTAssertEqual(CloudShareSelection(devices: model.devices, preferredIDs: []).initialIDs, Set(raw.prefix(1)))
        model.moveDisplay(try XCTUnwrap(reversed.last), to: 0)
        XCTAssertEqual(extensionStore.load(for: key), raw)
        XCTAssertEqual(DisplayOrderPreferences.orderedCloudDisplays(model.devices,
            preferredIDs: extensionStore.load(for: key)).map(\.id), model.sortedDisplays.map(\.id))
    }

    func testStatusPollUsesOnlyDevicesAndPreservesDashboardPreviews() async throws {
        let (model, http) = try await fixture()
        await model.refresh()
        let revision = model.dashboardThumbnailRevision
        let pageIDs = model.pages.map(\.id)
        await http.reviseDevice()
        await model.refreshDisplayStatus()
        XCTAssertEqual(model.devices.first?.name, "Latest device name")
        XCTAssertEqual(model.pages.map(\.id), pageIDs)
        XCTAssertEqual(model.dashboardThumbnailRevision, revision)
        let requests = await http.requests
        XCTAssertEqual(requests, ["/api/t/bootstrap", "/api/t/devices"])
        await http.configure(status: -1)
        await model.refreshDisplayStatus()
        XCTAssertNil(model.problem)
        XCTAssertTrue(model.isServerOffline)
        XCTAssertEqual(model.connectionProblem, String(localized: "Server connection issue"))
        XCTAssertEqual(model.devices.first?.name, "Latest device name")
        await http.configure(status: 200)
        await model.refreshDisplayStatus()
        XCTAssertFalse(model.isServerOffline)
    }

    func testStatusPollRespectsRateLimitAndLosingAccessClearsPrivateData() async throws {
        let clock = CloudTestClock()
        let (model, http) = try await fixture(clock: clock)
        await model.refresh()
        await http.configure(status: 429)
        await model.refreshDisplayStatus()
        XCTAssertNotNil(model.retryAfter)
        XCTAssertFalse(model.isServerOffline)
        await http.configure(status: 200)
        await model.refreshDisplayStatus()
        let count = await http.count("/api/t/devices")
        XCTAssertEqual(count, 1)
        clock.advance(18)
        await model.refreshDisplayStatus()
        XCTAssertNil(model.retryAfter)
        XCTAssertNil(model.problem)
        await http.configure(status: 403)
        await model.refreshDisplayStatus()
        XCTAssertTrue(model.isRestricted)
        XCTAssertNil(model.snapshot)
        await model.refreshDisplayStatus()
        let finalCount = await http.count("/api/t/devices")
        XCTAssertEqual(finalCount, 3)
    }

    func testLateStatusPollCannotOverwriteManualRefreshOrReviveAnOldWorkspace() async throws {
        for invalidate in [false, true] {
            let (model, http) = try await fixture()
            await model.refresh()
            let path = "/api/t/devices"
            await http.configure(status: 403)
            await http.block(path)
            let poll = Task { await model.refreshDisplayStatus() }
            try await waitForRequest(http, path: path)
            await http.configure(status: 200)
            if invalidate {
                model.invalidate()
            } else {
                await http.reviseDevice()
                await model.refresh()
            }
            await http.release(path)
            await poll.value
            XCTAssertFalse(model.isRestricted)
            XCTAssertEqual(model.devices.first?.name, invalidate ? nil : "Latest device name")
        }
    }

    func testCloudDisplayFreshnessUsesReportedWakeCycleAndUnknownState() async throws {
        let (model, _) = try await fixture()
        await model.refresh()
        let device = try XCTUnwrap(model.devices.first { $0.lastSeenAt != nil })
        let last = try XCTUnwrap(device.lastSeenAt)
        XCTAssertEqual(device.freshness(at: last.addingTimeInterval(2700)), .fresh)
        XCTAssertEqual(device.freshness(at: last.addingTimeInterval(2701)), .stale)
        let missing = try XCTUnwrap(model.devices.first { $0.lastSeenAt == nil })
        XCTAssertEqual(missing.freshness(at: last), .unknown)
    }

    func testCloudDashboardGroupingAndSavedOrderUseTheSharedBrowserRules() async throws {
        let suite = "cloud-dashboards-\(UUID())"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let (model, http) = try await fixture(preferences: preferences)
        await http.assignFirstPageToAllDisplays()
        await model.refresh()
        let page = try XCTUnwrap(model.pages.first)
        let devices = model.sortedDisplays
        let displays = devices.map {
            DashboardBrowseDisplay(id: $0.id, name: $0.name, panel: $0.panel.displayProfile)
        }
        let sections = DashboardBrowseSection.sections(
            items: model.sortedDashboards, displays: displays, search: "", name: { $0.name },
            assign: { model.assignedDisplayIDs(for: $0) }
        )
        XCTAssertEqual(sections.map(\.id), displays.map { "display-\($0.id)" } + ["shared", "unassigned"])
        XCTAssertEqual(sections.first(where: { $0.id == "shared" })?.items.map(\.id), [page.id])
        let single = try XCTUnwrap(sections.first?.scope)
        XCTAssertFalse(single.showsTargetPicker)
        XCTAssertEqual(single.pushTargets(devices, assignedIDs: model.assignedDisplayIDs(for: page)).map(\.id),
                       [displays[0].id])

        let first = try XCTUnwrap(model.sortedDashboards.first)
        model.moveDashboard(first.id, to: 1)
        model.setDashboardSectionCollapsed("shared", isCollapsed: true)
        let reopened = CloudBrowseModel(client: model.client, preferences: preferences)
        await reopened.refresh()
        XCTAssertEqual(reopened.sortedDashboards.map(\.id), model.sortedDashboards.map(\.id))
        XCTAssertEqual(reopened.sortedDashboards.last?.id, first.id)
        XCTAssertEqual(reopened.collapsedDashboardSectionIDs, ["shared"])
    }

    func testCloudDashboardDetailKeepsVerifiedImageWhenRefreshFails() async throws {
        let (model, http) = try await fixture()
        await model.refresh()
        let page = try XCTUnwrap(model.pages.first)
        let key = CloudBrowseModel.key(page.id, false)
        await model.openDetail(id: page.id, isDevice: false)
        let previous = try XCTUnwrap(model.previews[key])
        guard case .image = previous else { return XCTFail("Expected a loaded dashboard image") }

        await http.configure(status: 503)
        await model.openDetail(id: page.id, isDevice: false, reuseCached: false)
        XCTAssertEqual(model.previews[key], previous)
        XCTAssertTrue(model.verifiedDetails.contains(key))
    }

    func testDashboardThumbnailKeepsPreviousImageUntilSameVersionRefreshCompletes() async throws {
        let (model, http) = try await fixture()
        await model.refresh()
        let page = try XCTUnwrap(model.pages.first)
        let path = "/api/t/pages/\(page.id)/thumb.png"
        let previous = thumbnailPNG(.red)
        let replacement = thumbnailPNG(.blue)
        await http.setPreview(previous)
        let firstRequest = dashboardThumbnailRequest(for: page, in: model)
        await model.loadDashboardThumbnail(firstRequest)

        await model.refresh()
        let refreshRequest = dashboardThumbnailRequest(for: page, in: model)
        XCTAssertNotEqual(firstRequest, refreshRequest)
        XCTAssertEqual(model.dashboardThumbnails[page.id], previous)

        await http.setPreview(replacement)
        await http.block(path)
        let load = Task { await model.loadDashboardThumbnail(refreshRequest) }
        try await waitForRequest(http, path: path, atLeast: 2)
        XCTAssertEqual(model.dashboardThumbnails[page.id], previous)
        await http.release(path)
        await load.value
        XCTAssertEqual(model.dashboardThumbnails[page.id], replacement)
    }

    func testDashboardThumbnailIgnoresResponseFromBeforeRefresh() async throws {
        let (model, http) = try await fixture()
        await model.refresh()
        let page = try XCTUnwrap(model.pages.first)
        let path = "/api/t/pages/\(page.id)/thumb.png"
        let previous = thumbnailPNG(.red)
        let request = dashboardThumbnailRequest(for: page, in: model)
        await http.setPreview(previous)
        await model.loadDashboardThumbnail(request)

        await http.setPreview(thumbnailPNG(.blue))
        await http.block(path)
        let oldLoad = Task { await model.loadDashboardThumbnail(request) }
        try await waitForRequest(http, path: path, atLeast: 2)
        await http.revisePage()
        await model.refresh()
        await http.release(path)
        await oldLoad.value
        XCTAssertEqual(model.dashboardThumbnails[page.id], previous)

        let revisedPage = try XCTUnwrap(model.pages.first)
        let replacement = thumbnailPNG(.green)
        await http.setPreview(replacement)
        await model.loadDashboardThumbnail(dashboardThumbnailRequest(for: revisedPage, in: model))
        XCTAssertEqual(model.dashboardThumbnails[page.id], replacement)
    }

    func testDashboardThumbnailRetainsImageOnTemporaryFailureAndClearsWhenMissing() async throws {
        let (model, http) = try await fixture()
        await model.refresh()
        let page = try XCTUnwrap(model.pages.first)
        let request = dashboardThumbnailRequest(for: page, in: model)
        let previous = thumbnailPNG(.red)
        await http.setPreview(previous)
        await model.loadDashboardThumbnail(request)

        await http.configure(status: 503)
        await model.loadDashboardThumbnail(request)
        XCTAssertEqual(model.dashboardThumbnails[page.id], previous)

        await http.configure(status: 404)
        await model.loadDashboardThumbnail(request)
        XCTAssertNil(model.dashboardThumbnails[page.id])
    }

    func testDashboardThumbnailClearsWhenConnectionIsInvalidatedOrAccessIsLost() async throws {
        for accessRevoked in [false, true] {
            let (model, http) = try await fixture()
            await model.refresh()
            let page = try XCTUnwrap(model.pages.first)
            let request = dashboardThumbnailRequest(for: page, in: model)
            let path = "/api/t/pages/\(page.id)/thumb.png"
            await http.setPreview(thumbnailPNG(.red))
            await model.loadDashboardThumbnail(request)
            XCTAssertNotNil(model.dashboardThumbnails[page.id])

            await http.block(path)
            let oldLoad = Task { await model.loadDashboardThumbnail(request) }
            try await waitForRequest(http, path: path, atLeast: 2)
            if accessRevoked {
                await http.configure(status: 403)
                await model.refresh()
                XCTAssertTrue(model.isRestricted)
            } else {
                model.invalidate()
            }
            XCTAssertTrue(model.dashboardThumbnails.isEmpty)
            await http.release(path)
            await oldLoad.value
            XCTAssertTrue(model.dashboardThumbnails.isEmpty)
        }
    }

    private func dashboardThumbnailRequest(
        for page: CloudPage, in model: CloudBrowseModel
    ) -> CloudBrowseModel.DashboardThumbnailRequest {
        .init(id: page.id, updatedAt: page.updatedAt, revision: model.dashboardThumbnailRevision)
    }

    private func thumbnailPNG(_ color: UIColor) -> Data {
        let size = CGSize(width: 2, height: 2)
        return UIGraphicsImageRenderer(size: size).pngData { context in
            context.cgContext.setFillColor(color.cgColor)
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    func testPermissionFailureFencesConcurrentLatePreviewAndEndsLoading() async throws {
        let (model, http) = try await fixture()
        await model.refresh()
        let id = try XCTUnwrap(model.devices.first?.id)
        let path = "/api/t/devices/\(id)/frame.png"
        await http.block(path)
        let preview = Task { await model.openDetail(id: id, isDevice: true) }
        try await waitForRequest(http, path: path)
        await http.configure(status: 403)
        await model.refresh()
        XCTAssertNil(model.snapshot); XCTAssertTrue(model.isRestricted); XCTAssertFalse(model.isLoading)
        await http.release(path); await preview.value
        XCTAssertTrue(model.previews.isEmpty)
        XCTAssertTrue(model.verifiedDetails.isEmpty)
    }
    func testRetryAfterKeepsCurrentDataAndDoesNotDispatchEarlyRetry() async throws {
        let (model, http) = try await fixture()
        await model.refresh(); await http.configure(status: 429)
        await model.refresh()
        XCTAssertNotNil(model.snapshot); XCTAssertNotNil(model.retryAfter)
        await model.refresh()
        let count = await http.count("/api/t/bootstrap")
        XCTAssertEqual(count, 2)
        XCTAssertFalse(model.needsSignIn)
    }
    func testDetailOpenedDuringRateLimitHasAStateAndCanReloadWhenAllowed() async throws {
        let clock = CloudTestClock()
        let (model, http) = try await fixture(clock: clock)
        await model.refresh()
        let id = try XCTUnwrap(model.devices.first?.id)
        let key = CloudBrowseModel.key(id, true)
        let path = "/api/t/devices/\(id)/frame.png"

        await http.configure(status: 429)
        await model.refresh()
        await model.openDetail(id: id, isDevice: true)
        let deadline = try XCTUnwrap(model.retryAfter)
        XCTAssertEqual(model.previews[key], .rateLimited(until: deadline))
        let earlyRequests = await http.count("/api/t/devices")
        XCTAssertEqual(earlyRequests, 0)

        clock.advance(18)
        await http.configure(status: 200)
        await model.openDetail(id: id, isDevice: true)
        guard case .image = model.previews[key] else {
            return XCTFail("Reload after Retry-After must fetch and display the image")
        }
        let previewRequests = await http.count(path)
        XCTAssertEqual(previewRequests, 1)
        XCTAssertNil(model.problem)
        XCTAssertNil(model.retryAfter)
    }

    func testDetailUsesLatestListMetadataAndEmptySuccessIsDistinctFromFailure() async throws {
        let (model, http) = try await fixture()
        await model.refresh()
        let id = try XCTUnwrap(model.devices.first?.id)
        let version = try XCTUnwrap(model.previewVersion(id: id, isDevice: true))
        _ = await model.loadDisplayCardFrame(id: id, version: version)
        XCTAssertNotNil(model.deviceCardFrames[id])
        await http.reviseDevice()
        await model.openDetail(id: id, isDevice: true)
        XCTAssertEqual(model.devices.first?.name, "Latest device name")
        XCTAssertEqual(model.devices.first?.lastSeenAt, Date(timeIntervalSince1970: 1793770010))
        await http.deleteAllResources()
        await model.refresh()
        XCTAssertNotNil(model.snapshot)
        XCTAssertTrue(model.devices.isEmpty); XCTAssertTrue(model.pages.isEmpty)
        XCTAssertTrue(model.deviceCardFrames.isEmpty)
        XCTAssertNil(model.problem)
    }
    func testLimitServiceAndOfflineKeepCurrentDataWhilePermissionFailureClearsIt() async throws {
        for status in [402, 503, 502, -1, 403] {
            let (model, http) = try await fixture()
            await model.refresh(); await http.configure(status: status)
            await model.refresh()
            XCTAssertNotNil(model.problem)
            XCTAssertFalse(model.isLoading)
            XCTAssertEqual(model.isServerOffline, [503, 502, -1].contains(status))
            if status == 403 {
                XCTAssertNil(model.snapshot); XCTAssertTrue(model.isRestricted)
            } else {
                XCTAssertNotNil(model.snapshot); XCTAssertFalse(model.isRestricted)
                XCTAssertFalse(model.needsSignIn)
            }
            await http.configure(status: 200)
            await model.refresh()
            XCTAssertNotNil(model.snapshot, "A read error must not delete this grant")
            XCTAssertFalse(model.isServerOffline)
        }
    }
    func testFirstCloudReadCanRecoverWithoutCachedDisplays() async throws {
        let (model, http) = try await fixture()
        await http.configure(status: -1)
        await model.refresh()
        XCTAssertTrue(model.isServerOffline)
        XCTAssertNil(model.snapshot)
        XCTAssertFalse(model.needsSignIn)
        await http.configure(status: 200)
        await model.refresh()
        XCTAssertNotNil(model.snapshot)
        XCTAssertFalse(model.isServerOffline)
        XCTAssertNil(model.problem)
    }

    func testInactivePageCacheIsBoundedAndExpiredEntriesAreRemoved() async throws {
        let clock = CloudTestClock(); let (model, http) = try await fixture(clock: clock)
        await http.expandPages(20)
        await model.refresh()
        for page in model.pages {
            await model.openDetail(id: page.id, isDevice: false)
            model.closeDetail(id: page.id, isDevice: false)
            clock.advance(0.01)
        }
        XCTAssertLessThanOrEqual(model.previews.count, 12)
        clock.advance(61)
        await model.openDetail(id: "cache-19", isDevice: false)
        XCTAssertEqual(model.previews.count, 1)
        XCTAssertTrue(model.verifiedDetails.contains(CloudBrowseModel.key("cache-19", false)))
        model.closeDetail(id: "cache-19", isDevice: false)
        XCTAssertEqual(model.previews.count, 1)
    }
    private func waitForRequest(_ http: CloudAppHTTP, path: String, atLeast expected: Int = 1) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while await http.count(path) < expected, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        let count = await http.count(path)
        XCTAssertGreaterThanOrEqual(count, expected, "Expected request was not dispatched: \(path)")
    }
}
