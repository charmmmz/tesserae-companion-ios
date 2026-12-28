import XCTest
import Testing
import UIKit
import TesseraeKit
@testable import Tesserae_Companion

final class BLEPhotoTests: XCTestCase {
    private var chromaInfo: [String: Any] {
        ["event": "photo_info", "version": 1, "width": 400, "height": 300,
         "format": BLEPhotoTransfer.format, "bytes": 30_000, "chunk_bytes": 192,
         "screen_mode": "bluetooth", "refresh_speed": "chroma", "ppc1_bytes": 60_012]
    }

    func testChromaIsNeverInferredFromFirmwareSpeedOrFrameLength() throws {
        var legacy = chromaInfo
        legacy["ppc1_bytes"] = nil
        let stock = BLEPhotoDeviceStatus(event: legacy)
        XCTAssertFalse(stock.usesChroma16)
        XCTAssertEqual(try BLEPhotoTransfer(data: Data(count: 30_000), id: 1, picPakStatus: stock)
            .beginCommand["format"] as? String, BLEPhotoTransfer.format)
        for value in [true, 60_012.5, 60_000, 90_012, "60012", NSNull()] as [Any] {
            legacy["ppc1_bytes"] = value
            XCTAssertFalse(BLEPhotoDeviceStatus(event: legacy).usesChroma16)
        }
        for (field, value) in [("refresh_speed", "native"), ("screen_mode", "wifi"),
                               ("event", "photo_capabilities")] {
            var event = chromaInfo
            event[field] = value
            XCTAssertFalse(BLEPhotoDeviceStatus(event: event).usesChroma16)
        }
        let photo = BLEPhotoDeviceStatus(event: chromaInfo)
        XCTAssertTrue(photo.usesChroma16)
        XCTAssertThrowsError(try BLEPhotoTransfer(data: Data(count: 60_012), id: 1, picPakStatus: photo))
        XCTAssertThrowsError(try BLEPhotoTransfer(data: Data(count: 30_000), id: 1, picPakStatus: photo))
    }

    func testPPC1HeaderDigestAndWindowRecoveryAcrossFrameHalves() throws {
        // Mapping B, zero indices. CRC and SHA-256 independently calculated with zlib/hashlib.
        let frame = Data("PPC1B".utf8) + Data([0, 0, 0, 0xa3, 0x1e, 0x29, 0xf2]) + Data(count: 60_000)
        let status = BLEPhotoDeviceStatus(event: chromaInfo)
        XCTAssertThrowsError(try BLEPhotoTransfer(data: frame, id: 1))
        XCTAssertThrowsError(try BLEPhotoTransfer(data: frame, id: 1,
            capabilities: BluetoothPhotoV2Tests.capabilities(), picPakStatus: status))
        let transport = BLEPhotoTransport(packetBytes: 192, windowSize: 4, usesWriteWithoutResponse: true)
        var transfer = try BLEPhotoTransfer(data: frame, id: 9, transport: transport, picPakStatus: status)
        let begin = transfer.beginCommand
        XCTAssertEqual(begin["format"] as? String, "picpak-ppc1")
        XCTAssertEqual(begin["bytes"] as? Int, 60_012)
        XCTAssertEqual(begin["sha256"] as? String, "fe8d057ab422979ed05dc77bb7756b20a0a679c06075d73da48f72f61e09bd8d")
        XCTAssertNil(begin["encoding"])
        XCTAssertNil(begin["schema"])
        XCTAssertTrue(try transfer.acknowledge(0))
        var received = Data()
        var retried = false
        while !transfer.waitingForReceipt {
            let packets = transfer.nextPackets()
            guard !packets.isEmpty else { return XCTFail("Stalled transfer") }
            if !retried, transfer.offset < 30_012, transfer.expectedOffset > 30_012 {
                try transfer.resynchronize(transfer.offset)
                XCTAssertEqual(transfer.nextPackets(), packets)
                retried = true
            }
            for packet in packets {
                let offset = packet[4..<8].reduce(0) { ($0 << 8) | Int($1) }
                XCTAssertEqual(offset, received.count)
                received.append(packet.dropFirst(8))
            }
            XCTAssertTrue(try transfer.acknowledge(received.count))
        }
        XCTAssertTrue(retried)
        XCTAssertEqual(received, frame)
        XCTAssertEqual(transfer.offset, 60_012)
    }

