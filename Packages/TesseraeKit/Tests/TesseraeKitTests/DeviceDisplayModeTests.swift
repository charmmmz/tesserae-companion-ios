import Foundation
import Testing
@testable import TesseraeKit

private actor ModeTransport: TesseraeHTTPTransporting {
    let response: TesseraeHTTPResponse
    private(set) var lastRequest: URLRequest?

    init(_ response: String) {
        self.response = TesseraeHTTPResponse(data: Data(response.utf8), statusCode: 200)
    }

    func send(_ request: URLRequest) -> TesseraeHTTPResponse {
        lastRequest = request
        return response
    }
}

struct DeviceDisplayModeTests {
    private let instance = TesseraeInstance(id: "home", name: "Home",
        baseURL: URL(string: "https://example.test/prefix")!, serverVersion: "test", timezone: "UTC", webURL: "/")

    private func makeClient(_ transport: ModeTransport) async -> LiveTesseraeClient {
        let credentials = InMemoryCredentialStore()
        await credentials.save(token: "test-companion-token", for: instance.id)
        return LiveTesseraeClient(credentials: credentials, identity: TesseraeClientIdentity(
            appVersion: "test", installationID: "test"), transport: transport)
    }

    @Test func readsConfiguredModeEvenWhenNativeUnavailable() async throws {
        let transport = ModeTransport("""
        {"device_id":"display","mode":"native","can_enable_native":false,
         "unavailable_reason":"unsupported_firmware","panel_name":null}
        """)
        let client = await makeClient(transport)
        let state = try await client.fetchDisplayMode(deviceID: "display", instance: instance)
        #expect(state.mode == .native)
        #expect(!state.canEnableNative)
        #expect(state.unavailableReason == "unsupported_firmware")
        #expect(state.panelName == nil)
        let request = try #require(await transport.lastRequest)
        #expect(request.httpMethod == "GET")
        #expect(request.httpBody == nil)
        #expect(request.url?.path == "/prefix/api/app/v1/devices/display/display-mode")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-companion-token")
    }

    @Test(arguments: [DeviceDisplayMode.Mode.frames, .native])
    func savesOnlyTheWiFiSelection(_ mode: DeviceDisplayMode.Mode) async throws {
        let transport = ModeTransport("""
        {"device_id":"display","mode":"\(mode.rawValue)","can_enable_native":true,
         "unavailable_reason":null,"panel_name":"Example Panel"}
        """)
        let client = await makeClient(transport)
        let state = try await client.setDisplayMode(mode, deviceID: "display", instance: instance)
        #expect(state.mode == mode)
        #expect(state.panelName == "Example Panel")
        let request = try #require(await transport.lastRequest)
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path == "/prefix/api/app/v1/devices/display/display-mode")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-companion-token")
        let body = try JSONDecoder().decode([String: String].self, from: #require(request.httpBody))
        #expect(body == ["mode": mode.rawValue])
    }

    @Test(arguments: [("other", "native"), ("display", "frames")])
    func mismatchedAcknowledgementDoesNotConfirmASave(id: String, mode: String) async throws {
        let transport = ModeTransport("""
        {"device_id":"\(id)","mode":"\(mode)","can_enable_native":true,
         "unavailable_reason":null,"panel_name":"Other"}
        """)
        let client = await makeClient(transport)
        await #expect(throws: TesseraeClientError.invalidResponse) {
            try await client.setDisplayMode(.native, deviceID: "display", instance: instance)
        }
    }
}
