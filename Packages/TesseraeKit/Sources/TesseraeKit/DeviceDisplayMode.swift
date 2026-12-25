/// The server's selection for the next Wi-Fi heartbeat. Independent of BLE transport.
public struct DeviceDisplayMode: Decodable, Equatable, Sendable {
    public enum Mode: String, Codable, Sendable {
        case frames, native
    }

    public let deviceID: String
    public let mode: Mode
    public let canEnableNative: Bool
    public let unavailableReason: String?
    public let panelName: String?

    private enum CodingKeys: String, CodingKey {
        case deviceID = "deviceId"
        case mode, canEnableNative, unavailableReason, panelName
    }
}
