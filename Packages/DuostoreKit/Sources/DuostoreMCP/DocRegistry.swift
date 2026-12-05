import CryptoKit
import Foundation

/// The tool documents bundled with the module, and the hash that proves one was read.
public struct DocRegistry: Sendable {
    private let documents: [String: String]
    private let indexText: String

    /// Loads the bundled `Docs` folder. A missing file simply has no document.
    public init() {
        var loaded: [String: String] = [:]
        for tool in ToolCatalog.all.map(\.name) {
            loaded[tool] = Self.load(tool)
        }
        documents = loaded
        indexText = Self.load("index") ?? ""
    }

    /// For tests: a registry with exactly these documents.
    init(documents: [String: String], index: String) {
        self.documents = documents
        indexText = index
    }

    private static func load(_ name: String) -> String? {
        guard let folder = Bundle.module.resourceURL?.appendingPathComponent("Docs", isDirectory: true) else {
            return nil
        }
        return try? String(contentsOf: folder.appendingPathComponent("\(name).md"), encoding: .utf8)
    }

    /// Every tool, one line each, and the rules for all tools.
    public func index() -> String {
        indexText
    }

    /// A tool's document and its hash; nil for a name that has no document.
    public func document(for tool: String) -> (text: String, hash: String)? {
        guard let text = documents[tool] else { return nil }
        return (text, Self.hash(text))
    }

    /// The first 16 lowercase hex characters of SHA-256 over the UTF-8 text.
    public static func hash(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}
