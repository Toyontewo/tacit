import TacitCore
import Foundation
import Testing

@Suite("Secret stores")
struct SecretStoreTests {
    @Test func inMemoryRoundTrip() throws {
        let store = InMemorySecretStore()
        #expect(try store.read(.deepSeek) == nil)
        #expect(store.contains(.deepSeek) == false)

        try store.write("sk-test", for: .deepSeek)
        #expect(try store.read(.deepSeek) == "sk-test")
        #expect(store.contains(.deepSeek))

        try store.delete(.deepSeek)
        #expect(try store.read(.deepSeek) == nil)
    }

    @Test func emptyValueDoesNotCountAsSet() throws {
        let store = InMemorySecretStore([.assemblyAI: ""])
        #expect(store.contains(.assemblyAI) == false)
    }

    /// Uses the real login Keychain under a throwaway service name, then cleans up.
    @Test func keychainRoundTripAndOverwrite() throws {
        let store = KeychainSecretStore(service: "xyz.toyontewo.Tacit.tests.\(UUID().uuidString)")
        defer { try? store.delete(.openAI) }

        #expect(try store.read(.openAI) == nil)
        try store.write("first", for: .openAI)
        #expect(try store.read(.openAI) == "first")
        try store.write("second", for: .openAI)
        #expect(try store.read(.openAI) == "second")
        try store.delete(.openAI)
        #expect(try store.read(.openAI) == nil)
        // Deleting a missing item is not an error.
        try store.delete(.openAI)
    }
}

@Suite("App paths")
struct AppPathsTests {
    @Test func createsFolders() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "cc-paths-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }

        let paths = AppPaths(root: root)
        try paths.ensureExists()
        for dir in [paths.callTypes, paths.knowledge, paths.logs] {
            var isDir: ObjCBool = false
            #expect(FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir) && isDir.boolValue)
        }
        #expect(paths.database.lastPathComponent == "knowledge.sqlite")
    }
}
