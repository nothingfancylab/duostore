import Foundation
import zlib

/// Hand-written Summary Sales report lines with invented values, and the gzip Apple sends them in.
enum SalesFixtures {
    /// The columns of a Summary Sales report as Apple's help page lists them; the parser does not rely on the order.
    static let header = [
        "Provider", "Provider Country", "SKU", "Developer", "Title", "Version", "Product Type Identifier", "Units",
        "Developer Proceeds", "Begin Date", "End Date", "Customer Currency", "Country Code", "Currency of Proceeds",
        "Apple Identifier", "Customer Price", "Promo Code", "Parent Identifier", "Subscription", "Period",
        "Category", "CMB", "Device", "Supported Platforms", "Proceeds Reason", "Preserved Pricing", "Client",
        "Order Type"
    ]

    struct Line {
        var sku: String
        var productType: String
        var units: String
        var proceeds: String = "0"
        /// MM/DD/YYYY
        var date: String
        var country: String = "US"
        var currency: String = "USD"
        var appleID: String
        var parent: String = ""

        var values: [String: String] {
            [
                "Provider": "APPLE", "Provider Country": "US", "SKU": sku, "Developer": "Invented Studio",
                "Title": "Invented title", "Version": "1.0", "Product Type Identifier": productType, "Units": units,
                "Developer Proceeds": proceeds, "Begin Date": date, "End Date": date, "Customer Currency": currency,
                "Country Code": country, "Currency of Proceeds": currency, "Apple Identifier": appleID,
                "Customer Price": proceeds, "Parent Identifier": parent, "Device": "iPhone"
            ]
        }
    }

    /// Tab-separated text with `columns` in the given order; a column a line has no value for is empty.
    /// `renamed` changes a column's name in the header only.
    static func text(
        _ lines: [Line], columns: [String] = header, renamed: [String: String] = [:], lineEnd: String = "\n"
    ) -> String {
        let rows = [columns.map { renamed[$0] ?? $0 }] + lines.map { line in columns.map { line.values[$0] ?? "" } }
        return rows.map { $0.joined(separator: "\t") }.joined(separator: lineEnd) + lineEnd
    }

    static func report(_ lines: [Line], columns: [String] = header) -> Data {
        gzip(Data(text(lines, columns: columns).utf8))
    }

    /// Gzip of `data`, as `gzip` would write it.
    static func gzip(_ data: Data) -> Data {
        var stream = z_stream()
        let level = Z_DEFAULT_COMPRESSION
        let size = Int32(MemoryLayout<z_stream>.size)
        guard deflateInit2_(&stream, level, Z_DEFLATED, 16 + MAX_WBITS, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, size)
            == Z_OK
        else { return Data() }
        defer { deflateEnd(&stream) }
        var output = [UInt8](repeating: 0, count: Int(deflateBound(&stream, uLong(data.count))) + 64)
        let produced: Int = data.withUnsafeBytes { input in
            output.withUnsafeMutableBufferPointer { out in
                stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: Bytef.self).baseAddress)
                stream.avail_in = uInt(input.count)
                stream.next_out = out.baseAddress
                stream.avail_out = uInt(out.count)
                guard deflate(&stream, Z_FINISH) == Z_STREAM_END else { return 0 }
                return out.count - Int(stream.avail_out)
            }
        }
        return Data(output.prefix(produced))
    }

    /// The path of the sales report request.
    static let path = "/v1/salesReports"
}
