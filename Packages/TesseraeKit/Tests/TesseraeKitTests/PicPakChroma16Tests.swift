import CryptoKit
import Foundation
import Testing
@testable import TesseraeKit

struct PicPakChroma16Tests {
    typealias Encoder = PicPakChroma16Encoder

    @Test(arguments: [
        (Encoder.Profile.a, [0x41, 0, 0, 0, 0x76, 0x6b, 0x44, 0x86] as [UInt8]),
        (.b, [0x42, 0, 0, 0, 0xe3, 0xa3, 0xeb, 0x6c]),
        (.c, [0x41, 0, 0, 0, 0x76, 0x6b, 0x44, 0x86])
    ])
    func packsBottomRowFirstAndChecksumsPanelAndPixels(profile: Encoder.Profile, header: [UInt8]) throws {
        var pixels = Data(count: 400 * 300)
        pixels[0..<4] = Data([0, 1, 2, 3])
        pixels[398..<400] = Data([10, 11])
        let bottom = 299 * 400
        pixels[bottom..<(bottom + 4)] = Data([15, 14, 13, 12])
        let frame = try Encoder.pack(indices: pixels, profile: profile)
        #expect(frame.count == 60_012)
        #expect(Encoder.isValidFrame(frame))
        for offset in [0, 4, 6, 8, 30_012, 60_011] {
            var broken = frame
            broken[offset] ^= 1
            #expect(!Encoder.isValidFrame(broken))
        }
        #expect(!Encoder.isValidFrame(frame.dropLast()))
        #expect(frame.prefix(12) == Data("PPC1".utf8) + Data(header))
        #expect(frame[12..<14] == Data([0xfe, 0xdc]))
        #expect(frame.suffix(200).prefix(2) == Data([0x01, 0x23]))
        #expect(frame.last == 0xab)
    }

    @Test(arguments: [0, 479_999, 480_001])
    func rejectsInvalidRasterSize(bytes: Int) async {
        await #expect(throws: Encoder.EncodingError.invalidPixels) {
            try await Encoder.encode(rgba: Data(count: bytes))
        }
    }

    @Test func rejectsMalformedIndexBuffers() {
        #expect(throws: Encoder.EncodingError.invalidIndices) {
            try Encoder.pack(indices: Data(count: 119_999), profile: .a)
        }
        var pixels = Data(count: 120_000)
        pixels[119_999] = 16
        #expect(throws: Encoder.EncodingError.invalidIndices) {
            try Encoder.pack(indices: pixels, profile: .a)
        }
    }

    @Test func cancelledRenderDoesNotProduceAFrame() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await Encoder.encode(rgba: Data(count: 480_000))
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    // dmellok/tesserae #825, 1fd5ec71, test_encoder_uses_only_indexed_shades_for_gradient.
    // Hash the complete PPC1 frame produced by the reference with vflip=True.
    @Test(arguments: [
        (Encoder.Profile.a, "eb616bc2a634432196b081a7e243c5dc9d0058dcae79026c2560745b2b5e8ac0"),
        (.b, "8812fd32bd073dbdc8e2fb6746dfd147353adc1d0ceab179f19ca0c61bddf6e5"),
        (.c, "8e533f8d87b4350d4c57b770cc89c6028a7c984e69c609c989a5fe7fee7c749a")
    ])
    func matchesReferenceGradient(profile: Encoder.Profile, sha256: String) async throws {
        var rgba = Data(capacity: 400 * 300 * 4)
        for y in 0..<300 {
            for x in 0..<400 {
                rgba.append(contentsOf: [UInt8(x * 255 / 399), UInt8(y * 255 / 299), 128, 255])
            }
        }
        let frame = try await Encoder.encode(rgba: rgba, profile: profile)
        #expect(frame.count == 60_012)
        let digest = SHA256.hash(data: frame).map { String(format: "%02x", $0) }.joined()
        #expect(digest == sha256)
        if let folder = ProcessInfo.processInfo.environment["TESSERAE_BLE_PHOTO_INTEROP_DIR"] {
            let root = URL(fileURLWithPath: folder, isDirectory: true)
            try frame.write(to: root.appendingPathComponent("picpak-\(profile.rawValue).ppc1"))
        }
    }
}
