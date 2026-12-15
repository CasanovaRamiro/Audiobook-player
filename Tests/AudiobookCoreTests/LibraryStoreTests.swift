import AudiobookCore
import Foundation
import Testing

@MainActor
struct LibraryStoreTests {
    @Test func backupRoundTripRestoresAudioAndProgressOnlyAfterValidation() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let media = Data("backup sample".utf8)
        try media.write(to: sandbox.source)
        let original = LibraryStore(directory: sandbox.library)
        await original.importBook(from: sandbox.source) { _ in 60 }
        let book = try #require(original.books.first)
        try original.saveProgress(for: book.id, position: 25, duration: 60)

        let backup = sandbox.directory.appendingPathComponent("Backup")
        try await original.exportBackup(to: backup)
        let targetURL = sandbox.directory.appendingPathComponent("Target")
        let target = LibraryStore(directory: targetURL)
        await target.importBook(from: sandbox.source) { _ in 120 }
        let other = try #require(target.books.first)
        var prepared = false
        let backedUpAudio = backup.appendingPathComponent(book.audioFilePath)
        try FileManager.default.removeItem(at: backedUpAudio)

        await #expect(throws: (any Error).self) {
            try await target.restoreBackup(from: backup) { prepared = true }
        }
        #expect(!prepared)
        #expect(target.books.first?.id == other.id)
        #expect(LibraryStore(directory: targetURL).books.first?.id == other.id)

        try media.write(to: backedUpAudio)
        try await target.restoreBackup(from: backup) { prepared = true }
        #expect(prepared)
        let reopened = LibraryStore(directory: targetURL)
        let restored = try #require(reopened.books.first)
        #expect(restored.id == book.id)
        #expect(restored.position == 25)
        #expect(try Data(contentsOf: reopened.audioURL(for: restored)) == media)
    }

    @Test func batchMovesAndFavoritesAreOrderedAndRejectStaleSelections() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        let first = try #require(store.books.first)
        let last = try #require(store.books.last)
        try store.createFolder(named: "Selected books")
        let folder = try #require(store.folders.first)

        #expect(throws: (any Error).self) {
            try store.moveBooks([first.id, UUID()], to: folder.id)
        }
        #expect(store.books.first?.folderID == nil)

        let selection = [last.id, first.id, last.id]
        #expect(throws: (any Error).self) {
            try store.setFavorites([last.id, UUID()], isFavorite: true)
        }
        #expect(!store.isFavorite(last.id))

        try store.moveBooks(selection, to: folder.id)
        try store.setFavorites(selection, isFavorite: true)
        let reopened = LibraryStore(directory: sandbox.library)
        guard case .ready(let catalog) = reopened.catalog else {
            Issue.record("Expected a ready catalog")
            return
        }
        #expect(catalog.items(in: folder.id) == [.book(last.id), .book(first.id)])
        #expect(catalog.favoriteBookIDs == [last.id, first.id])

        try reopened.moveBooks(selection, to: nil)
        try reopened.setFavorites(selection, isFavorite: false)
        #expect(reopened.books.allSatisfy { $0.folderID == nil })
        #expect(!reopened.isFavorite(first.id) && !reopened.isFavorite(last.id))
    }

    @Test func upNextKeepsItsOrderAcrossReopening() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        let ids = Array(store.books.map(\.id).reversed())
        try store.updateQueue(ids)
        #expect(throws: (any Error).self) { try store.updateQueue(ids + ids) }

        let reopened = LibraryStore(directory: sandbox.library)
        guard case .ready(let catalog) = reopened.catalog else {
            Issue.record("Expected to reopen the library")
            return
        }
        #expect(catalog.queuedBooks.map(\.id) == ids)
    }

    @Test func removingACollectionDoesNotRemoveItsBooks() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        let id = UUID()
        let book = try #require(store.books.first)
        try store.saveCollection(id: id, name: " Weekend ", bookIDs: [book.id])

        let reopened = LibraryStore(directory: sandbox.library)
        guard case .ready(let catalog) = reopened.catalog else {
            Issue.record("Expected to reopen the library")
            return
        }
        #expect(catalog.collections.first?.name == "Weekend")
        #expect(catalog.collections.first?.bookIDs == [book.id])
        try reopened.removeCollection(id)
        #expect(reopened.books.contains { $0.id == book.id })
    }

    @Test func playbackSpeedDefaultsToNormalAndPersistsPerBook() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        let first = try #require(store.books.first)
        #expect(first.playbackSpeed == .normal)
        try store.setPlaybackSpeed(.oneAndHalf, for: first.id)
        let reopened = LibraryStore(directory: sandbox.library)
        #expect(reopened.books.map(\.playbackSpeed) == [.oneAndHalf, .normal])
        try reopened.setPlaybackSpeed(.normal, for: first.id)
        #expect(LibraryStore(directory: sandbox.library).books.map(\.playbackSpeed) == [.normal, .normal])
    }

    @Test func bookmarksAndNotesReopenWithoutChangingProgress() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        let book = try #require(store.books.first)
        let bookmark = Book.Bookmark(position: 50)
        try store.saveBookmark(bookmark, for: book.id)
        let edited = Book.Bookmark(id: bookmark.id, position: 50, note: " Revisit this ")
        try store.saveBookmark(edited, for: book.id)

        let reopened = LibraryStore(directory: sandbox.library)
        #expect(reopened.books.first?.bookmarks == [edited])
        #expect(reopened.books.first?.bookmarks?.first?.note == "Revisit this")
        try reopened.removeBookmark(bookmark.id, for: book.id)
        #expect(reopened.books.first?.bookmarks == [])
        #expect(reopened.books.first?.position == book.position)
    }

    @Test func interruptedFirstImportIsRemovedWhenCatalogIsAbsent() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let orphan = sandbox.audio.appendingPathComponent(UUID().uuidString + ".m4b")
        try FileManager.default.createDirectory(at: sandbox.audio, withIntermediateDirectories: true)
        try Data("partial import".utf8).write(to: orphan)

        let store = LibraryStore(directory: sandbox.library)

        guard case .ready(let catalog) = store.catalog else {
            Issue.record("Expected a ready catalog on first launch")
            return
        }
        #expect(catalog.books.isEmpty)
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
        let pausedAt = Date(timeIntervalSince1970: 1_800_000_000)
        try store.saveProgress(for: imported.id, position: 125, duration: 3600, pausedAt: pausedAt)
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
        #expect(restored.pausedAt == pausedAt)
        #expect(restored.duration == 3600)
        #expect(restored.lastPlayed != nil)
        #expect(try Data(contentsOf: reopened.audioURL(for: restored)) == original)
        #expect(!FileManager.default.fileExists(atPath: orphan.path), "Interrupted import is still on disk")

        try reopened.saveProgress(for: restored.id, position: 115, duration: 3600)
        let resumed = try #require(LibraryStore(directory: relocatedLibrary).books.first)
        #expect(resumed.position == 115)
        #expect(resumed.pausedAt == nil)
        #expect(try Data(contentsOf: unrelated) == Data("unrelated audio".utf8))
    }

    @Test func listeningStatusDistinguishesLegacyEndPositionsFromNewSeeks() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let data = try Data(contentsOf: sandbox.catalog)
        var books = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        books[0]["position"] = 3600
        try JSONSerialization.data(withJSONObject: books).write(to: sandbox.catalog)

        let store = LibraryStore(directory: sandbox.library)
        let legacy = try #require(store.books.first)
        let untouched = try #require(store.books.last)
        #expect(legacy.listeningStatus == .finished)
        #expect(untouched.listeningStatus == .notStarted)

        try store.saveProgress(for: legacy.id, position: 0, duration: 3700)
        try store.saveProgress(for: untouched.id, position: 3600, duration: 3600, updateLastPlayed: false)
        let afterSeek = try #require(store.books.last)
        #expect(afterSeek.listeningStatus == .inProgress)
        #expect(afterSeek.lastPlayed == nil)
        guard case .ready(let sought) = store.catalog else {
            Issue.record("Expected the catalog to remain available after seeking")
            return
        }
        #expect(sought.continueListeningBook == nil)

        try store.saveProgress(for: untouched.id, position: 3600, duration: 3600, finishedPlayback: true)
        #expect(store.books.last?.listeningStatus == .finished)
        try store.setFinished(for: untouched.id, isFinished: false)

        guard case .ready(let reopened) = LibraryStore(directory: sandbox.library).catalog else {
            Issue.record("Expected the catalog to reopen")
            return
        }
        #expect(reopened.books.first?.listeningStatus == .finished)
        #expect(reopened.books.last?.listeningStatus == .inProgress)
        #expect(reopened.continueListeningBook?.id == untouched.id)
        #expect(reopened.continueListeningBook?.position == 3600)
        #expect(reopened.order == sought.order)
    }

    @Test func recentListeningHistorySurvivesReopeningForItsBook() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        let book = try #require(store.books.first)
        let other = try #require(store.books.last)
        #expect(book.listeningHistory == nil)

        let earlier = (0..<100).map { offset in
            Book.ListeningHistoryEntry(position: TimeInterval(offset), kind: .sessionStarted,
                                       timestamp: Date(timeIntervalSince1970: TimeInterval(offset)))
        }
        try store.saveProgress(for: book.id, position: 100, duration: 3600, historyEntries: earlier)
        let beforeJump = Book.ListeningHistoryEntry(position: 100, kind: .beforeJump)
        try store.saveProgress(for: book.id, position: 100, duration: 3600, historyEntries: [beforeJump])
        try store.saveProgress(for: book.id, position: 260, duration: 3600)

        let reopened = LibraryStore(directory: sandbox.library)
        let restored = try #require(reopened.books.first { $0.id == book.id })
        #expect(restored.position == 260)
        #expect(restored.listeningHistory == [beforeJump] + Array(earlier.dropFirst().reversed()))
        #expect(reopened.books.first { $0.id == other.id }?.listeningHistory == nil)
    }

    @Test func chapterMarkerEditsAndAnEmptyListSurviveReopening() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let audio = Data("sample audio bytes".utf8)
        try audio.write(to: sandbox.source)
        let store = LibraryStore(directory: sandbox.library)
        await store.importBook(from: sandbox.source) { _ in 3600 }
        let book = try #require(store.books.first)
        #expect(book.chapterMarkers == nil)
        try store.saveProgress(for: book.id, position: 125, duration: 3600)

        let first = Book.ChapterMarker(title: "Introduction", start: 0)
        let second = Book.ChapterMarker(title: "Chapter 1", start: 180.5)
        try store.saveChapterMarkers([second, first], for: book.id)
        #expect(store.books.first?.chapterMarkers == [first, second])

        let revised = Book.ChapterMarker(id: second.id, title: " Part One ", start: 179.25)
        try store.saveChapterMarkers([revised], for: book.id)

        let reopened = LibraryStore(directory: sandbox.library)
        let restored = try #require(reopened.books.first)
        let markers = try #require(restored.chapterMarkers)
        #expect(markers == [revised])
        #expect(markers.first?.title == "Part One")
        #expect(restored.position == 125)
        #expect(try Data(contentsOf: reopened.audioURL(for: restored)) == audio)

        try reopened.saveChapterMarkers([], for: book.id)
        #expect(LibraryStore(directory: sandbox.library).books.first?.chapterMarkers == [])
    }

    @Test func applyingChapterSuggestionsPreservesMarkersAndDraftsUntilExplicitReplacement() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try Data("sample audio bytes".utf8).write(to: sandbox.source)
        let store = LibraryStore(directory: sandbox.library)
        await store.importBook(from: sandbox.source) { _ in 3600 }
        let book = try #require(store.books.first)
        let embedded = Book.ChapterMarker(title: "Introduction", start: 0)
        let collision = ChapterSuggestion(timestamp: "0:00", title: "Replacement", source: "Source")
        let newChapter = ChapterSuggestion(timestamp: "1:00", title: "Chapter 1", source: "")
        let untimed = ChapterSuggestion(timestamp: "", title: "Chapter 2", source: "Source")

        try store.saveChapterDrafts([collision, newChapter, untimed], for: book.id)
        #expect(LibraryStore(directory: sandbox.library).books.first?.chapterMarkers == nil)

        try store.applyChapterSuggestions([collision, newChapter, untimed], confirmed: [collision, newChapter],
                                          replacing: false, embeddedMarkers: [embedded], playbackDuration: nil,
                                          for: book.id)
        let reopened = LibraryStore(directory: sandbox.library)
        let merged = try #require(reopened.books.first)
        #expect(merged.chapterMarkers?.first == embedded)
        #expect(merged.chapterMarkers?.map(\.start) == [0, 60])
        #expect(merged.chapterDrafts == [collision, untimed])

        #expect(throws: (any Error).self) {
            try reopened.applyChapterSuggestions([collision, untimed], confirmed: [],
                                                 replacing: true, embeddedMarkers: [embedded], playbackDuration: nil,
                                                 for: book.id)
        }
        #expect(LibraryStore(directory: sandbox.library).books.first == merged)

        try reopened.applyChapterSuggestions([collision, untimed], confirmed: [collision],
                                             replacing: true, embeddedMarkers: [embedded], playbackDuration: nil,
                                             for: book.id)
        let replaced = try #require(LibraryStore(directory: sandbox.library).books.first)
        #expect(replaced.chapterMarkers?.map(\.title) == ["Replacement"])
        #expect(replaced.chapterDrafts == [untimed])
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

    @Test(arguments: [
        "not a catalog",
        #"{"version":6,"books":[],"folders":[],"order":[],"favoriteBookIDs":["00000000-0000-4000-8000-000000000001"]}"#,
        #"{"version":5,"books":[],"folders":[]}"#,
        #"{"version":1,"books":[]}"#,
        """
        {"version":2,"books":[{
            "id":"00000000-0000-4000-8000-000000000001",
            "title":"Original",
            "audioFilePath":"Audio/00000000-0000-4000-8000-000000000001.m4b",
            "position":125,
            "folderID":"00000000-0000-4000-8000-000000000002"
        }],"folders":[]}
        """,
        """
        {"version":3,"books":[],"folders":[
            {"id":"00000000-0000-4000-8000-000000000001","name":"Fiction"},
            {"id":"00000000-0000-4000-8000-000000000001","name":"Nonfiction"}
        ]}
        """,
        """
        {"version":3,"books":[],"folders":[
            {"id":"00000000-0000-4000-8000-000000000001","name":"Author",
             "parentID":"00000000-0000-4000-8000-000000000002"}
        ]}
        """,
        """
        {"version":3,"books":[],"folders":[
            {"id":"00000000-0000-4000-8000-000000000001","name":"Author",
             "parentID":"00000000-0000-4000-8000-000000000002"},
            {"id":"00000000-0000-4000-8000-000000000002","name":"Series",
             "parentID":"00000000-0000-4000-8000-000000000001"}
        ]}
        """
    ])
    func unreadableCatalogAndAudioArePreserved(_ invalidJSON: String) async throws {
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
        let invalidData = Data(invalidJSON.utf8)
        try invalidData.write(to: catalog)

        let store = LibraryStore(directory: sandbox.library)
        guard case .unavailable = store.catalog else {
            Issue.record("Expected an unavailable catalog")
            return
        }
        await store.importBook(from: sandbox.source) { _ in 100 }
        #expect(throws: (any Error).self) { try store.createFolder(named: "Fiction") }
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

    @Test func metadataEditsPreserveCurrentCatalogState() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        let original = try #require(store.books.first)
        #expect(original.metadata == BookMetadata(title: original.title))
        let audioURL = try store.audioURL(for: original)
        let audio = Data("original audiobook bytes".utf8)
        try audio.write(to: audioURL)
        let markers = [Book.ChapterMarker(title: "Chapter One", start: 0)]
        try store.saveChapterMarkers(markers, for: original.id)
        try store.saveProgress(for: original.id, position: 246, duration: 3600)

        let draft = BookMetadata(title: " New Title ", author: " Author ", narrator: " Narrator ",
                                 series: " Series ", description: " First line.\nSecond line. ")
        let edited = try store.saveBookMetadata(draft, for: original.id)
        #expect(edited.metadata == BookMetadata(title: "New Title", author: "Author", narrator: "Narrator",
                                               series: "Series", description: "First line.\nSecond line."))
        #expect(edited.id == original.id)
        #expect(edited.position == 246)
        #expect(edited.chapterMarkers == markers)
        #expect(try store.audioURL(for: edited) == audioURL)
        #expect(try Data(contentsOf: audioURL) == audio)
        #expect(LibraryStore(directory: sandbox.library).books.first == edited)

        let renamed = try store.renameBook(for: original.id, to: original.title)
        #expect(renamed.author == edited.author)
        var cleared = renamed.metadata
        cleared.author = " \t"
        let updated = try store.saveBookMetadata(cleared, for: original.id)
        #expect(updated.author == nil)
        #expect(updated.narrator == edited.narrator)
        #expect(LibraryStore(directory: sandbox.library).books.first == updated)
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

    @Test func foldersMigrateLegacyCatalogWithBooksAndAudioIntact() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let originalCatalog = try Data(contentsOf: sandbox.catalog)
        let originalBooks = try JSONDecoder().decode([Book].self, from: originalCatalog)
        for book in originalBooks {
            let url = sandbox.library.appendingPathComponent(book.audioFilePath)
            try Data(book.id.uuidString.utf8).write(to: url)
        }

        let store = LibraryStore(directory: sandbox.library)
        #expect(store.books == originalBooks)
        #expect(store.books.allSatisfy { $0.folderID == nil })
        #expect(store.folders.isEmpty)
        #expect(try Data(contentsOf: sandbox.catalog) == originalCatalog)
        try store.createFolder(named: "Fiction")

        let reopened = LibraryStore(directory: sandbox.library)
        #expect(reopened.books == originalBooks)
        #expect(reopened.folders.map(\.name) == ["Fiction"])
        for book in reopened.books {
            let url = try reopened.audioURL(for: book)
            #expect(try Data(contentsOf: url) == Data(book.id.uuidString.utf8))
        }
    }

    @Test func folderNamesAndIDsSurviveReopeningAnEmptyLibrary() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let store = LibraryStore(directory: sandbox.library)
        try store.createFolder(named: " \t\nFiction\n ")
        try store.createFolder(named: "Nonfiction")

        let reopened = LibraryStore(directory: sandbox.library)
        #expect(reopened.books.isEmpty)
        #expect(reopened.folders.map(\.name) == ["Fiction", "Nonfiction"])
        #expect(Set(reopened.folders.map(\.id)).count == 2)
        #expect(reopened.folders == store.folders)
    }

    @Test func invalidFolderNamesLeaveSavedCatalogIntact() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let store = LibraryStore(directory: sandbox.library)
        try store.createFolder(named: "Fiction")
        let fiction = try #require(store.folders.first)
        try store.createFolder(named: "Nonfiction")
        let nonfiction = try #require(store.folders.last)
        try store.createFolder(named: " \t\nAuthor \n", in: fiction.id)
        try store.createFolder(named: "Author", in: nonfiction.id)
        let originalFolders = store.folders
        let originalCatalog = try Data(contentsOf: sandbox.catalog)
        #expect(originalFolders.map(\.name) == ["Fiction", "Nonfiction", "Author", "Author"])

        #expect(throws: (any Error).self) { try store.createFolder(named: " \t\n ", in: fiction.id) }
        #expect(throws: (any Error).self) { try store.createFolder(named: "  fIcTiOn\n") }
        #expect(throws: (any Error).self) { try store.createFolder(named: "  aUtHoR\n", in: fiction.id) }
        #expect(throws: (any Error).self) { try store.createFolder(named: "Author", in: UUID()) }
        #expect(store.folders == originalFolders)
        #expect(try Data(contentsOf: sandbox.catalog) == originalCatalog)
    }

    @Test func unsuccessfulFolderSaveKeepsThePreviousCatalog() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        try store.createFolder(named: "Fiction")
        let fiction = try #require(store.folders.first)
        let originalFolders = store.folders
        let originalBooks = store.books
        let originalCatalog = try Data(contentsOf: sandbox.catalog)
        let savedCatalog = sandbox.library.appendingPathComponent("saved-library.json")
        let files = FileManager.default
        try files.moveItem(at: sandbox.catalog, to: savedCatalog)
        try files.createDirectory(at: sandbox.catalog, withIntermediateDirectories: false)

        #expect(throws: (any Error).self) { try store.createFolder(named: "Author", in: fiction.id) }
        #expect(store.folders == originalFolders)
        #expect(store.books == originalBooks)
        #expect(try Data(contentsOf: savedCatalog) == originalCatalog)
        try files.removeItem(at: sandbox.catalog)
        try files.moveItem(at: savedCatalog, to: sandbox.catalog)
        let reopened = LibraryStore(directory: sandbox.library)
        #expect(reopened.folders == originalFolders)
        #expect(reopened.books == originalBooks)
    }

    @Test func renamedFoldersKeepHierarchyBooksAndAudioAcrossReopening() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        try store.createFolder(named: "Fiction")
        let fiction = try #require(store.folders.last)
        try store.createFolder(named: "Author", in: fiction.id)
        let author = try #require(store.folders.last)
        try store.createFolder(named: "Series", in: author.id)
        let series = try #require(store.folders.last)

        let first = try #require(store.books.first)
        let second = try #require(store.books.last)
        try store.moveBook(for: first.id, to: series.id)
        try store.moveBook(for: second.id, to: fiction.id)
        let originalBooks = store.books
        for book in originalBooks {
            try Data(book.id.uuidString.utf8).write(to: store.audioURL(for: book))
        }

        try store.renameFolder(for: fiction.id, to: " \t\nNovels\n ")
        let reopened = LibraryStore(directory: sandbox.library)
        try reopened.renameFolder(for: author.id, to: "Authors")
        let restored = LibraryStore(directory: sandbox.library)
        #expect(restored.folders.map(\.name) == ["Novels", "Authors", "Series"])
        #expect(restored.folders.map(\.id) == [fiction.id, author.id, series.id])
        #expect(restored.folders.map(\.parentID) == [nil, fiction.id, author.id])
        #expect(restored.books == originalBooks)
        for book in restored.books {
            #expect(try Data(contentsOf: restored.audioURL(for: book)) == Data(book.id.uuidString.utf8))
        }
    }

    @Test func folderRenamesUseSiblingNameRules() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let store = LibraryStore(directory: sandbox.library)
        try store.createFolder(named: "Fiction")
        let fiction = try #require(store.folders.last)
        try store.createFolder(named: "Nonfiction")
        let nonfiction = try #require(store.folders.last)
        try store.createFolder(named: "Author", in: fiction.id)
        let author = try #require(store.folders.last)
        try store.createFolder(named: "Series", in: fiction.id)
        try store.createFolder(named: "History", in: nonfiction.id)

        let originalFolders = store.folders
        let originalCatalog = try Data(contentsOf: sandbox.catalog)
        #expect(throws: (any Error).self) { try store.renameFolder(for: fiction.id, to: " \t\n ") }
        #expect(throws: (any Error).self) { try store.renameFolder(for: UUID(), to: "Novels") }
        #expect(throws: (any Error).self) { try store.renameFolder(for: fiction.id, to: " nonfiction\n") }
        #expect(throws: (any Error).self) { try store.renameFolder(for: author.id, to: " sErIeS\n") }
        #expect(store.folders == originalFolders)
        #expect(try Data(contentsOf: sandbox.catalog) == originalCatalog)

        try store.renameFolder(for: author.id, to: "Author")
        #expect(store.folders == originalFolders)
        try store.renameFolder(for: fiction.id, to: "FICTION")
        try store.renameFolder(for: author.id, to: "History")
        let reopened = LibraryStore(directory: sandbox.library)
        #expect(reopened.folders.map(\.name) == ["FICTION", "Nonfiction", "History", "Series", "History"])
    }

    @Test func unsuccessfulFolderRenameKeepsThePreviousName() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let store = LibraryStore(directory: sandbox.library)
        try store.createFolder(named: "Fiction")
        let folder = try #require(store.folders.first)
        let originalCatalog = try Data(contentsOf: sandbox.catalog)
        let savedCatalog = sandbox.library.appendingPathComponent("saved-library.json")
        let files = FileManager.default
        try files.moveItem(at: sandbox.catalog, to: savedCatalog)
        try files.createDirectory(at: sandbox.catalog, withIntermediateDirectories: false)

        #expect(throws: (any Error).self) { try store.renameFolder(for: folder.id, to: "Novels") }
        #expect(store.folders == [folder])
        #expect(try Data(contentsOf: savedCatalog) == originalCatalog)
        try files.removeItem(at: sandbox.catalog)
        try files.moveItem(at: savedCatalog, to: sandbox.catalog)
        #expect(LibraryStore(directory: sandbox.library).folders == [folder])
    }

    @Test func movesFromAVersionOneCatalogSurviveReopening() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let oldBooks = try String(contentsOf: sandbox.catalog, encoding: .utf8)
        let fictionID = UUID()
        let nonfictionID = UUID()
        let oldCatalog = Data("""
        {"version":1,"books":\(oldBooks),"folders":[
            {"id":"\(fictionID.uuidString)","name":"Fiction"},
            {"id":"\(nonfictionID.uuidString)","name":"Nonfiction"}
        ]}
        """.utf8)
        try oldCatalog.write(to: sandbox.catalog)
        var store = LibraryStore(directory: sandbox.library)
        let original = try #require(store.books.first)
        let otherBook = try #require(store.books.last)
        let folders = store.folders
        let audioURL = try store.audioURL(for: original)
        let audio = Data("original audiobook bytes".utf8)
        try audio.write(to: audioURL)
        #expect(folders.map(\.id) == [fictionID, nonfictionID])
        #expect(folders.allSatisfy { $0.parentID == nil })
        #expect(store.books.allSatisfy { $0.folderID == nil })
        #expect(try Data(contentsOf: sandbox.catalog) == oldCatalog)

        let destinations: [UUID?] = [fictionID, nonfictionID, nil]
        for destination in destinations {
            try store.moveBook(for: original.id, to: destination)
            #expect(store.books.first?.folderID == destination)
            #expect(try FileManager.default.contentsOfDirectory(atPath: sandbox.audio.path) == [audioURL.lastPathComponent])

            store = LibraryStore(directory: sandbox.library)
            let moved = try #require(store.books.first)
            #expect(moved.folderID == destination)
            #expect(moved.id == original.id)
            #expect(moved.title == original.title)
            #expect(moved.audioFilePath == original.audioFilePath)
            #expect(moved.position == original.position)
            #expect(moved.duration == original.duration)
            #expect(moved.lastPlayed == original.lastPlayed)
            #expect(try Data(contentsOf: store.audioURL(for: moved)) == audio)
            #expect(store.books == [moved, otherBook])
            #expect(store.folders == folders)
        }
        let savedCatalog = try Data(contentsOf: sandbox.catalog)
        let json = try #require(JSONSerialization.jsonObject(with: savedCatalog) as? [String: Any])
        #expect(json["version"] as? Int == 6)
    }

    @Test func versionTwoCatalogRetainsMembershipAndProgressThroughNestedMoves() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let fictionID = UUID()
        let savedBooks = try Data(contentsOf: sandbox.catalog)
        var books = try #require(JSONSerialization.jsonObject(with: savedBooks) as? [[String: Any]])
        books[0]["folderID"] = fictionID.uuidString
        let oldCatalog = try JSONSerialization.data(withJSONObject: [
            "version": 2,
            "books": books,
            "folders": [["id": fictionID.uuidString, "name": "Fiction"]]
        ])
        try oldCatalog.write(to: sandbox.catalog)

        var store = LibraryStore(directory: sandbox.library)
        let fiction = try #require(store.folders.first)
        let book = try #require(store.books.first)
        let audio = Data("original audiobook bytes".utf8)
        try audio.write(to: store.audioURL(for: book))
        #expect(fiction.id == fictionID)
        #expect(fiction.parentID == nil)
        #expect(book.folderID == fictionID)
        #expect(book.position == 125)
        #expect(try Data(contentsOf: sandbox.catalog) == oldCatalog)

        try store.createFolder(named: "Author", in: fiction.id)
        let author = try #require(store.folders.last)
        try store.createFolder(named: "Series", in: author.id)
        let series = try #require(store.folders.last)
        let folders = store.folders
        #expect(folders.map(\.parentID) == [nil, fiction.id, author.id])

        let destinations: [UUID?] = [series.id, author.id, nil]
        for destination in destinations {
            try store.moveBook(for: book.id, to: destination)
            store = LibraryStore(directory: sandbox.library)
            let restored = try #require(store.books.first)
            #expect(store.folders == folders)
            #expect(restored.folderID == destination)
            #expect(restored.id == book.id)
            #expect(restored.title == book.title)
            #expect(restored.audioFilePath == book.audioFilePath)
            #expect(restored.position == book.position)
            #expect(restored.duration == book.duration)
            #expect(restored.lastPlayed == book.lastPlayed)
            #expect(try Data(contentsOf: store.audioURL(for: restored)) == audio)
        }
    }

    @Test func missingBookOrDestinationLeavesTheCatalogIntact() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        try store.createFolder(named: "Fiction")
        let book = try #require(store.books.first)
        let folder = try #require(store.folders.first)
        try store.moveBook(for: book.id, to: folder.id)
        let originalBooks = store.books
        let originalCatalog = try Data(contentsOf: sandbox.catalog)

        #expect(throws: (any Error).self) { try store.moveBook(for: book.id, to: UUID()) }
        #expect(throws: (any Error).self) { try store.moveBook(for: UUID(), to: folder.id) }
        #expect(store.books == originalBooks)
        #expect(try Data(contentsOf: sandbox.catalog) == originalCatalog)
    }

    @Test func unsuccessfulMoveKeepsThePreviousFolder() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        try store.createFolder(named: "Fiction")
        let book = try #require(store.books.first)
        let folder = try #require(store.folders.first)
        try store.moveBook(for: book.id, to: folder.id)
        let originalBooks = store.books
        let files = FileManager.default
        let savedCatalog = sandbox.library.appendingPathComponent("saved-library.json")
        try files.moveItem(at: sandbox.catalog, to: savedCatalog)
        try files.createDirectory(at: sandbox.catalog, withIntermediateDirectories: false)

        #expect(throws: (any Error).self) { try store.moveBook(for: book.id, to: nil) }
        #expect(store.books == originalBooks)
        try files.removeItem(at: sandbox.catalog)
        try files.moveItem(at: savedCatalog, to: sandbox.catalog)
        #expect(LibraryStore(directory: sandbox.library).books == originalBooks)
    }

    @Test func bookWritesKeepFoldersAndMovesMadeDuringImport() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        try Data("sample audio bytes".utf8).write(to: sandbox.source)
        let store = LibraryStore(directory: sandbox.library)
        try store.createFolder(named: "Fiction")
        let fiction = try #require(store.folders.first)
        let book = try #require(store.books.first)

        await store.importBook(from: sandbox.source) { _ in
            try await MainActor.run {
                try store.createFolder(named: "Author", in: fiction.id)
                let author = try #require(store.folders.last)
                try store.moveBook(for: book.id, to: author.id)
            }
            return 3600
        }
        let author = try #require(store.folders.last)
        #expect(store.books.first?.folderID == author.id)
        _ = try store.renameBook(for: book.id, to: "Edited Title")
        try store.saveProgress(for: book.id, position: 250, duration: 3600)

        let reopened = LibraryStore(directory: sandbox.library)
        #expect(reopened.folders.map(\.name) == ["Fiction", "Author"])
        #expect(reopened.folders.map(\.parentID) == [nil, fiction.id])
        #expect(reopened.folders == store.folders)
        #expect(reopened.books.map(\.title) == ["Edited Title", "Second", "Sample"])
        #expect(reopened.books.map(\.folderID) == [author.id, nil, nil])
        #expect(reopened.books.first?.position == 250)
    }

    @Test func groupedChaptersPreserveOrderProgressFoldersAndAudio() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let originalBooksJSON = try String(contentsOf: sandbox.catalog, encoding: .utf8)
        let folderID = UUID()
        let oldCatalog = Data("""
        {"version":3,"books":\(originalBooksJSON),"folders":[{"id":"\(folderID)","name":"Fiction"}]}
        """.utf8)
        try oldCatalog.write(to: sandbox.catalog)

        let store = LibraryStore(directory: sandbox.library)
        let originalBooks = store.books
        let originalBook = try #require(originalBooks.first)
        let originalAudio = Data("legacy M4B".utf8)
        try originalAudio.write(to: store.audioURL(for: originalBook))
        #expect(originalBook.position == 125)
        #expect(originalBook.chapters == nil)
        #expect(try Data(contentsOf: sandbox.catalog) == oldCatalog)

        let names = ["Chapter 10.MP3", "Chapter 2.mp3", "Epilogue.mp3"]
        let sources = names.map { sandbox.directory.appendingPathComponent($0) }
        let durations = [30, 40, 50]
        let audio = durations.map { Data(repeating: 42, count: $0) }
        for (source, bytes) in zip(sources, audio) { try bytes.write(to: source) }

        await store.importChapterBook(from: sources, title: "  Novel\n") { url in
            let length = try Data(contentsOf: url).count
            if length == 30 {
                try await store.renameFolder(for: folderID, to: "Novels")
            }
            return Double(length)
        }
        #expect(store.folders.map(\.name) == ["Novels"])
        #expect(store.books.count == originalBooks.count + 1)
        let book = try #require(store.books.last)
        #expect(book.title == "Novel")
        #expect(book.folderID == nil)
        #expect(book.duration == 120)
        let chapters = try #require(book.chapters)
        #expect(chapters.map(\.title) == ["Chapter 10", "Chapter 2", "Epilogue"])
        #expect(chapters.map(\.duration) == durations.map(Double.init))
        #expect(Set(chapters.map(\.audioFilePath)).count == 3)
        #expect(book.audioFilePath == chapters.first?.audioFilePath)

        try store.createFolder(named: "Subfolder", in: folderID)
        let subfolder = try #require(store.folders.last)
        try store.moveBook(for: book.id, to: folderID)
        try store.reorderItems([.book(book.id), .folder(subfolder.id)], in: folderID)
        let renamed = try store.renameBook(for: book.id, to: "Edited Novel")
        try store.saveProgress(for: book.id, position: 45, duration: 120)
        for source in sources { try FileManager.default.removeItem(at: source) }
        let orphan = sandbox.audio.appendingPathComponent(UUID().uuidString + ".mp3")
        try Data("interrupted chapter copy".utf8).write(to: orphan)

        let reopened = LibraryStore(directory: sandbox.library)
        #expect(Array(reopened.books.dropLast()) == originalBooks)
        #expect(try Data(contentsOf: reopened.audioURL(for: originalBook)) == originalAudio)
        #expect(reopened.folders == store.folders)
        let restored = try #require(reopened.books.last)
        #expect(restored == store.books.last)
        #expect(restored.id == renamed.id)
        #expect(restored.title == "Edited Novel")
        #expect(restored.folderID == folderID)
        #expect(restored.position == 45)
        #expect(restored.chapters == chapters)
        #expect(try reopened.audioURLs(for: restored).map { try Data(contentsOf: $0) } == audio)
        #expect(!FileManager.default.fileExists(atPath: orphan.path))

        let positions: [(requested: Double, index: Int, local: Double)] = [
            (-15, 0, 0), (29, 0, 29), (30, 1, 0), (restored.position, 1, 15),
            (65 + PlaybackTime.skipInterval, 2, 10), (120 + PlaybackTime.skipInterval, 2, 50),
        ]
        for (requested, index, local) in positions {
            let chapter = try #require(restored.chapter(at: requested))
            #expect(chapter.index == index)
            #expect(chapter.position == local)
        }
    }

    @Test(arguments: [false, true])
    func incompleteChapterImportRemovesEveryCopy(_ cancelled: Bool) async throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let originalCatalog = try Data(contentsOf: sandbox.catalog)
        let store = LibraryStore(directory: sandbox.library)
        let originalBooks = store.books
        let sources = ["Chapter 1.mp3", "Chapter 2.mp3"].map { sandbox.directory.appendingPathComponent($0) }
        try Data("valid".utf8).write(to: sources[0])
        try Data("rejected".utf8).write(to: sources[1])

        await store.importChapterBook(from: sources, title: "Novel") { url in
            if try Data(contentsOf: url) == Data("rejected".utf8) {
                if cancelled { throw CancellationError() }
                throw RejectedAudio()
            }
            return 60
        }
        switch store.importState {
        case .idle: #expect(cancelled)
        case .failed: #expect(!cancelled)
        case .importing: Issue.record("The import did not finish")
        }
        #expect(store.books == originalBooks)
        #expect(try Data(contentsOf: sandbox.catalog) == originalCatalog)
        #expect(try FileManager.default.contentsOfDirectory(atPath: sandbox.audio.path).isEmpty)
        #expect(try Data(contentsOf: sources[0]) == Data("valid".utf8))
        #expect(try Data(contentsOf: sources[1]) == Data("rejected".utf8))
    }

    @Test func legacyOrderMigratesAndMixedLocationsSurviveReopening() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let booksJSON = try String(contentsOf: sandbox.catalog, encoding: .utf8)
        let parent = UUID()
        let child = UUID()
        let nested = UUID()
        let legacy = Data("""
        {"version":4,"books":\(booksJSON),"folders":[
            {"id":"\(parent)","name":"Parent"},
            {"id":"\(child)","name":"Child","parentID":"\(parent)"},
            {"id":"\(nested)","name":"Nested","parentID":"\(child)"}
        ]}
        """.utf8)
        try legacy.write(to: sandbox.catalog)
        let store = LibraryStore(directory: sandbox.library)
        let first = try #require(store.books.first)
        let second = try #require(store.books.last)
        let catalog = try #require({ () -> LibraryCatalog? in
            guard case .ready(let catalog) = store.catalog else { return nil }
            return catalog
        }())
        #expect(catalog.items(in: nil) == [.folder(parent), .book(first.id), .book(second.id)])
        #expect(catalog.items(in: parent) == [.folder(child)])
        #expect(try Data(contentsOf: sandbox.catalog) == legacy)

        try store.reorderItems([.book(second.id), .folder(parent), .book(first.id)], in: nil)
        #expect(store.books == [first, second])
        try store.moveBook(for: first.id, to: parent)
        try store.reorderItems([.book(first.id), .folder(child)], in: parent)
        try store.moveBook(for: second.id, to: child)
        try store.reorderItems([.book(second.id), .folder(nested)], in: child)
        _ = try store.renameBook(for: first.id, to: "Renamed")
        try store.renameFolder(for: child, to: "Renamed folder")
        try store.saveProgress(for: second.id, position: 60, duration: 120)
        try store.createFolder(named: "Appended", in: parent)
        let appended = try #require(store.folders.last)

        let reopened = LibraryStore(directory: sandbox.library)
        guard case .ready(let saved) = reopened.catalog else {
            Issue.record("Expected the ordered catalog to reopen")
            return
        }
        #expect(saved.items(in: nil) == [.folder(parent)])
        #expect(saved.items(in: parent) == [.book(first.id), .folder(child), .folder(appended.id)])
        #expect(saved.items(in: child) == [.book(second.id), .folder(nested)])
        #expect(reopened.books == store.books)
        #expect(reopened.folders == store.folders)
        #expect(reopened.books.first?.audioFilePath == first.audioFilePath)
        #expect(reopened.books.first?.position == first.position)
    }

    @Test func invalidAndFailedReordersPreservePreviousCatalog() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        try store.createFolder(named: "Folder")
        let folder = try #require(store.folders.first)
        let first = try #require(store.books.first)
        let second = try #require(store.books.last)
        let original = try Data(contentsOf: sandbox.catalog)
        let expected: [LibraryItemID] = [.book(first.id), .book(second.id), .folder(folder.id)]
        #expect(throws: (any Error).self) {
            try store.reorderItems([.book(first.id), .book(first.id), .folder(folder.id)], in: nil)
        }
        #expect(throws: (any Error).self) {
            try store.reorderItems([.book(first.id)], in: folder.id)
        }
        #expect(throws: (any Error).self) {
            try store.reorderItems([.book(first.id), .book(second.id)], in: nil)
        }
        #expect(try Data(contentsOf: sandbox.catalog) == original)

        let backup = sandbox.library.appendingPathComponent("saved.json")
        try FileManager.default.moveItem(at: sandbox.catalog, to: backup)
        try FileManager.default.createDirectory(at: sandbox.catalog, withIntermediateDirectories: false)
        #expect(throws: (any Error).self) {
            try store.reorderItems(Array(expected.reversed()), in: nil)
        }
        guard case .ready(let current) = store.catalog else {
            Issue.record("Failed reorder made the catalog unavailable")
            return
        }
        #expect(current.items(in: nil) == expected)
        #expect(try Data(contentsOf: backup) == original)
        try FileManager.default.removeItem(at: sandbox.catalog)
        try FileManager.default.moveItem(at: backup, to: sandbox.catalog)
        guard case .ready(let restored) = LibraryStore(directory: sandbox.library).catalog else {
            Issue.record("Expected the previous durable order to reopen")
            return
        }
        #expect(restored.items(in: nil) == expected)
    }

    @Test func favoritesPreserveVersionFiveOrderAndUseTheCurrentBook() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let booksData = try Data(contentsOf: sandbox.catalog)
        var books = try #require(JSONSerialization.jsonObject(with: booksData) as? [[String: Any]])
        let nestedID = try #require((books[0]["id"] as? String).flatMap(UUID.init(uuidString:)))
        let rootID = try #require((books[1]["id"] as? String).flatMap(UUID.init(uuidString:)))
        let parentID = UUID()
        let childID = UUID()
        books[0]["folderID"] = childID.uuidString
        let rootOrder: [LibraryItemID] = [.book(rootID), .folder(parentID)]
        let order = rootOrder + [.book(nestedID), .folder(childID)]
        let versionFive = try JSONSerialization.data(withJSONObject: [
            "version": 5,
            "books": books,
            "folders": [
                ["id": parentID.uuidString, "name": "Parent"],
                ["id": childID.uuidString, "name": "Child", "parentID": parentID.uuidString]
            ],
            "order": try JSONSerialization.jsonObject(with: JSONEncoder().encode(order))
        ])
        try versionFive.write(to: sandbox.catalog)

        let store = LibraryStore(directory: sandbox.library)
        guard case .ready(let initial) = store.catalog else {
            Issue.record("Expected version five to reopen")
            return
        }
        #expect(initial.favoriteBooks.isEmpty)
        #expect(initial.items(in: nil) == rootOrder)
        #expect(try Data(contentsOf: sandbox.catalog) == versionFive)
        let nested = try #require(store.books.first)
        let audio = Data("nested audiobook".utf8)
        try audio.write(to: store.audioURL(for: nested))

        try store.setFavorite(for: nestedID, isFavorite: true)
        try store.setFavorite(for: rootID, isFavorite: true)
        try store.setFavorite(for: nestedID, isFavorite: true)
        guard case .ready(let appended) = store.catalog else {
            Issue.record("Expected both favorites to be available")
            return
        }
        #expect(appended.favoriteBooks.map(\.id) == [nestedID, rootID])
        try store.reorderFavorites([rootID, nestedID])
        #expect(store.books == initial.books)
        _ = try store.renameBook(for: nestedID, to: "Renamed")
        try store.saveProgress(for: nestedID, position: 300, duration: 3600)

        let reopened = LibraryStore(directory: sandbox.library)
        guard case .ready(let saved) = reopened.catalog else {
            Issue.record("Expected favorites to reopen")
            return
        }
        #expect(reopened.isFavorite(nestedID))
        #expect(saved.favoriteBooks.map(\.id) == [rootID, nestedID])
        let shortcut = try #require(saved.favoriteBooks.last)
        #expect(shortcut == reopened.books.first)
        #expect(shortcut.title == "Renamed")
        #expect(shortcut.position == 300)
        #expect(try Data(contentsOf: reopened.audioURL(for: shortcut)) == audio)
        #expect(saved.items(in: nil) == rootOrder)
        #expect(saved.items(in: childID) == [.book(nestedID)])

        try reopened.setFavorite(for: nestedID, isFavorite: false)
        try reopened.setFavorite(for: nestedID, isFavorite: false)
        let afterRemoval = LibraryStore(directory: sandbox.library)
        guard case .ready(let remaining) = afterRemoval.catalog else {
            Issue.record("Expected the library to reopen after unfavoriting")
            return
        }
        #expect(!afterRemoval.isFavorite(nestedID))
        #expect(remaining.favoriteBooks.map(\.id) == [rootID])
        #expect(remaining.books == saved.books)
        #expect(remaining.order == order)
    }

    @Test func invalidAndFailedFavoriteChangesPreservePreviousFavorites() throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        try sandbox.seedLegacyCatalog()
        let store = LibraryStore(directory: sandbox.library)
        let ids = store.books.map(\.id)
        let first = try #require(ids.first)
        let unknown = UUID()
        for id in ids {
            try store.setFavorite(for: id, isFavorite: true)
        }
        let saved = try Data(contentsOf: sandbox.catalog)
        #expect(throws: (any Error).self) { try store.setFavorite(for: unknown, isFavorite: true) }
        for invalid in [[first], [first, first], [first, unknown]] {
            #expect(throws: (any Error).self) { try store.reorderFavorites(invalid) }
        }
        #expect(try Data(contentsOf: sandbox.catalog) == saved)

        let backup = sandbox.library.appendingPathComponent("saved.json")
        try FileManager.default.moveItem(at: sandbox.catalog, to: backup)
        try FileManager.default.createDirectory(at: sandbox.catalog, withIntermediateDirectories: false)
        #expect(throws: (any Error).self) { try store.setFavorite(for: first, isFavorite: false) }
        #expect(throws: (any Error).self) { try store.reorderFavorites(Array(ids.reversed())) }
        guard case .ready(let current) = store.catalog else {
            Issue.record("Expected failed saves to leave favorites available")
            return
        }
        #expect(current.favoriteBookIDs == ids)
        #expect(try Data(contentsOf: backup) == saved)

        try FileManager.default.removeItem(at: sandbox.catalog)
        try FileManager.default.moveItem(at: backup, to: sandbox.catalog)
        guard case .ready(let restored) = LibraryStore(directory: sandbox.library).catalog else {
            Issue.record("Expected the previously saved favorites to reopen")
            return
        }
        #expect(restored.favoriteBookIDs == ids)
    }

    @Test func addingFirstChapterPreservesPlayedAudioHistoryAndLibraryPlacement() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let (store, source, destination) = try await makeAddToBookLibrary(in: sandbox)
        try store.createFolder(named: "Fiction")
        let folder = try #require(store.folders.first)
        try store.moveBook(for: destination.id, to: folder.id)
        let pause = Date(timeIntervalSince1970: 1_800_000_000)
        let beginning = Book.ListeningHistoryEntry(position: 0, kind: .sessionStarted)
        let boundary = Book.ListeningHistoryEntry(position: 30, kind: .beforeJump)
        let later = Book.ListeningHistoryEntry(position: 40, kind: .sessionStopped)
        try store.saveProgress(for: destination.id, position: 0, duration: 70, pausedAt: pause,
                               historyEntries: [beginning, boundary, later])
        try store.saveProgress(for: source.id, position: 12, duration: 18)
        try store.setFavorite(for: source.id, isFavorite: true)
        try store.setFavorite(for: destination.id, isFavorite: true)

        let sourceURL = try store.audioURL(for: source)
        let oldDestinationURLs = try store.audioURLs(for: destination)
        let catalogBeforeReview = try Data(contentsOf: sandbox.catalog)
        let middle = try store.reviewAddToBook(sourceID: source.id, destinationID: destination.id,
                                              insertionIndex: 1, chapterDuration: 18)
        #expect(middle.updatedDestination.listeningHistory?.map(\.position) == [58, 48, 0])
        let review = try store.reviewAddToBook(sourceID: source.id, destinationID: destination.id,
                                              insertionIndex: 0, chapterDuration: 18)
        guard case .standalone(let reviewedSource) = review.source else {
            Issue.record("Expected the review to carry the standalone MP3")
            return
        }
        #expect(reviewedSource.position == 12)
        #expect(review.destination.position == 0)
        #expect(review.updatedDestination.position == 18)
        #expect(review.updatedDestination.chapters?.map(\.title) == ["Standalone", "First", "Second"])
        #expect(try Data(contentsOf: sandbox.catalog) == catalogBeforeReview)
        let added = try store.addToBook(review)

        let reopened = LibraryStore(directory: sandbox.library)
        guard case .ready(let catalog) = reopened.catalog else {
            Issue.record("Expected the updated catalog to reopen")
            return
        }
        #expect(catalog.books == [added])
        #expect(added.id == destination.id)
        #expect(added.folderID == folder.id)
        #expect(catalog.items(in: nil) == [.folder(folder.id)])
        #expect(catalog.items(in: folder.id) == [.book(destination.id)])
        #expect(catalog.favoriteBookIDs == [destination.id])
        #expect(added.duration == 88)
        #expect(added.lastPlayed == review.destination.lastPlayed)
        #expect(added.pausedAt == pause)
        #expect(added.chapter(at: added.position)?.index == 1)
        #expect(added.chapter(at: added.position)?.position == 0)
        #expect(added.listeningHistory?.map(\.id) == [later.id, boundary.id, beginning.id])
        #expect(added.listeningHistory?.map(\.position) == [58, 48, 18])
        #expect(try reopened.audioURL(for: added) == sourceURL)
        #expect(try reopened.audioURLs(for: added) == [sourceURL] + oldDestinationURLs)
        #expect(try Data(contentsOf: sourceURL) == Data("Standalone".utf8))
    }

    @Test func neverPlayedDestinationUsesStandalonePositionWithinInsertedChapter() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let (store, source, destination) = try await makeAddToBookLibrary(in: sandbox)
        try store.saveProgress(for: destination.id, position: 55, duration: 70, updateLastPlayed: false)

        let start = try store.reviewAddToBook(sourceID: source.id, destinationID: destination.id,
                                             insertionIndex: 1, chapterDuration: 18)
        #expect(start.updatedDestination.position == 30)

        let pause = Date(timeIntervalSince1970: 1_800_000_000)
        try store.saveProgress(for: source.id, position: 12, duration: 18, pausedAt: pause)
        let storeSource = try #require(store.books.first { $0.id == source.id })
        let review = try store.reviewAddToBook(sourceID: source.id, destinationID: destination.id,
                                              insertionIndex: 1, chapterDuration: 18)
        #expect(review.destination.position == 55)
        #expect(review.updatedDestination.chapters?.map(\.title) == ["First", "Standalone", "Second"])
        let added = try store.addToBook(review)
        #expect(added.position == 42)
        #expect(added.lastPlayed == storeSource.lastPlayed)
        #expect(added.pausedAt == pause)
        #expect(added.chapter(at: added.position)?.index == 1)
        #expect(added.chapter(at: added.position)?.position == 12)
        guard case .ready(let catalog) = LibraryStore(directory: sandbox.library).catalog else {
            Issue.record("Expected the updated catalog to reopen")
            return
        }
        #expect(catalog.continueListeningBook == added)
    }

    @Test func appendingRejectsStaleReviewMissingAudioAndFailedCatalogWrites() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let (store, source, destination) = try await makeAddToBookLibrary(in: sandbox)
        let stale = try store.reviewAddToBook(sourceID: source.id, destinationID: destination.id,
                                             insertionIndex: 2, chapterDuration: 18)
        try store.saveProgress(for: destination.id, position: 70, duration: 70)
        let previousCatalog = try Data(contentsOf: sandbox.catalog)
        let previousBooks = store.books
        #expect(throws: LibraryStore.AddToBookError.self) { try store.addToBook(stale) }
        #expect(try Data(contentsOf: sandbox.catalog) == previousCatalog)

        let review = try store.reviewAddToBook(sourceID: source.id, destinationID: destination.id,
                                              insertionIndex: 2, chapterDuration: 18)
        #expect(review.updatedDestination.position == 70)
        let sourceURL = try store.audioURL(for: source)
        let audioBackup = sandbox.directory.appendingPathComponent("Temporary audio")
        try FileManager.default.moveItem(at: sourceURL, to: audioBackup)
        #expect(throws: LibraryStore.AddToBookError.self) { try store.addToBook(review) }
        #expect(try Data(contentsOf: sandbox.catalog) == previousCatalog)
        try FileManager.default.moveItem(at: audioBackup, to: sourceURL)

        let backup = sandbox.directory.appendingPathComponent("saved.json")
        try FileManager.default.moveItem(at: sandbox.catalog, to: backup)
        try FileManager.default.createDirectory(at: sandbox.catalog, withIntermediateDirectories: false)
        #expect(throws: (any Error).self) { try store.addToBook(review) }
        #expect(store.books == previousBooks)
        #expect(try Data(contentsOf: backup) == previousCatalog)
        #expect(try Data(contentsOf: sourceURL) == Data("Standalone".utf8))

        try FileManager.default.removeItem(at: sandbox.catalog)
        try FileManager.default.moveItem(at: backup, to: sandbox.catalog)
        let added = try store.addToBook(review)
        #expect(added.position == 70)
        #expect(added.chapters?.map(\.title) == ["First", "Second", "Standalone"])
        #expect(LibraryStore(directory: sandbox.library).books == [added])
    }

    @Test func singleChapterGroupReopensAndAcceptsAChapterFromFiles() async throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let first = sandbox.directory.appendingPathComponent("Chapter 1.MP3")
        let second = sandbox.directory.appendingPathComponent("Prologue.mp3")
        try Data("First".utf8).write(to: first)
        try Data("Prologue".utf8).write(to: second)

        let store = LibraryStore(directory: sandbox.library)
        await store.importChapterBook(from: first, title: "  Novel  ") { _ in 30 }
        let firstImport = try #require(store.books.first)
        let reopened = LibraryStore(directory: sandbox.library)
        let destination = try #require(reopened.books.first)
        #expect(destination == firstImport)
        #expect(destination.isGroupedMP3)
        #expect(!destination.isStandaloneMP3)
        #expect(destination.title == "Novel")
        #expect(destination.chapters?.map(\.title) == ["Chapter 1"])

        let neverPlayed = try reopened.reviewChapterImport(
            from: second, destinationID: destination.id, insertionIndex: 1, chapterDuration: 10
        )
        #expect(neverPlayed.updatedDestination.position == 30)
        let history = Book.ListeningHistoryEntry(position: 4, kind: .sessionStarted)
        try reopened.saveProgress(for: destination.id, position: 12, duration: 30, historyEntries: [history])
        let beforeReview = try Data(contentsOf: sandbox.catalog)
        let review = try reopened.reviewChapterImport(
            from: second, destinationID: destination.id, insertionIndex: 0, chapterDuration: 10
        )
        #expect(review.updatedDestination.position == 22)
        #expect(try Data(contentsOf: sandbox.catalog) == beforeReview)

        let added = try await reopened.importChapter(review, inspect: { _ in 10 }, validatePlayback: {})
        #expect(added.id == destination.id)
        #expect(added.position == 22)
        #expect(added.chapters?.map(\.title) == ["Prologue", "Chapter 1"])
        #expect(added.listeningHistory?.map(\.position) == [14])
        #expect(LibraryStore(directory: sandbox.library).books == [added])
        #expect(try Data(contentsOf: reopened.audioURL(for: added)) == Data("Prologue".utf8))
    }

    @Test(arguments: [false, true])
    func interruptedChapterInsertionLeavesCatalogAndAudioUnchanged(_ cancelled: Bool) async throws {
        let sandbox = try Sandbox()
        defer { sandbox.cleanUp() }
        let (store, _, destination) = try await makeAddToBookLibrary(in: sandbox)
        let file = sandbox.directory.appendingPathComponent("New Chapter.mp3")
        try Data("New".utf8).write(to: file)
        let beforeBooks = store.books
        let beforeCatalog = try Data(contentsOf: sandbox.catalog)
        let beforeAudio = try FileManager.default.contentsOfDirectory(atPath: sandbox.audio.path)
        let review = try store.reviewChapterImport(
            from: file, destinationID: destination.id, insertionIndex: 1, chapterDuration: 10
        )

        await #expect(throws: (any Error).self) {
            try await store.importChapter(review, inspect: { _ in
                if cancelled { throw CancellationError() }
                return 11
            }, validatePlayback: {})
        }
        #expect(store.books == beforeBooks)
        #expect(try Data(contentsOf: sandbox.catalog) == beforeCatalog)
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: sandbox.audio.path)) == Set(beforeAudio))
        #expect(try Data(contentsOf: file) == Data("New".utf8))
    }

    private func makeAddToBookLibrary(in sandbox: Sandbox) async throws -> (
        store: LibraryStore, source: Book, destination: Book
    ) {
        let files = ["Standalone", "First", "Second"].map {
            sandbox.directory.appendingPathComponent($0 + ".mp3")
        }
        for file in files {
            try Data(file.deletingPathExtension().lastPathComponent.utf8).write(to: file)
        }
        let store = LibraryStore(directory: sandbox.library)
        await store.importBook(from: files[0]) { _ in 18 }
        await store.importChapterBook(from: Array(files.dropFirst()), title: "Grouped") { url in
            try Data(contentsOf: url) == Data("First".utf8) ? 30 : 40
        }
        let standalone = store.books.first { $0.isStandaloneMP3 }
        let source = try #require(standalone)
        let grouped = store.books.first { $0.isGroupedMP3 }
        let destination = try #require(grouped)
        return (store, source, destination)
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
