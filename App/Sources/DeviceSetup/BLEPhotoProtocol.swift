import Compression
import Foundation
import CryptoKit
import Security
import TesseraeKit

enum BLEScreenMode: String, Codable, CaseIterable, Sendable {
    case wifi, bluetooth
    var title: String {
        switch self {
        case .wifi: String(localized: "Automatic (Wi-Fi)")
        case .bluetooth: String(localized: "Manual (Bluetooth)")
        }
    }
}

enum BLEPhotoState: Equatable {
    case idle, sending, received
}

/// Battery values are device estimates; never infer charge from a generic curve here.
struct BLEBatteryReading: Equatable, Sendable {
    let millivolts: Int?
    let percent: Int?

    init(event: [String: Any]) {
        millivolts = Self.integer(event["battery_mv"], in: 2500...5000)
        percent = Self.integer(event["battery_pct"], in: 0...100)
    }

    private static func integer(_ value: Any?, in range: ClosedRange<Int>) -> Int? {
        guard let number = value as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID(),
              range.contains(number.intValue),
              number.doubleValue == Double(number.intValue) else { return nil }
        return number.intValue
    }
}

/// Optional status from authenticated photo_info. Older firmware can omit it.
struct BLEPhotoDeviceStatus: Equatable {
    let batteryMillivolts: Int?
    let batteryPercent: Int?
    let lowBattery: Bool?
    let refreshSpeed: BLERefreshSpeed?
    let screenMode: BLEScreenMode?
    let usesChroma16: Bool

    init(event: [String: Any]) {
        let battery = BLEBatteryReading(event: event)
        batteryMillivolts = battery.millivolts
        batteryPercent = battery.percent
        if batteryMillivolts != nil, let low = event["low_battery"] as? NSNumber,
           CFGetTypeID(low) == CFBooleanGetTypeID() {
            lowBattery = low.boolValue
        } else {
            lowBattery = nil
        }
        refreshSpeed = (event["refresh_speed"] as? String).flatMap(BLERefreshSpeed.init)
        screenMode = (event["screen_mode"] as? String).flatMap(BLEScreenMode.init)
        // Stock v0.9.22 can report "chroma" while accepting only BWRY over BLE.
        usesChroma16 = event["event"] as? String == "photo_info"
            && screenMode == .bluetooth && refreshSpeed == .chroma
            && BLEPhotoTransfer.offersPPC1(event)
    }

    var batteryText: String? {
        batteryPercent.map { "\($0)%" }
    }

    var voltageText: String? {
        batteryMillivolts.map {
            (Double($0) / 1000).formatted(.number.precision(.fractionLength(2))) + " V"
        }
    }
}

private extension BluetoothPhotoCapabilities {
    // Require a matching Photo v2 panel as well as each advertised transport flag.
    var supportsExtendedTransport: Bool {
        guard schema == 2, visibleWidth == width, visibleHeight == height, xOffset == 0 else { return false }
        switch (kind, format, width, height) {
        case ("seeed_reterminal_e1001", .mono1, 800, 480),
             ("seeed_reterminal_e1003", .gray4, 1872, 1404),
             ("seeed_reterminal_e1004", .spectra6, 1200, 1600),
             ("seeed_reterminal_sticky", .gray2, 480, 800):
            return true
        default:
            return false
        }
    }
}

/// Optional transport fields shared by authenticated Photo v1/v2 replies.
/// chunk_bytes remains a receiver ceiling, independent of the connection MTU.
struct BLEPhotoTransportCapabilities: Decodable {
    let chunkBytes: Int
    let maxWindow: Int?
    let writeWithoutResponse: Bool?
    var deflateRaw: Bool?
    var wwrWindow: Int?

    enum CodingKeys: String, CodingKey {
        case chunkBytes = "chunk_bytes", maxWindow = "max_window"
        case writeWithoutResponse = "write_without_response"
        case deflateRaw = "deflate_raw", wwrWindow = "wwr_window"
    }

    func negotiate(maximumWriteWithoutResponse: Int,
                   characteristicAllowsWriteWithoutResponse: Bool,
                   panel: BluetoothPhotoCapabilities? = nil) throws -> BLEPhotoTransport {
        guard (1...384).contains(chunkBytes), (1...4).contains(maxWindow ?? 1) else {
            throw BLESetupProtocolError.invalidFrame
        }
        // 8-byte photo header + 4-byte fragment header + 21-byte AES-GCM envelope.
        // Unlike the with-response limit (which can allow ATT long writes), this
        // limit describes data that fits a single ordinary ATT write.
        let eligible = panel?.supportsExtendedTransport == true
        let withoutResponse = writeWithoutResponse == true && characteristicAllowsWriteWithoutResponse
            && maximumWriteWithoutResponse > 33
        let extended = eligible && withoutResponse && wwrWindow == BLEPhotoTransport.extendedWindow
        // A 244-byte ATT value plus ATT/L2CAP headers fits a 251-byte link packet.
        let maximum = extended ? min(maximumWriteWithoutResponse, 244) : maximumWriteWithoutResponse
        let singleWritePixels = maximum > 33 ? maximum - 33 : 0
        return BLEPhotoTransport(
            packetBytes: singleWritePixels > 0 ? min(chunkBytes, singleWritePixels) : chunkBytes,
            windowSize: extended ? BLEPhotoTransport.extendedWindow : (maxWindow ?? 1),
            usesWriteWithoutResponse: withoutResponse,
            deflateRaw: eligible && deflateRaw == true
        )
    }
}

