import Foundation
import zlib

/// Inflates a gzip body, or a raw deflate stream as a zip entry holds it. Corrupt or truncated data, or output
/// past `maxBytes`, throws `.badResponse`, so a hostile body cannot fill the memory.
enum Gzip {
    private static let chunk = 64 * 1024

    static func decompress(_ data: Data, maxBytes: Int) throws -> Data {
        // 16 + MAX_WBITS: a gzip header and trailer, not a raw zlib stream.
        try inflated(data, windowBits: 16 + MAX_WBITS, maxBytes: maxBytes)
    }

    /// A deflate stream without any header or trailer.
    static func inflateRaw(_ data: Data, maxBytes: Int) throws -> Data {
        try inflated(data, windowBits: -MAX_WBITS, maxBytes: maxBytes)
    }

    private static func inflated(_ data: Data, windowBits: Int32, maxBytes: Int) throws -> Data {
        guard !data.isEmpty else { throw SourceError.badResponse }
        var stream = z_stream()
        guard inflateInit2_(&stream, windowBits, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
        else { throw SourceError.badResponse }
        defer { inflateEnd(&stream) }
        var output = Data()
        var buffer = [UInt8](repeating: 0, count: chunk)
        try data.withUnsafeBytes { (input: UnsafeRawBufferPointer) in
            stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: Bytef.self).baseAddress)
            stream.avail_in = uInt(input.count)
            var status = Z_OK
            while status != Z_STREAM_END {
                let produced = buffer.withUnsafeMutableBufferPointer { out in
                    stream.next_out = out.baseAddress
                    stream.avail_out = uInt(chunk)
                    status = inflate(&stream, Z_NO_FLUSH)
                    return chunk - Int(stream.avail_out)
                }
                // Z_BUF_ERROR here means the input ended before the stream did.
                guard status == Z_OK || status == Z_STREAM_END else { throw SourceError.badResponse }
                output.append(contentsOf: buffer[0 ..< produced])
                guard output.count <= maxBytes else { throw SourceError.badResponse }
            }
        }
        return output
    }
}
