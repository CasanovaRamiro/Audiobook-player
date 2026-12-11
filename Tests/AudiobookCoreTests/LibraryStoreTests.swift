import AudiobookCore
import Foundation
import Testing

@MainActor
struct LibraryStoreTests {
    @Test func interruptedFirstImportIsRemovedWhenCatalogIsAbsent() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let orphan = sandbox.audio.appendingPathComponent(UUID().uuidString + ".m4b")
        try FileManager.default.createDirectory(at: sandbox.audio, withIntermediateDirectories: true)
        try Data("partial import".utf8).write(to: orphan)

        let store = LibraryStore(directory: sandbox.library)

        guard case .ready(let books) = store.catalog else {
            Issue.record("Expected a ready catalog on first launch")
            return
        }
        #expect(books.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: orphan.path), "Interrupted first import is still on disk")
    }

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
        let relocatedAudio = relocatedLibrary.appendingPathComponent("Audio")
        let orphan = relocatedAudio.appendingPathComponent(UUID().uuidString + ".m4b")
        let unrelated = relocatedAudio.appendingPathComponent("Unrelated.m4b")
        try Data("partial import".utf8).write(to: orphan)
        try Data("unrelated audio".utf8).write(to: unrelated)

        let reopened = LibraryStore(directory: relocatedLibrary)
        let restored = try #require(reopened.books.first)
        #expect(restored.id == imported.id)
        #expect(restored.position == 125)
        #expect(restored.duration == 3600)
        #expect(restored.lastPlayed != nil)
        #expect(try Data(contentsOf: reopened.audioURL(for: restored)) == original)
        #expect(!FileManager.default.fileExists(atPath: orphan.path), "Interrupted import is still on disk")
        #expect(try Data(contentsOf: unrelated) == Data("unrelated audio".utf8))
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

    @Test func unreadableCatalogAndAudioArePreserved() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try FileManager.default.createDirectory(at: sandbox.audio, withIntermediateDirectories: true)
        let audioFiles = [
            sandbox.audio.appendingPathComponent(UUID().uuidString + ".m4b"): Data("first audiobook".utf8),
            sandbox.audio.appendingPathComponent(UUID().uuidString + ".m4b"): Data("second audiobook".utf8)
        ]
        for (url, data) in audioFiles {
            try data.write(to: url)
        }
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
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: sandbox.audio.path))
            == Set(audioFiles.keys.map(\.lastPathComponent)))
        for (url, data) in audioFiles {
            #expect(try Data(contentsOf: url) == data)
        }
    }

    @Test func renamedLegacyBookKeepsAudioAndProgressOnReopen() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        let book = try #require(store.books.first)
        let second = try #require(store.books.last)
        let audioURL = try store.audioURL(for: book)
        let originalAudio = Data("original audiobook bytes".utf8)
        try originalAudio.write(to: audioURL)

        let renamed = try store.renameBook(for: book.id, to: " \t\nEdited Title\n ")
        #expect(renamed.title == "Edited Title")
        #expect(renamed.id == book.id)
        #expect(renamed.audioFilePath == book.audioFilePath)
        #expect(renamed.duration == book.duration)
        #expect(renamed.position == book.position)
        #expect(renamed.lastPlayed == book.lastPlayed)
        #expect(store.books == [renamed, second])
        #expect(LibraryStore(directory: sandbox.library).books == [renamed, second])

        try store.saveProgress(for: book.id, position: 250, duration: 3600)
        let reopened = LibraryStore(directory: sandbox.library)
        let resumedBook = try #require(reopened.books.first)
        #expect(resumedBook.title == "Edited Title")
        #expect(resumedBook.position == 250)
        #expect(try reopened.audioURL(for: resumedBook) == audioURL)
        #expect(try Data(contentsOf: audioURL) == originalAudio)
    }

    @Test func twoBooksCanShareARenamedTitle() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        let book = try #require(store.books.first)

        _ = try store.renameBook(for: book.id, to: "Second")
        let reopened = LibraryStore(directory: sandbox.library)
        #expect(reopened.books.map(\.title) == ["Second", "Second"])
        #expect(reopened.books.map(\.id) == store.books.map(\.id))
    }

    @Test func invalidOrMissingRenameLeavesTheCatalogIntact() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        let existing = store.books
        let originalCatalog = try Data(contentsOf: sandbox.catalog)
        let book = try #require(existing.first)

        #expect(throws: (any Error).self) { try store.renameBook(for: book.id, to: " \t\n ") }
        #expect(throws: (any Error).self) { try store.renameBook(for: UUID(), to: "New Title") }
        #expect(store.books == existing)
        #expect(try Data(contentsOf: sandbox.catalog) == originalCatalog)
    }

    @Test func unsuccessfulRenameKeepsThePreviousTitle() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        let existing = store.books
        let book = try #require(existing.first)
        let files = FileManager.default
        let savedCatalog = sandbox.library.appendingPathComponent("saved-library.json")
        try files.moveItem(at: sandbox.catalog, to: savedCatalog)
        try files.createDirectory(at: sandbox.catalog, withIntermediateDirectories: false)

        #expect(throws: (any Error).self) { try store.renameBook(for: book.id, to: "New Title") }
        #expect(store.books == existing)
        try files.removeItem(at: sandbox.catalog)
        try files.moveItem(at: savedCatalog, to: sandbox.catalog)
        #expect(LibraryStore(directory: sandbox.library).books == existing)
    }

    private struct RejectedAudio: Error {}

    private struct Sandbox {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var library: URL { directory.appendingPathComponent("Library") }
        var audio: URL { library.appendingPathComponent("Audio") }
        var catalog: URL { library.appendingPathComponent("library.json") }
        var source: URL { directory.appendingPathComponent("Sample.m4b") }

        init() throws {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        func seedLegacyCatalog() throws {
            try FileManager.default.createDirectory(at: audio, withIntermediateDirectories: true)
            let json = """
            [
              {
                "id": "00000000-0000-4000-8000-000000000001",
                "title": "Original",
                "audioFilePath": "Audio/00000000-0000-4000-8000-000000000001.m4b",
                "duration": 3600,
                "position": 125,
                "lastPlayed": 500
              },
              {
                "id": "00000000-0000-4000-8000-000000000002",
                "title": "Second",
                "audioFilePath": "Audio/00000000-0000-4000-8000-000000000002.m4b",
                "position": 0
              }
            ]
            """
            try Data(json.utf8).write(to: catalog)
        }

        func cleanUp() {
            try? FileManager.default.removeItem(at: directory)
        }
    }
}