    func testPhotoStatusParsesFirmwareReplyWithoutChangingTransferContract() throws {
        let data = Data("""
        {"event":"photo_info","version":1,"width":400,"height":300,"bytes":30000,
         "chunk_bytes":192,"format":"picpak-bwry2-bottom-up","battery_mv":3900,"battery_pct":65,
         "low_battery":false,"refresh_speed":"5s","screen_mode":"bluetooth"}
        """.utf8)
        let event = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let status = BLEPhotoDeviceStatus(event: event)
        XCTAssertEqual(status.batteryMillivolts, 3900)
        XCTAssertEqual(status.batteryPercent, 65)
        XCTAssertEqual(status.batteryText, "65%")
        XCTAssertEqual(status.lowBattery, false)
        XCTAssertEqual(status.refreshSpeed, .fiveSeconds)
        XCTAssertEqual(status.screenMode, .bluetooth)
        XCTAssertEqual(event["bytes"] as? Int, BLEPhotoTransfer.byteCount)
    }

    func testPhotoStatusKeepsMissingAndInvalidValuesUnknown() {
        let legacy = BLEPhotoDeviceStatus(event: [:])
        XCTAssertNil(legacy.batteryMillivolts)
        XCTAssertNil(legacy.batteryText)
        XCTAssertNil(legacy.lowBattery)
        XCTAssertNil(legacy.refreshSpeed)
        XCTAssertNil(legacy.screenMode)
        for value in [NSNull(), -1, 0, 2499, 5001, 3900.5, true, "3900"] as [Any] {
            let status = BLEPhotoDeviceStatus(event: ["battery_mv": value, "low_battery": true,
                                                      "refresh_speed": "future", "screen_mode": "future"])
            XCTAssertNil(status.batteryMillivolts)
            XCTAssertNil(status.lowBattery)
            XCTAssertNil(status.refreshSpeed)
            XCTAssertNil(status.screenMode)
        }
    }

    func testPhotoStatusUsesDeviceLowBatteryFlagAndSupportsAllRefreshSpeeds() {
        let low = BLEPhotoDeviceStatus(event: ["battery_mv": 3350, "low_battery": true,
                                               "refresh_speed": "native", "screen_mode": "wifi"])
        XCTAssertEqual(low.lowBattery, true)
        XCTAssertEqual(low.refreshSpeed, .native)
        XCTAssertEqual(low.screenMode, .wifi)
        let incomplete = BLEPhotoDeviceStatus(event: ["battery_mv": 3350, "refresh_speed": "10s"])
        XCTAssertNil(incomplete.lowBattery) // Do not invent a warning for older firmware.
        XCTAssertEqual(incomplete.refreshSpeed, .tenSeconds)
        XCTAssertNil(BLEPhotoDeviceStatus(event: ["battery_mv": 3900, "low_battery": 1]).lowBattery)
    }

    func testTransferRejectsWrongSizesAndOutOfOrderAcknowledgements() throws {
        XCTAssertThrowsError(try BLEPhotoTransfer(data: Data(count: 29999), id: 1))
        XCTAssertThrowsError(try BLEPhotoTransfer(data: Data(count: 30000), id: 0))
        var transfer = try BLEPhotoTransfer(data: Data(repeating: 0x1b, count: 30000), id: 0x01020304)
        XCTAssertThrowsError(try transfer.acknowledge(192))
        XCTAssertTrue(try transfer.acknowledge(0))
        let packet = try XCTUnwrap(transfer.nextPacket())
        XCTAssertEqual(packet.count, 200)
        XCTAssertEqual(packet.prefix(9), Data([1,2,3,4,0,0,0,0,0x1b]))
        XCTAssertFalse(try transfer.acknowledge(0)) // stale ACK cannot send another chunk
        XCTAssertThrowsError(try transfer.acknowledge(193))
        XCTAssertTrue(try transfer.acknowledge(192))
        while let packet = transfer.nextPacket() {
            XCTAssertLessThanOrEqual(packet.count, 200)
            XCTAssertTrue(try transfer.acknowledge(transfer.expectedOffset))
        }
        XCTAssertTrue(transfer.waitingForReceipt)
        XCTAssertEqual(transfer.offset, 30000)
        XCTAssertFalse(try transfer.acknowledge(30000))
    }

    @MainActor
    func testPhotoKeychainRoundTripAndRevocation() throws {
        let id = "test-photo-" + UUID().uuidString
        let key = Data(repeating: 0x5a, count: 32)
        defer { BLEPhotoKeyStore.remove(id) }
        XCTAssertNil(BLEPhotoKeyStore.read(id))
        try BLEPhotoKeyStore.save(key, for: id)
        XCTAssertEqual(BLEPhotoKeyStore.read(id), key)
        let replacement = Data(repeating: 0xa5, count: 32)
        try BLEPhotoKeyStore.save(replacement, for: id)
        XCTAssertEqual(BLEPhotoKeyStore.read(id), replacement)
        BLEPhotoKeyStore.remove(id)
        XCTAssertNil(BLEPhotoKeyStore.read(id))
    }