struct BLEPhotoTransport: Equatable {
    static let extendedWindow = 16
    let packetBytes: Int
    let windowSize: Int
    let usesWriteWithoutResponse: Bool
    var deflateRaw = false
}

/// A single ordered queue preserves encrypted counters across control and photo
/// characteristics. WWR consumes platform credit; response writes remain barriers.
struct BLEWriteQueue<Destination> {
    struct Frame {
        let data: Data
        let destination: Destination
        let withoutResponse: Bool
    }
    private var pending: [Frame] = []
    private(set) var inFlight: Frame?
    var isDrained: Bool { pending.isEmpty && inFlight == nil }

    mutating func append(_ data: Data, to destination: Destination, withoutResponse: Bool) {
        pending.append(Frame(data: data, destination: destination, withoutResponse: withoutResponse))
    }

    mutating func next(canSendWithoutResponse: Bool) -> Frame? {
        guard inFlight == nil, let next = pending.first,
              !next.withoutResponse || canSendWithoutResponse else { return nil }
        pending.removeFirst()
        if !next.withoutResponse { inFlight = next }
        return next
    }

    mutating func completeResponse() { inFlight = nil }
}

/// One bounded upload with cumulative acknowledgements. Original Photo v2
/// firmware and PicPak keep a one-packet window unless explicitly negotiated.
struct BLEPhotoTransfer {
    static let byteCount = 30_000
    static let chunkBytes = 192
    static let format = "picpak-bwry2-bottom-up"
    static let chromaFormat = "picpak-ppc1"
    static func offersPPC1(_ event: [String: Any]) -> Bool {
        event["ppc1_bytes"] as? Int == PicPakChroma16Encoder.frameSize
    }
    private let wireFormat: String
    let id: UInt32
    /// Geometry and checksum describe panel bytes. All cursors count wire bytes.
    let frameBytes: Int
    let digest: String
    let data: Data
    let capabilities: BluetoothPhotoCapabilities?
    let transport: BLEPhotoTransport
    private(set) var offset = 0
    private(set) var expectedOffset = 0
    private(set) var isAwaitingBegin = true

