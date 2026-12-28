import CChroma16
import Foundation
import zlib

/// Offline 400 × 300 PicPak photo encoding. A PPC1 frame requires a
/// Chroma-capable receiver. The four-colour Photo v1 format is unchanged.
public enum PicPakChroma16Encoder {
    public enum Profile: String, CaseIterable, Sendable {
        case a = "A", b = "B", c = "C"

        fileprivate var calibration: UInt8 {
            switch self {
            case .a: UInt8(ascii: "A")
            case .b: UInt8(ascii: "B")
            case .c: UInt8(ascii: "C")
            }
        }

        // C has its own measurements but uses the same physical shades as A.
        fileprivate var panel: UInt8 { self == .c ? Profile.a.calibration : calibration }
    }

    public enum EncodingError: Error, Equatable {
        case invalidPixels, invalidIndices, insufficientMemory
    }

    public static let width = ChromaWidth
    public static let height = ChromaHeight
    private static let headerSize = 12
    public static let frameSize = headerSize + width * height / 2

    /// Input is top-down sRGB RGBA8 at native resolution. Straight alpha is
    /// composited over white. The existing opaque PicPak raster can be used as is.
    #if compiler(>=6.2)
    @concurrent
    #endif
    public static func encode(rgba: Data, profile: Profile = .a) async throws -> Data {
        try Task.checkCancellation()
        guard rgba.count == width * height * 4 else { throw EncodingError.invalidPixels }

        var indices = Data(count: width * height)
        let result = indices.withUnsafeMutableBytes { output in
            rgba.withUnsafeBytes { input in
                tesserae_chroma16_render(input.bindMemory(to: UInt8.self).baseAddress, input.count,
                                         profile.calibration, output.bindMemory(to: UInt8.self).baseAddress,
                                         output.count, { Task.isCancelled })
            }
        }
        switch Int(result) {
        case ChromaOK: break
        case ChromaCancelled: throw CancellationError()
        case ChromaNoMemory: throw EncodingError.insufficientMemory
        default: throw EncodingError.invalidPixels
        }
        try Task.checkCancellation()
        let frame = try pack(indices: indices, profile: profile)
        try Task.checkCancellation()
        return frame
    }

    /// Validate the complete PPC1 frame before starting a Bluetooth transfer.
    public static func isValidFrame(_ frame: Data) -> Bool {
        guard frame.count == frameSize, frame.starts(with: "PPC1".utf8) else { return false }
        return frame.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            guard bytes[4] == Profile.a.panel || bytes[4] == Profile.b.panel,
                  bytes[5] == 0, bytes[6] == 0, bytes[7] == 0 else { return false }
            let stored = bytes.loadUnaligned(fromByteOffset: 8, as: UInt32.self)
            return UInt32(littleEndian: stored) == checksum(bytes)
        }
    }

    // CRC covers the eight-byte prefix and pixels, skipping the checksum itself.
    private static func checksum(_ frame: UnsafeRawBufferPointer) -> UInt32 {
        let bytes = frame.bindMemory(to: UInt8.self)
        let prefix = crc32(0, bytes.baseAddress, 8)
        return UInt32(crc32(prefix, bytes.baseAddress?.advanced(by: headerSize), UInt32(frameSize - headerSize)))
    }

    /// Convert top-down palette indices to bottom-up scan order, left pixel first.
    static func pack(indices: Data, profile: Profile) throws -> Data {
        guard indices.count == width * height else { throw EncodingError.invalidIndices }
        var frame = Data(count: frameSize)
        try frame.withUnsafeMutableBytes { (output: UnsafeMutableRawBufferPointer) in
            output.copyBytes(from: "PPC1".utf8)
            output[4] = profile.panel
            try indices.withUnsafeBytes { (pixels: UnsafeRawBufferPointer) in
                for y in 0..<height {
                    let row = (height - 1 - y) * width
                    let start = headerSize + y * width / 2
                    for x in stride(from: 0, to: width, by: 2) {
                        let left = pixels[row + x], right = pixels[row + x + 1]
                        guard left < 16, right < 16 else { throw EncodingError.invalidIndices }
                        output[start + x / 2] = (left << 4) | right
                    }
                }
            }
            let crc = checksum(UnsafeRawBufferPointer(output))
            output.storeBytes(of: crc.littleEndian, toByteOffset: 8, as: UInt32.self)
        }
        return frame
    }
}