    func testPhotoAdvertisementIsDistinctAndOldFirmwareHasNoModePicker() throws {
        let ad = try XCTUnwrap(BLESetupAdvertisement(serviceData: Data([2,4,11,1,2,3,4,5,6,7])))
        XCTAssertEqual(ad.mode, .photo)
        XCTAssertNotEqual(BLESetupProtocol.photoServiceUUID, BLESetupProtocol.serviceUUID)
        XCTAssertNil(NearbyDeviceDiagnostics(event: ["refresh_speed": "5s"]).screenMode)
        XCTAssertEqual(NearbyDeviceDiagnostics(event: ["screen_mode": "bluetooth"]).screenMode, .bluetooth)
        XCTAssertNil(NearbyDeviceDiagnostics(event: ["screen_mode": "future-mode"]).screenMode)
    }

    func testUnreadableModeIsExplicitAndOlderDiagnosticsRemainUnknown() {
        let corrupt = NearbyDeviceDiagnostics(event: ["screen_mode_error": true])
        XCTAssertNil(corrupt.screenMode)
        XCTAssertTrue(corrupt.screenModeUnavailable)
        for value in [false, 1, "true", NSNull()] as [Any] {
            XCTAssertFalse(NearbyDeviceDiagnostics(event: ["screen_mode_error": value]).screenModeUnavailable)
        }
        XCTAssertFalse(NearbyDeviceDiagnostics(event: [:]).screenModeUnavailable)
    }

    func testPixelPackingPreservesPaletteAndBottomUpRows() throws {
        let palette: [[UInt8]] = [[0,0,0,255], [255,255,255,255], [255,255,0,255], [255,0,0,255]]
        var pixels = Data()
        for y in 0..<300 { for x in 0..<400 {
            pixels.append(contentsOf: palette[y == 299 ? 3 - (x % 4) : x % 4])
        } }
        let packed = try PicPakPhotoEncoder.encode(rgba: pixels)
        XCTAssertEqual(packed.count, 30000)
        XCTAssertEqual(packed.prefix(100), Data(repeating: 0xe4, count: 100))
        XCTAssertEqual(packed.suffix(100), Data(repeating: 0x1b, count: 100))
        XCTAssertThrowsError(try PicPakPhotoEncoder.encode(rgba: Data(count: 4)))
    }

    @MainActor
    func testRasterOrientationAndCropMatchThePreview() throws {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 300), format: format).image { c in
            UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 800, height: 150))
            UIColor.yellow.setFill(); c.fill(CGRect(x: 0, y: 150, width: 800, height: 150))
        }
        let raster = try PicPakPhotoEncoder.raster(image: image, fit: .fill, framing: .centeredFill)
        let packed = try PicPakPhotoEncoder.encode(rgba: raster)
        XCTAssertEqual(packed.prefix(100), Data(repeating: 0xaa, count: 100)) // bottom = yellow
        XCTAssertEqual(packed.suffix(100), Data(repeating: 0xff, count: 100)) // top = red
        let halves = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 300), format: format).image { c in
            UIColor.white.setFill(); c.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
            UIColor.black.setFill(); c.fill(CGRect(x: 400, y: 0, width: 400, height: 300))
        }
        let right = try PicPakPhotoEncoder.raster(image: halves, fit: .fill,
                                                 framing: .init(focusX: 1, focusY: 0.5, zoom: 1))
        XCTAssertEqual(try PicPakPhotoEncoder.encode(rgba: right), Data(count: 30000))
    }
}

struct BLEBatteryReadingTests {
    @Test(arguments: [0, 65, 100])
    func photoAndDiagnosticsUseTheSameDevicePercentage(percent: Int) {
        let event: [String: Any] = ["battery_mv": 3900, "battery_pct": percent]
        let photo = BLEPhotoDeviceStatus(event: event)
        #expect(photo.batteryPercent == percent)
        #expect(photo.batteryText == "\(percent)%")
        #expect(photo.voltageText != nil)
        #expect(NearbyDeviceDiagnostics(event: event).batteryPercent == percent)
    }

    @Test(arguments: ["null", "true", "-1", "101", "65.5", "\"65\""])
    func invalidPercentagesStayUnknown(jsonValue: String) throws {
        let data = Data("{\"battery_mv\":3900,\"battery_pct\":\(jsonValue)}".utf8)
        let event = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(BLEPhotoDeviceStatus(event: event).batteryPercent == nil)
        #expect(NearbyDeviceDiagnostics(event: event).batteryPercent == nil)
        #expect(BLEPhotoDeviceStatus(event: event).batteryMillivolts == 3900)
    }

    @Test func missingPercentageIsNotDerivedFromVoltageAndGaugePercentageCanStandAlone() {
        #expect(BLEPhotoDeviceStatus(event: ["battery_mv": 3900]).batteryText == nil)
        #expect(BLEPhotoDeviceStatus(event: ["battery_pct": 65]).batteryText == "65%")
        #expect(BLEPhotoDeviceStatus(event: ["battery_pct": 0]).batteryText == "0%")
    }
}
