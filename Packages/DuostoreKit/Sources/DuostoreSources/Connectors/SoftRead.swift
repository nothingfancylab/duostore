/// How an extra read went: one that the source can lack without failing the sync.
public enum ReadState: String, Codable, Sendable {
    case loaded, notAllowed, unreadable
}

/// Runs an extra read. A refused or unreadable answer becomes a state with no value; anything else
/// (offline, rate limited, unauthorized, cancelled) is thrown and fails the sync.
func softRead<Value>(_ read: () async throws -> Value) async throws -> (ReadState, Value?) {
    do {
        return try await (.loaded, read())
    } catch SourceError.forbidden {
        return (.notAllowed, nil)
    } catch SourceError.badResponse, SourceError.http {
        return (.unreadable, nil)
    }
}
