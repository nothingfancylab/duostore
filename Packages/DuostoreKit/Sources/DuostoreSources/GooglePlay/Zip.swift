import Foundation
import zlib

/// Reads one file out of a zip archive, as Google Play's report archives hold one CSV file each. Only what
/// those archives need: a single disk, no ZIP64, entries stored or deflated. The sizes and the CRC come from
/// the central directory, so an entry written with a data descriptor reads too. Anything else, a wrong CRC, or
/// a file past `maxBytes`, throws `.badResponse`.
enum Zip {
    private static let endSignature: UInt32 = 0x0605_4B50
    private static let centralSignature: UInt32 = 0x0201_4B50
    private static let localSignature: UInt32 = 0x0403_4B50
    private static let endLength = 22
    private static let centralLength = 46
    private static let localLength = 30

    /// The contents of the first entry whose name ends in `.<extension>`, case ignored.
    static func firstFile(in data: Data, extension suffix: String, maxBytes: Int) throws -> Data {
        let bytes = [UInt8](data)
        let end = try endRecord(bytes)
        let count = Int(u16(bytes, end + 10))
        var position = Int(u32(bytes, end + 16))
        for _ in 0 ..< count {
            guard position + centralLength <= bytes.count, u32(bytes, position) == centralSignature else {
                throw SourceError.badResponse
            }
            let method = u16(bytes, position + 10)
            let crc = u32(bytes, position + 16)
            let packedSize = Int(u32(bytes, position + 20))
            let size = Int(u32(bytes, position + 24))
            let nameLength = Int(u16(bytes, position + 28))
            let extraLength = Int(u16(bytes, position + 30))
            let commentLength = Int(u16(bytes, position + 32))
            let offset = Int(u32(bytes, position + 42))
            let nameEnd = position + centralLength + nameLength
            guard nameEnd <= bytes.count else { throw SourceError.badResponse }
            let name = String(bytes: bytes[(position + centralLength) ..< nameEnd], encoding: .utf8) ?? ""
            position = nameEnd + extraLength + commentLength
            guard name.lowercased().hasSuffix("." + suffix.lowercased()) else { continue }
            guard size <= maxBytes else { throw SourceError.badResponse }
            let packed = try entryData(bytes, offset: offset, packedSize: packedSize)
            let contents: Data = switch method {
            case 0: packed
            case 8: try Gzip.inflateRaw(packed, maxBytes: maxBytes)
            default: throw SourceError.badResponse
            }
            guard contents.count == size, checksum(contents) == crc else { throw SourceError.badResponse }
            return contents
        }
        throw SourceError.badResponse
    }

    /// The offset of the end-of-central-directory record: searched from the end, past a comment of up to
    /// 65,535 bytes.
    private static func endRecord(_ bytes: [UInt8]) throws -> Int {
        guard bytes.count >= endLength else { throw SourceError.badResponse }
        let lowest = max(0, bytes.count - endLength - 0xFFFF)
        var position = bytes.count - endLength
        while position >= lowest {
            if u32(bytes, position) == endSignature {
                return position
            }
            position -= 1
        }
        throw SourceError.badResponse
    }

    private static func entryData(_ bytes: [UInt8], offset: Int, packedSize: Int) throws -> Data {
        guard offset + localLength <= bytes.count, u32(bytes, offset) == localSignature else {
            throw SourceError.badResponse
        }
        let start = offset + localLength + Int(u16(bytes, offset + 26)) + Int(u16(bytes, offset + 28))
        guard start + packedSize <= bytes.count else { throw SourceError.badResponse }
        return Data(bytes[start ..< (start + packedSize)])
    }

    private static func checksum(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { buffer in
            UInt32(crc32(0, buffer.bindMemory(to: Bytef.self).baseAddress, uInt(buffer.count)))
        }
    }

    /// Little-endian integers; past the end of the data, 0, which no signature or check accepts.
    private static func u16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        guard offset + 2 <= bytes.count else { return 0 }
        return UInt16(bytes[offset]) | UInt16(bytes[offset + 1]) << 8
    }

    private static func u32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        guard offset + 4 <= bytes.count else { return 0 }
        return (0 ..< 4).reduce(UInt32(0)) { $0 | UInt32(bytes[offset + $1]) << (8 * $1) }
    }
}
