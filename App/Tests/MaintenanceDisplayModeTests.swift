import Foundation
import TesseraeKit
import Testing
@testable import Tesserae_Companion

@MainActor
struct MaintenanceDisplayModeTests {
    private func info(_ version: String = "1.74.0-blefix") -> BLESetupDeviceInfo {
        BLESetupDeviceInfo(protocol: 2, id: "ble-a1b2c3", sid: "01020304", connectionNonce: "test",
                           hardware: 3, model: "seeed_reterminal_e1003", firmware: version,
                           mode: "maintenance", wifiMAC: "f8:5b:1b:a1:b2:c4")
    }

    @Test(arguments: [("1.68.0", true), ("v1.9.1", true), ("1.69.0", false), ("1.74.0-blefix", false)])
    func olderE1003FirmwareBlocksNativeEvenWithAStaleHeartbeat(version: String, blocked: Bool) {
        #expect(info(version).predatesNativeScreen == blocked)
    }

    @Test func requiresMatchingHardwareInThisInventory() {
        let display = DisplaySummary(id: "home", name: "Home", kind: "reterminal_e1003", iconName: "display",
            panel: .init(width: 800, height: 480, gamut: "color", orientation: "landscape"), freshness: .fresh)
        let other = DisplaySummary(id: "other", name: "Home", kind: "reterminal_e1004", iconName: "display",
            panel: display.panel, freshness: .fresh)
        #expect(MaintenanceDisplayMode.matches(info(), id: display.id, displays: [display, other]))
        #expect(!MaintenanceDisplayMode.matches(info(), id: other.id, displays: [display, other]))
        #expect(!MaintenanceDisplayMode.matches(info(), id: display.id, displays: [other]))
    }

    private func model(transport: ModeServer, legacy: Bool = false) async throws -> AppModel {
        let credentials = InMemoryCredentialStore()
        await credentials.save(token: "fixture", for: "home")
        let client = LiveTesseraeClient(credentials: credentials,
            identity: .init(appVersion: "test", installationID: "test"), transport: transport)
        let model = AppModel(liveClient: client, demoClient: client, credentials: credentials,
            stateStore: InMemoryCompanionStateStore(), sendPreferences: InMemoryCompanionSendPreferencesStore(),
            shareQueue: InMemoryShareQueueStore(), linkShareQueue: InMemoryLinkShareQueueStore(),
            activityThumbnails: InMemoryActivityThumbnailStore(), discovery: StaticDiscoveryService(results: []))
        let base = try #require(URL(string: "https://example.test/prefix?ignored=yes"))
        model.activeInstance = TesseraeInstance(id: "home", name: "Home", baseURL: base,
            serverVersion: "test", timezone: "UTC", webURL: "/")
        model.connectionMode = .live
        model.displays = [DisplaySummary(id: "bedroom", name: "Home", kind: "seeed_reterminal_e1003",
            iconName: "display", panel: .init(width: 800, height: 480, gamut: "gray", orientation: "landscape"),
            freshness: .fresh)]
        let sample = try await MockTesseraeClient(latency: .zero).probe(baseURL: base)
        model.capabilities = ServerCapabilities(product: sample.product, serverVersion: sample.serverVersion,
            api: sample.api, pairing: sample.pairing, features: legacy ? [] : ["device_display_mode", "session_read"],
            limits: sample.limits, webURL: "/")
        return model
    }

    @Test func oldServerOffersOnlyASameOriginLinkWithoutCredentials() async throws {
        let server = ModeServer()
        let model = try await model(transport: server, legacy: true)
        let session = try #require(model.connectionSession)
        let status = try await model.maintenanceDisplayMode(for: info(), session: session)
        guard case let .legacy(url) = status else { Issue.record("Missing browser fallback"); return }
        #expect(url.absoluteString == "https://example.test/prefix/devices/native/bedroom")
        #expect(await server.requests == ["POST lookup"])
    }

    @Test func differentDeviceAndChangedConnectionNeverReceiveAWrite() async throws {
        let server = ModeServer()
        let model = try await model(transport: server)
        let session = try #require(model.connectionSession)
        let result = try await model.maintenanceDisplayMode(for: info(), session: session, change: ("other", .frames))
        guard case .unmatched = result else { Issue.record("Invalid target accepted"); return }
        model.activeInstance = nil
        await #expect(throws: CancellationError.self) {
            try await model.maintenanceDisplayMode(for: info(), session: session, change: ("bedroom", .frames))
        }
        #expect(await server.requests == ["POST lookup"])
    }

    @Test func deniedWriteScopeAndOlderFirmwareBlockNative() async throws {
        for writable in [false, true] {
            let server = ModeServer(writable: writable)
            let model = try await model(transport: server)
            let session = try #require(model.connectionSession)
            let device = info(writable ? "1.68.0" : "1.74.0")
            await #expect(throws: TesseraeClientError.unavailable) {
                try await model.maintenanceDisplayMode(for: device, session: session, change: ("bedroom", .native))
            }
            #expect(await server.requests == ["POST lookup", "GET session"])
        }
    }

    @Test func conflictReadsTheNewReasonWithoutRepeatingTheWrite() async throws {
        let server = ModeServer()
        let model = try await model(transport: server)
        let session = try #require(model.connectionSession)
        let result = try await model.maintenanceDisplayMode(for: info(), session: session, change: ("bedroom", .native))
        guard case .connected(let current, true) = result else { Issue.record("Missing readback"); return }
        #expect(current.mode == .frames)
        #expect(current.unavailableReason == "no_panel")
        #expect(await server.requests == ["POST lookup", "GET session", "PUT display-mode", "GET display-mode"])
    }
}

private actor ModeServer: TesseraeHTTPTransporting {
    let writable: Bool
    private(set) var requests: [String] = []

    init(writable: Bool = true) { self.writable = writable }

    func send(_ request: URLRequest) throws -> TesseraeHTTPResponse {
        let operation = "\(request.httpMethod ?? "") \(request.url?.lastPathComponent ?? "")"
        requests.append(operation)
        let (status, json): (Int, String) = switch operation {
        case "POST lookup": (200, #"{"device_id":"bedroom"}"#)
        case "GET session": (200, writable
            ? #"{"token_id":"id","scopes":["devices:read","dashboards:read","device_setup:write"]}"#
            : #"{"token_id":"id","scopes":["devices:read","dashboards:read"]}"#)
        case "PUT display-mode": (409, #"{"error":{"code":"native_unavailable","message":"Unavailable"}}"#)
        case "GET display-mode": (200, """
            {"mode":"frames","device_id":"bedroom","can_enable_native":false,
             "unavailable_reason":"no_panel","panel_name":null}
            """)
        default: throw TesseraeClientError.invalidResponse
        }
        return TesseraeHTTPResponse(data: Data(json.utf8), statusCode: status)
    }
}
