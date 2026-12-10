import AudiobookCore
import Foundation
import Testing

@MainActor
struct LibraryStoreTests {
    @Test func copiedAudioAndProgressSurviveReopening() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let original = Data("sample audio bytes".utf8)
        try original.write(to: sandbox.source)
        let store = LibraryStore(directory: sandbox.library)
        await store.importBook(from: sandbox.source) { _ in 3600 }
        let imported = try #require(store.books.first)
        #expect(imported.title == "Sample")
        try store.saveProgress(for: imported.id, position: 125, duration: 3600)
        try FileManager.default.removeItem(at: sandbox.source)

        let relocatedLibrary = sandbox.directory.appendingPathComponent("NewContainer")
        try FileManager.default.moveItem(at: sandbox.library, to: relocatedLibrary)
        let reopened = LibraryStore(directory: relocatedLibrary)
        let restored = try #require(reopened.books.first)
        #expect(restored.id == imported.id)
        #expect(restored.position == 125)
        #expect(restored.duration == 3600)
        #expect(restored.lastPlayed != nil)
        #expect(try Data(contentsOf: reopened.audioURL(for: restored)) == original)
    }

    @Test func rejectedAudioIsRemovedAndOriginalIsPreserved() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let original = Data("not audio".utf8)
        try original.write(to: sandbox.source)
        let store = LibraryStore(directory: sandbox.library)
        await store.importBook(from: sandbox.source) { _ in throw RejectedAudio() }

        guard case .failed = store.importState else {
            Issue.record("Expected the rejected import to report a failure")
            return
        }
        #expect(store.books.isEmpty)
        let audioDirectory = sandbox.library.appendingPathComponent("Audio")
        #expect(try FileManager.default.contentsOfDirectory(atPath: audioDirectory.path).isEmpty)
        #expect(try Data(contentsOf: sandbox.source) == original)
        #expect(LibraryStore(directory: sandbox.library).books.isEmpty)
    }

    @Test func unreadableCatalogIsPreserved() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try FileManager.default.createDirectory(at: sandbox.library, withIntermediateDirectories: true)
        let catalog = sandbox.library.appendingPathComponent("library.json")
        let invalidData = Data("not a catalog".utf8)
        try invalidData.write(to: catalog)

        let store = LibraryStore(directory: sandbox.library)
        guard case .unavailable = store.catalog else {
            Issue.record("Expected an unavailable catalog")
            return
        }
        await store.importBook(from: sandbox.source) { _ in 100 }
        #expect(try Data(contentsOf: catalog) == invalidData)
    }

    private struct RejectedAudio: Error {}

    private struct Sandbox {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var library: URL { directory.appendingPathComponent("Library") }
        var source: URL { directory.appendingPathComponent("Sample.m4b") }

        init() throws {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        func cleanUp() {
            try? FileManager.default.removeItem(at: directory)
        }
    }
}
