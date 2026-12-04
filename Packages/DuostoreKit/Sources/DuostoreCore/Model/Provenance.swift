public struct ProvenanceRow: Hashable, Sendable {
    public let label: String
    public let text: String

    public init(label: String, text: String) {
        self.label = label
        self.text = text
    }
}

/// The rows of a "Data source" popover.
public struct Provenance: Hashable, Sendable {
    public let rows: [ProvenanceRow]

    public init(rows: [ProvenanceRow]) {
        self.rows = rows
    }
}
