import Foundation
import XCTest
@testable import TesseraeKit

final class PreviewClientTests: XCTestCase {
    func testDevicePreviewUsesBearerAndReturnsImageWithETag() async throws {
        let transport = RecordingPreviewTransport(
            response: TesseraeHTTPResponse(
                data: Data("png-data".utf8),
                statusCode: 200,
                headers: ["etag": "\"device-preview-digest\""]
            )
        )
        let client = try await makeClient(transport: transport)

        let result = try await client.fetchDevicePreview(
            id: "display-one",
            revision: nil,
            ifNoneMatch: nil,
            instance: instance
        )

        XCTAssertEqual(
            result,
            .image(
                data: Data("png-data".utf8),
                eTag: "\"device-preview-digest\""
            )
        )
        let capturedRequest = await transport.lastRequest()
        let request = try XCTUnwrap(capturedRequest)
        XCTAssertEqual(
            request.url?.path,
            "/api/app/v1/devices/display-one/preview"
        )
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "Authorization"),
            "Bearer tc_preview_test"
        )
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "Accept"),
            "image/png"
        )
        XCTAssertEqual(
            request.cachePolicy,
            .reloadIgnoringLocalCacheData
        )
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "Cache-Control"),
            "no-cache"
        )
    }

    func testDevicePreviewRevalidatesWithETagAndHandles304() async throws {
        let transport = RecordingPreviewTransport(
            response: TesseraeHTTPResponse(
                data: Data(),
                statusCode: 304,
                headers: ["etag": "\"device-preview-digest\""]
            )
        )
        let client = try await makeClient(transport: transport)

        let result = try await client.fetchDevicePreview(
            id: "display-one",
            revision: nil,
            ifNoneMatch: "\"device-preview-digest\"",
            instance: instance
        )

        XCTAssertEqual(result, .notModified)
        let capturedRequest = await transport.lastRequest()
        let request = try XCTUnwrap(capturedRequest)
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "If-None-Match"),
            "\"device-preview-digest\""
        )
        XCTAssertEqual(
            request.cachePolicy,
            .reloadIgnoringLocalCacheData
        )
    }

    func testDevicePreviewRequestsAnExactPendingRevision() async throws {
        let transport = RecordingPreviewTransport(
            response: TesseraeHTTPResponse(
                data: Data("pending-png-data".utf8),
                statusCode: 200,
                headers: [:]
            )
        )
        let client = try await makeClient(transport: transport)

        _ = try await client.fetchDevicePreview(
            id: "display-one",
            revision: "pending-revision",
            ifNoneMatch: nil,
            instance: instance
        )

        let capturedRequest = await transport.lastRequest()
        let request = try XCTUnwrap(capturedRequest)
        XCTAssertEqual(
            URLComponents(
                url: try XCTUnwrap(request.url),
                resolvingAgainstBaseURL: false
            )?.queryItems,
            [URLQueryItem(name: "revision", value: "pending-revision")]
        )
    }

    func testNativePreviewUsesItsOwnScopedRouteAndRevalidatesTheImage() async throws {
        let transport = RecordingPreviewTransport(response: .init(data: Data(), statusCode: 304))
        let client = try await makeClient(transport: transport)
        let result = try await client.fetchNativePanelPreview(
            id: "study", revision: "rotated-home", ifNoneMatch: "cached", instance: instance
        )
        XCTAssertEqual(result, .notModified)
        let captured = await transport.lastRequest()
        let request = try XCTUnwrap(captured)
        XCTAssertEqual(request.url?.path, "/api/app/v1/devices/study/native-preview")
        XCTAssertEqual(request.url?.query, "revision=rotated-home")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer tc_preview_test")
        XCTAssertEqual(request.value(forHTTPHeaderField: "If-None-Match"), "cached")
        XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
    }

    func testDashboardPreviewCarriesTargetAndPreparingDelay() async throws {
        let transport = RecordingPreviewTransport(
            response: TesseraeHTTPResponse(
                data: Data(),
                statusCode: 202,
                headers: ["retry-after": "2"]
            )
        )
        let client = try await makeClient(transport: transport)

        let result = try await client.fetchDashboardPreview(
            id: "pantry",
            deviceID: "display-one",
            ifNoneMatch: nil,
            instance: instance
        )

        XCTAssertEqual(result, .preparing(retryAfterSeconds: 2))
        let capturedRequest = await transport.lastRequest()
        let request = try XCTUnwrap(capturedRequest)
        XCTAssertEqual(
            URLComponents(
                url: try XCTUnwrap(request.url),
                resolvingAgainstBaseURL: false
            )?.queryItems,
            [URLQueryItem(name: "device_id", value: "display-one")]
        )
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "Cache-Control"),
            "no-cache"
        )
    }

    func testMissingPreviewIsAnOptionalNotFoundResult() async throws {
        let transport = RecordingPreviewTransport(
            response: TesseraeHTTPResponse(
                data: Data(),
                statusCode: 404
            )
        )
        let client = try await makeClient(transport: transport)

        let result = try await client.fetchDashboardPreview(
            id: "unknown",
            deviceID: nil,
            ifNoneMatch: nil,
            instance: instance
        )

        XCTAssertEqual(result, .notFound)
    }

    private func makeClient(
        transport: RecordingPreviewTransport
    ) async throws -> LiveTesseraeClient {
        let credentials = InMemoryCredentialStore()
        await credentials.save(
            token: "tc_preview_test",
            for: instance.id
        )
        return LiveTesseraeClient(
            credentials: credentials,
            identity: TesseraeClientIdentity(
                appVersion: "0.1.0",
                installationID: "preview-test-installation"
            ),
            transport: transport
        )
    }

    private var instance: TesseraeInstance {
        TesseraeInstance(
            id: "home",
            name: "Home",
            baseURL: URL(string: "https://tesserae.example")!,
            serverVersion: "0.208.0",
            timezone: "Asia/Shanghai",
            webURL: "https://tesserae.example/"
        )
    }
}

private actor RecordingPreviewTransport: TesseraeHTTPTransporting {
    private let response: TesseraeHTTPResponse
    private var requests: [URLRequest] = []

    init(response: TesseraeHTTPResponse) {
        self.response = response
    }

    func send(_ request: URLRequest) -> TesseraeHTTPResponse {
        requests.append(request)
        return response
    }

    func lastRequest() -> URLRequest? {
        requests.last
    }
}
