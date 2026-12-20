import Foundation
import zlib

/// Zip archives built in memory with invented contents: stored or deflated entries, a local header and a
/// central directory entry each, and the end-of-central-directory record.
enum ZipFixtures {
    struct Entry {
        let name: String
        let contents: Data
        var deflate = true
        /// Written in place of the real CRC-32 when set.
        var crc: UInt32?
    }

    static func archive(_ entries: [Entry]) -> Data {
        var body = Data()
        var directory = Data()
        for entry in entries {
            let packed = entry.deflate ? rawDeflate(entry.contents) : entry.contents
            let crc = entry.crc ?? checksum(entry.contents)
            let name = Data(entry.name.utf8)
            let offset = UInt32(body.count)
            let method: UInt16 = entry.deflate ? 8 : 0

            body.append(le32(0x0403_4B50))
            body.append(le16(20) + le16(0) + le16(method) + le16(0) + le16(0))
            body.append(le32(crc) + le32(UInt32(packed.count)) + le32(UInt32(entry.contents.count)))
            body.append(le16(UInt16(name.count)) + le16(0))
            body.append(name)
            body.append(packed)

            directory.append(le32(0x0201_4B50))
            directory.append(le16(20) + le16(20) + le16(0) + le16(method) + le16(0) + le16(0))
            directory.append(le32(crc) + le32(UInt32(packed.count)) + le32(UInt32(entry.contents.count)))
            directory.append(le16(UInt16(name.count)) + le16(0) + le16(0) + le16(0) + le16(0) + le32(0))
            directory.append(le32(offset))
            directory.append(name)
        }
        var end = le32(0x0605_4B50) + le16(0) + le16(0)
        end += le16(UInt16(entries.count)) + le16(UInt16(entries.count))
        end += le32(UInt32(directory.count)) + le32(UInt32(body.count)) + le16(0)
        return body + directory + end
    }

    static func checksum(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { bytes in
            UInt32(crc32(0, bytes.bindMemory(to: Bytef.self).baseAddress, uInt(bytes.count)))
        }
    }

    /// A raw deflate stream (no zlib or gzip wrapper), as zip stores it.
    static func rawDeflate(_ data: Data) -> Data {
        var stream = z_stream()
        deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY,
                      ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        defer { deflateEnd(&stream) }
        var input = [UInt8](data)
        var output = [UInt8](repeating: 0, count: data.count + 1024)
        let produced = input.withUnsafeMutableBufferPointer { inBuffer in
            output.withUnsafeMutableBufferPointer { outBuffer in
                stream.next_in = inBuffer.baseAddress
                stream.avail_in = uInt(inBuffer.count)
                stream.next_out = outBuffer.baseAddress
                stream.avail_out = uInt(outBuffer.count)
                deflate(&stream, Z_FINISH)
                return outBuffer.count - Int(stream.avail_out)
            }
        }
        return Data(output.prefix(produced))
    }

    private static func le16(_ value: UInt16) -> Data {
        Data([UInt8(value & 0xFF), UInt8(value >> 8)])
    }

    private static func le32(_ value: UInt32) -> Data {
        Data((0 ..< 4).map { UInt8((value >> (8 * $0)) & 0xFF) })
    }
}
