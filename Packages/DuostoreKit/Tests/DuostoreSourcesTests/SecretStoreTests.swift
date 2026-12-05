import DuostoreSources
import Foundation
import Testing

struct SecretStoreTests {
    @Test func saveThenReadRoundTrips() throws {
        let store = InMemorySecretStore()
        try store.save(Data([1, 2, 3]), account: "a")
        #expect(try store.read(account: "a") == Data([1, 2, 3]))
    }

    @Test func saveOverwrites() throws {
        let store = InMemorySecretStore()
        try store.save(Data([1]), account: "a")
        try store.save(Data([9, 9]), account: "a")
        #expect(try store.read(account: "a") == Data([9, 9]))
    }

    @Test func deleteRemovesTheValue() throws {
        let store = InMemorySecretStore()
        try store.save(Data([1]), account: "a")
        try store.delete(account: "a")
        #expect(try store.read(account: "a") == nil)
    }

    @Test func readOfAbsentAccountIsNil() throws {
        #expect(try InMemorySecretStore().read(account: "missing") == nil)
    }

    @Test func deleteOfAbsentAccountDoesNotThrow() throws {
        try InMemorySecretStore().delete(account: "missing")
    }

    @Test func accountsAreIndependent() throws {
        let store = InMemorySecretStore()
        try store.save(Data([1]), account: "a")
        try store.save(Data([2]), account: "b")
        #expect(try store.read(account: "a") == Data([1]))
        #expect(try store.read(account: "b") == Data([2]))
    }
}