    init(data: Data, id: UInt32, capabilities: BluetoothPhotoCapabilities? = nil,
         transport: BLEPhotoTransport? = nil, picPakStatus: BLEPhotoDeviceStatus? = nil) throws {
        try capabilities?.validate()
        let transport = transport ?? BLEPhotoTransport(
            packetBytes: capabilities?.chunkBytes ?? Self.chunkBytes,
            windowSize: capabilities?.maxWindow ?? 1, usesWriteWithoutResponse: false)
        guard id != 0 else { throw BLESetupProtocolError.invalidFrame }
        if picPakStatus?.usesChroma16 == true {
            guard capabilities == nil, PicPakChroma16Encoder.isValidFrame(data) else {
                throw BLESetupProtocolError.invalidFrame
            }
            wireFormat = Self.chromaFormat
        } else {
            guard data.count == (capabilities?.bytes ?? Self.byteCount) else {
                throw BLESetupProtocolError.invalidFrame
            }
            wireFormat = capabilities?.format.rawValue ?? Self.format
        }
        let extended = transport.windowSize == BLEPhotoTransport.extendedWindow
            && transport.usesWriteWithoutResponse && capabilities?.supportsExtendedTransport == true
        let standardWindow = capabilities?.maxWindow ?? (capabilities == nil ? 4 : 1)
        guard (1...(capabilities?.chunkBytes ?? Self.chunkBytes)).contains(transport.packetBytes),
              extended || (1...standardWindow).contains(transport.windowSize),
              !transport.deflateRaw || capabilities?.supportsExtendedTransport == true
        else { throw BLESetupProtocolError.invalidFrame }
        frameBytes = data.count
        digest = Data(SHA256.hash(data: data)).hexString
        self.data = transport.deflateRaw ? (Self.deflate(data) ?? data) : data
        self.id = id
        self.capabilities = capabilities
        self.transport = transport
    }
    /// Apple's COMPRESSION_ZLIB emits a raw RFC 1951 stream. A full or
    /// insufficient destination falls back to the existing uncompressed frame.
    private static func deflate(_ frame: Data) -> Data? {
        var encoded = Data(count: frame.count)
        let length = encoded.withUnsafeMutableBytes { output in
            frame.withUnsafeBytes { input in
                compression_encode_buffer(output.bindMemory(to: UInt8.self).baseAddress!, output.count,
                                          input.bindMemory(to: UInt8.self).baseAddress!, input.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        guard length > 0, length < frame.count else { return nil }
        encoded.count = length
        return encoded
    }

    var beginCommand: [String: Any] {
        var command: [String: Any] = ["op": "photo_begin", "id": id, "bytes": frameBytes,
                                     "format": wireFormat, "sha256": digest]
        if let capabilities {
            command["schema"] = 2
            command["capability_digest"] = capabilities.digest
        }
        if data.count < frameBytes {
            command["encoding"] = "deflate-raw"
            command["wire_bytes"] = data.count
        }
        if windowSize == BLEPhotoTransport.extendedWindow { command["wwr_window"] = windowSize }
        return command
    }

    var windowSize: Int { transport.windowSize }
    var packetBytes: Int { transport.packetBytes }
    var outstandingPacketCount: Int { (expectedOffset - offset + packetBytes - 1) / packetBytes }
    var waitingForReceipt: Bool { !isAwaitingBegin && offset == data.count }

    mutating func acknowledge(_ value: Int) throws -> Bool {
        guard value >= 0, value <= data.count else { throw BLESetupProtocolError.invalidFrame }
        if isAwaitingBegin {
            guard value == 0 else { throw BLESetupProtocolError.invalidFrame }
            isAwaitingBegin = false
            return true
        }
        guard value <= expectedOffset, value == data.count || value % packetBytes == 0 else {
            throw BLESetupProtocolError.invalidFrame
        }
        if value <= offset { return false }
        offset = value
        return true
    }

    /// Only called after photo_status has drained earlier device commands. A
    /// cumulative ACK alone is not a barrier and must never rewind this cursor.
    mutating func resynchronize(_ value: Int) throws {
        guard !isAwaitingBegin, value >= offset, value <= expectedOffset,
              value == data.count || value % packetBytes == 0 else {
            throw BLESetupProtocolError.invalidFrame
        }
        offset = value
        expectedOffset = value
    }

    /// Returns only new packets that fit the free window; a full window waits
    /// for an ACK even when every frame byte has already been sent.
    mutating func nextPackets() -> [Data] {
        var packets: [Data] = []
        while let packet = nextPacket() { packets.append(packet) }
        return packets
    }

    mutating func nextPacket() -> Data? {
        guard !isAwaitingBegin, !waitingForReceipt, expectedOffset < data.count,
              outstandingPacketCount < windowSize else { return nil }
        let start = expectedOffset
        let end = min(start + packetBytes, data.count)
        expectedOffset = end
        return packet(at: start)
    }

    /// Retries preserve the logical packet bytes. The caller must seal each
    /// returned packet again with a fresh authenticated-transport nonce.
    func retryPackets() -> [Data] {
        stride(from: offset, to: expectedOffset, by: packetBytes).map { packet(at: $0) }
    }

    private func packet(at start: Int) -> Data {
        let end = min(start + packetBytes, data.count)
        var packet = Self.bigEndian(id) + Self.bigEndian(UInt32(start))
        packet.append(data[start..<end])
        return packet
    }
    private static func bigEndian(_ value: UInt32) -> Data {
        Data([UInt8(truncatingIfNeeded: value >> 24), UInt8(truncatingIfNeeded: value >> 16),
              UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)])
    }
}

/// Device authorization is local to this installation, never synced to a server.
enum BLEPhotoKeyStore {
    private static func query(_ id: String) -> [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.charmmmz.tesseraecompanion.ble-photo",
         kSecAttrAccount as String: id]
#if !targetEnvironment(simulator)
        if let group = Bundle.main.object(forInfoDictionaryKey: "TesseraeKeychainAccessGroup") as? String,
           !group.contains("$(") {
            query[kSecAttrAccessGroup as String] = group
        }
#endif
        return query
    }
    static func read(_ id: String) -> Data? {
        var q = query(id)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        var status = SecItemCopyMatching(q as CFDictionary, &item)
        // Existing app-only items, if any, migrate when the containing app next reads them.
        if status == errSecItemNotFound, q.removeValue(forKey: kSecAttrAccessGroup as String) != nil {
            status = SecItemCopyMatching(q as CFDictionary, &item)
            if status == errSecSuccess, let data = item as? Data { try? save(data, for: id) }
        }
        guard status == errSecSuccess,
              let data = item as? Data, data.count == 32 else { return nil }
        return data
    }
    static func save(_ data: Data, for id: String) throws {
        guard data.count == 32 else { throw BLESetupProtocolError.invalidFrame }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(query(id) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(id).merging(attributes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
    static func remove(_ id: String) {
        var q = query(id)
        q.removeValue(forKey: kSecAttrAccessGroup as String)
        SecItemDelete(q as CFDictionary)
    }
}
