import Foundation
import Observation

@MainActor
@Observable
public final class LibraryStore {
    public enum Catalog {
        case ready(LibraryCatalog)
        case unavailable
    }

    public enum ImportState {
        case idle
        case importing
        case failed(String)
    }

    public struct AddToBookReview {
        public enum Source {
            case standalone(Book)
            case files(URL, audioID: UUID)
        }

        public let source: Source
        public let destination: Book
        public let updatedDestination: Book
        public let insertionIndex: Int

        fileprivate init(source: Source, destination: Book, updatedDestination: Book, insertionIndex: Int) {
            self.source = source
            self.destination = destination
            self.updatedDestination = updatedDestination
            self.insertionIndex = insertionIndex
        }
    }

    public enum AddToBookError: LocalizedError {
        case invalidSelection
        case importInProgress
        case sourceChanged
        case missingAudio
        case staleReview

        public var errorDescription: String? {
            switch self {
            case .invalidSelection: "Choose a standalone MP3, a grouped MP3 book, and a place in its chapter order."
            case .importInProgress: "Wait for the current import to finish."
            case .sourceChanged: "The selected MP3 changed. Choose it again in Files."
            case .missingAudio: "A saved audio file is missing."
            case .staleReview: "The audiobooks changed. Review the updated details before adding the chapter."
            }
        }
    }

    public private(set) var catalog: Catalog
    public private(set) var importState: ImportState = .idle

    public var books: [Book] {
        guard case let .ready(library) = catalog else { return [] }
        return library.books
    }

    public var folders: [Folder] {
        guard case let .ready(library) = catalog else { return [] }
        return library.folders
    }

    public func isFavorite(_ id: UUID) -> Bool {
        guard case let .ready(library) = catalog else { return false }
        return library.favoriteBookIDs.contains(id)
    }

    private let directory: URL
    private var catalogURL: URL { directory.appendingPathComponent("library.json") }
    private var audioDirectory: URL { directory.appendingPathComponent("Audio", isDirectory: true) }

    public init(directory: URL) {
        self.directory = directory
        let url = directory.appendingPathComponent("library.json")
        do {
            let data = try Data(contentsOf: url)
            catalog = .ready(try LibraryCatalog.decode(data))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile && Self.isAbsent(url) {
            catalog = .ready(LibraryCatalog())
        } catch {
            catalog = .unavailable
        }
        if case let .ready(library) = catalog {
            removeUnreferencedAudio(keeping: library.books)
        }
    }

    public func exportBackup(to folder: URL) async throws {
        if case .importing = importState { throw AddToBookError.importInProgress }
        guard case .ready(let snapshot) = catalog else { throw LibraryError.unavailableCatalog }
        let directory = directory
        try await Task.detached(priority: .userInitiated) {
            try LibraryBackup.export(snapshot, from: directory, to: folder)
        }.value
    }

    public func restoreBackup(from folder: URL, beforeReplacing: () -> Void) async throws {
        if case .importing = importState { throw AddToBookError.importInProgress }
        let parent = directory.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let stage = parent.appendingPathComponent(".audiobook-restore-" + UUID().uuidString, isDirectory: true)
        let restored = try await Task.detached(priority: .userInitiated) {
            try LibraryBackup.stageBackup(at: folder, in: stage)
        }.value
        defer {
            Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: stage) }
        }
        try Task.checkCancellation()
        if case .importing = importState { throw AddToBookError.importInProgress }
        try LibraryBackup.prepareLiveDirectory(at: directory)
        beforeReplacing()
        try LibraryBackup.swap(stage, with: directory)
        catalog = .ready(restored)
        importState = .idle
    }

    public func audioURL(for book: Book) throws -> URL {
        try audioURL(for: book.audioFilePath)
    }

    public func audioURLs(for book: Book) throws -> [URL] {
        try book.audioFilePaths.map { try audioURL(for: $0) }
    }

    private func audioURL(for path: String) throws -> URL {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard components.count == 2, components[0] == "Audio",
              components[1] != ".", components[1] != "..", !components[1].isEmpty else {
            throw LibraryError.invalidPath
        }
        return audioDirectory.appendingPathComponent(String(components[1]), isDirectory: false)
    }

    public func importBook(
        from source: URL,
        inspect: @Sendable (URL) async throws -> TimeInterval?
    ) async {
        await importBook { destinations in
            let id = UUID()
            let audio = try await importAudio(from: source, id: id, destinations: &destinations, inspect: inspect)
            return Book(
                id: id,
                title: source.deletingPathExtension().lastPathComponent,
                audioFilePath: audio.path,
                duration: audio.duration
            )
        }
    }

    public func importChapterBook(
        from sources: [URL],
        title: String,
        inspect: @Sendable (URL) async throws -> TimeInterval?
    ) async {
        await importChapterBook(from: sources, title: title, minimumCount: 2, inspect: inspect)
    }

    public func importChapterBook(
        from source: URL,
        title: String,
        inspect: @Sendable (URL) async throws -> TimeInterval?
    ) async {
        await importChapterBook(from: [source], title: title, minimumCount: 1, inspect: inspect)
    }

    private func importChapterBook(
        from sources: [URL],
        title: String,
        minimumCount: Int,
        inspect: @Sendable (URL) async throws -> TimeInterval?
    ) async {
        await importBook { destinations in
            let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { throw LibraryError.invalidTitle }
            guard sources.count >= minimumCount, sources.allSatisfy({ $0.pathExtension.lowercased() == "mp3" }) else {
                throw LibraryError.invalidChapterSelection
            }

            var chapters: [Book.Chapter] = []
            for source in sources {
                let audio = try await importAudio(
                    from: source, id: UUID(), destinations: &destinations, inspect: inspect
                )
                guard let duration = audio.duration else { throw LibraryError.invalidChapterDuration }
                chapters.append(Book.Chapter(
                    title: source.deletingPathExtension().lastPathComponent,
                    audioFilePath: audio.path,
                    duration: duration
                ))
            }
            let total = chapters.reduce(0) { $0 + $1.duration }
            guard let first = chapters.first, let duration = PlaybackTime.knownDuration(total) else {
                throw LibraryError.invalidChapterDuration
            }
            return Book(
                id: UUID(),
                title: title,
                audioFilePath: first.audioFilePath,
                duration: duration,
                chapters: chapters
            )
        }
    }

    private func importBook(_ build: (inout [URL]) async throws -> Book) async {
        _ = try? await performImport { destinations in
            let book = try await build(&destinations)
            try Task.checkCancellation()
            guard case .ready(var library) = catalog else { throw LibraryError.unavailableCatalog }
            library.books.append(book)
            library.order.append(.book(book.id))
            try writeCatalog(library)
        }
    }

    private func performImport<Result>(_ operation: (inout [URL]) async throws -> Result) async throws -> Result {
        if case .importing = importState { throw AddToBookError.importInProgress }
        guard case .ready = catalog else { throw LibraryError.unavailableCatalog }
        importState = .importing

        var destinations: [URL] = []
        do {
            let result = try await operation(&destinations)
            importState = .idle
            return result
        } catch {
            for destination in destinations { try? FileManager.default.removeItem(at: destination) }
            importState = error is CancellationError ? .idle : .failed(error.localizedDescription)
            throw error
        }
    }

    private func importedAudioPath(from source: URL, id: UUID) -> String {
        let fileName = source.pathExtension.isEmpty ? id.uuidString : id.uuidString + "." + source.pathExtension
        return "Audio/" + fileName
    }

    private func importAudio(
        from source: URL,
        id: UUID,
        destinations: inout [URL],
        inspect: @Sendable (URL) async throws -> TimeInterval?
    ) async throws -> (path: String, duration: TimeInterval?) {
        try Task.checkCancellation()
        let path = importedAudioPath(from: source, id: id)
        let destination = try audioURL(for: path)
        destinations.append(destination)
        try await Self.copyAudio(from: source, to: destination)
        try Task.checkCancellation()
        let duration = try await inspect(destination)
        try Task.checkCancellation()
        return (path, PlaybackTime.knownDuration(duration))
    }

    public func reportImportFailure(_ error: Error) {
        importState = .failed(error.localizedDescription)
    }

    public func createFolder(named name: String, in parentID: UUID? = nil) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw LibraryError.invalidFolderName }
        guard case .ready(var library) = catalog else { throw LibraryError.unavailableCatalog }
        if let parentID, !library.folders.contains(where: { $0.id == parentID }) {
            throw LibraryError.missingFolder
        }
        guard !library.folders.contains(where: {
            $0.parentID == parentID && $0.name.caseInsensitiveCompare(name) == .orderedSame
        }) else {
            throw LibraryError.duplicateFolderName
        }

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let folder = Folder(id: UUID(), name: name, parentID: parentID)
        library.folders.append(folder)
        library.order.append(.folder(folder.id))
        try writeCatalog(library)
    }

    public func renameFolder(for id: UUID, to name: String) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw LibraryError.invalidFolderName }
        guard case .ready(var library) = catalog else { throw LibraryError.unavailableCatalog }
        guard let index = library.folders.firstIndex(where: { $0.id == id }) else {
            throw LibraryError.missingFolder
        }
        let folder = library.folders[index]
        guard !library.folders.contains(where: {
            $0.id != id && $0.parentID == folder.parentID && $0.name.caseInsensitiveCompare(name) == .orderedSame
        }) else {
            throw LibraryError.duplicateFolderName
        }

        library.folders[index] = Folder(id: id, name: name, parentID: folder.parentID)
        try writeCatalog(library)
    }

    public func renameBook(for id: UUID, to title: String) throws -> Book {
        try editBookMetadata(for: id) { $0.title = title }
    }

    public func saveBookMetadata(_ metadata: BookMetadata, for id: UUID) throws -> Book {
        try editBookMetadata(for: id) { $0 = metadata }
    }

    private func editBookMetadata(for id: UUID, edit: (inout BookMetadata) -> Void) throws -> Book {
        guard case .ready(var library) = catalog,
              let index = library.books.firstIndex(where: { $0.id == id }) else {
            throw LibraryError.missingBook
        }
        var metadata = library.books[index].metadata
        edit(&metadata)
        let normalized = metadata.normalized
        guard let title = normalized.title else { throw LibraryError.invalidTitle }
        library.books[index].title = title
        library.books[index].author = normalized.author
        library.books[index].narrator = normalized.narrator
        library.books[index].series = normalized.series
        library.books[index].description = normalized.description
        try writeCatalog(library)
        return library.books[index]
    }

    public func moveBook(for id: UUID, to folderID: UUID?) throws {
        try moveBooks([id], to: folderID)
    }

    public func moveBooks(_ ids: [UUID], to folderID: UUID?) throws {
        guard case .ready(var library) = catalog else { throw LibraryError.unavailableCatalog }
        if let folderID, !library.folders.contains(where: { $0.id == folderID }) {
            throw LibraryError.missingFolder
        }
        let selected = Set(ids)
        let selectedIndices = library.books.indices.filter { selected.contains(library.books[$0].id) }
        guard selectedIndices.count == selected.count else { throw LibraryError.missingBook }
        let changed = selectedIndices.filter { library.books[$0].folderID != folderID }
        guard !changed.isEmpty else { return }
        let moved = Set(changed.map { LibraryItemID.book(library.books[$0].id) })
        for index in changed { library.books[index].folderID = folderID }
        library.order.removeAll { moved.contains($0) }
        var pending = moved
        library.order.append(contentsOf: ids.map(LibraryItemID.book).filter { pending.remove($0) != nil })
        try writeCatalog(library)
    }

    public func reviewAddToBook(
        sourceID: UUID,
        destinationID: UUID,
        insertionIndex: Int,
        chapterDuration: TimeInterval
    ) throws -> AddToBookReview {
        guard let source = books.first(where: { $0.id == sourceID }), source.isStandaloneMP3 else {
            throw AddToBookError.invalidSelection
        }
        return try reviewPlacement(
            source: .standalone(source),
            chapter: .init(title: source.title, audioFilePath: source.audioFilePath, duration: chapterDuration),
            destinationID: destinationID,
            insertionIndex: insertionIndex
        )
    }

    public func reviewChapterImport(
        from file: URL,
        destinationID: UUID,
        insertionIndex: Int,
        chapterDuration: TimeInterval
    ) throws -> AddToBookReview {
        guard file.pathExtension.lowercased() == "mp3" else { throw AddToBookError.invalidSelection }
        let audioID = UUID()
        return try reviewPlacement(
            source: .files(file, audioID: audioID),
            chapter: .init(title: file.deletingPathExtension().lastPathComponent,
                           audioFilePath: importedAudioPath(from: file, id: audioID), duration: chapterDuration),
            destinationID: destinationID,
            insertionIndex: insertionIndex
        )
    }

    private func reviewPlacement(
        source: AddToBookReview.Source,
        chapter: Book.Chapter,
        destinationID: UUID,
        insertionIndex: Int
    ) throws -> AddToBookReview {
        guard let destination = books.first(where: { $0.id == destinationID }), destination.isGroupedMP3,
              let chapters = destination.chapters, (0...chapters.count).contains(insertionIndex) else {
            throw AddToBookError.invalidSelection
        }

        let chapterDuration = chapter.duration
        let oldDuration = chapters.reduce(0) { $0 + $1.duration }
        guard PlaybackTime.knownDuration(chapterDuration) != nil,
              let duration = PlaybackTime.knownDuration(oldDuration + chapterDuration) else {
            throw LibraryError.invalidChapterDuration
        }

        let insertionStart = chapters.prefix(insertionIndex).reduce(0) { $0 + $1.duration }
        func remap(_ position: TimeInterval) -> TimeInterval {
            let original = PlaybackTime.clamp(position, duration: oldDuration)
            // An append leaves the old end at the start of the new chapter.
            guard insertionIndex < chapters.count, original >= insertionStart else { return original }
            return original + chapterDuration
        }

        var updatedChapters = chapters
        updatedChapters.insert(chapter, at: insertionIndex)
        var updatedDestination = destination
        updatedDestination.chapters = updatedChapters
        updatedDestination.audioFilePath = updatedChapters[0].audioFilePath
        updatedDestination.duration = duration
        if destination.lastPlayed == nil {
            updatedDestination.position = insertionStart
            if case .standalone(let book) = source {
                updatedDestination.position += PlaybackTime.clamp(book.position, duration: chapterDuration)
                updatedDestination.lastPlayed = book.lastPlayed
                updatedDestination.pausedAt = book.pausedAt
            }
        } else {
            updatedDestination.position = remap(destination.position)
        }
        updatedDestination.listeningHistory = destination.listeningHistory?.map { entry in
            var shifted = entry
            shifted.position = remap(entry.position)
            return shifted
        }
        var bookmarks: [Book.Bookmark] = destination.bookmarks?.map { bookmark in
            var shifted = bookmark
            shifted.position = remap(bookmark.position)
            return shifted
        } ?? []
        if case .standalone(let book) = source {
            bookmarks += (book.bookmarks ?? []).map { bookmark in
                Book.Bookmark(position: insertionStart + PlaybackTime.clamp(bookmark.position, duration: chapterDuration),
                              note: bookmark.note)
            }
        }
        updatedDestination.bookmarks = bookmarks.isEmpty ? Optional<[Book.Bookmark]>.none : bookmarks
        return AddToBookReview(source: source, destination: destination,
                               updatedDestination: updatedDestination, insertionIndex: insertionIndex)
    }

    public func addToBook(_ review: AddToBookReview) throws -> Book {
        guard case .standalone(let source) = review.source else { throw AddToBookError.invalidSelection }
        guard case .ready(var library) = catalog else { throw LibraryError.unavailableCatalog }
        guard let sourceIndex = library.books.firstIndex(of: source) else { throw AddToBookError.staleReview }
        try applyPlacement(review, to: &library)
        library.books.remove(at: sourceIndex)
        library.order.removeAll { $0 == .book(source.id) }
        library.favoriteBookIDs.removeAll { $0 == source.id }
        library.queuedBookIDs.removeAll { $0 == source.id }
        for index in library.collections.indices {
            library.collections[index].bookIDs.removeAll { $0 == source.id }
        }
        try writeCatalog(library)
        return review.updatedDestination
    }

    public func importChapter(
        _ review: AddToBookReview,
        inspect: @Sendable (URL) async throws -> TimeInterval?,
        validatePlayback: () throws -> Void
    ) async throws -> Book {
        guard case let .files(file, audioID) = review.source,
              let chapter = review.updatedDestination.chapters?[review.insertionIndex] else {
            throw AddToBookError.invalidSelection
        }

        return try await performImport { destinations in
            guard books.contains(review.destination) else { throw AddToBookError.staleReview }
            let audio = try await importAudio(from: file, id: audioID, destinations: &destinations, inspect: inspect)
            guard audio.duration == chapter.duration else { throw AddToBookError.sourceChanged }
            try validatePlayback()
            guard case .ready(var library) = catalog else { throw LibraryError.unavailableCatalog }
            try applyPlacement(review, to: &library)
            try writeCatalog(library)
            return review.updatedDestination
        }
    }

    private func applyPlacement(_ review: AddToBookReview, to library: inout LibraryCatalog) throws {
        guard let index = library.books.firstIndex(of: review.destination) else { throw AddToBookError.staleReview }
        let urls = try audioURLs(for: review.updatedDestination)
        guard urls.allSatisfy({ (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }) else {
            throw AddToBookError.missingAudio
        }
        library.books[index] = review.updatedDestination
    }

    public func reorderItems(_ items: [LibraryItemID], in folderID: UUID?) throws {
        guard case .ready(var library) = catalog else { throw LibraryError.unavailableCatalog }
        if let folderID, !library.folders.contains(where: { $0.id == folderID }) {
            throw LibraryError.missingFolder
        }
        let previous = library.items(in: folderID)
        guard items.count == previous.count, Set(items) == Set(previous) else {
            throw LibraryError.invalidOrder
        }
        guard items != previous else { return }
        let members = Set(previous)
        var reordered = items.makeIterator()
        library.order = library.order.map { members.contains($0) ? reordered.next()! : $0 }
        try writeCatalog(library)
    }

    public func setFavorite(for id: UUID, isFavorite: Bool) throws {
        try setFavorites([id], isFavorite: isFavorite)
    }

    public func setFavorites(_ ids: [UUID], isFavorite: Bool) throws {
        guard case .ready(var library) = catalog else { throw LibraryError.unavailableCatalog }
        let selected = Set(ids)
        guard selected.isSubset(of: Set(library.books.map(\.id))) else { throw LibraryError.missingBook }
        let previous = library.favoriteBookIDs
        if isFavorite {
            var existing = Set(previous)
            library.favoriteBookIDs.append(contentsOf: ids.filter { existing.insert($0).inserted })
        } else {
            library.favoriteBookIDs.removeAll { selected.contains($0) }
        }
        guard previous != library.favoriteBookIDs else { return }
        try writeCatalog(library)
    }

    public func updateQueue(_ bookIDs: [UUID]) throws {
        guard case .ready(var library) = catalog else { throw LibraryError.unavailableCatalog }
        guard Set(bookIDs).count == bookIDs.count,
              Set(bookIDs).isSubset(of: Set(library.books.map(\.id))) else {
            throw LibraryError.invalidOrder
        }
        guard bookIDs != library.queuedBookIDs else { return }
        library.queuedBookIDs = bookIDs
        try writeCatalog(library)
    }

    public func saveCollection(id: UUID, name: String, bookIDs: [UUID]) throws {
        guard case .ready(var library) = catalog else { throw LibraryError.unavailableCatalog }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw LibraryError.invalidTitle }
        guard Set(bookIDs).count == bookIDs.count,
              Set(bookIDs).isSubset(of: Set(library.books.map(\.id))) else {
            throw LibraryError.invalidOrder
        }
        let collection = BookCollection(id: id, name: name, bookIDs: bookIDs)
        if let index = library.collections.firstIndex(where: { $0.id == id }) {
            library.collections[index] = collection
        } else {
            library.collections.append(collection)
        }
        try writeCatalog(library)
    }

    public func removeCollection(_ id: UUID) throws {
        guard case .ready(var library) = catalog else { throw LibraryError.unavailableCatalog }
        guard library.collections.contains(where: { $0.id == id }) else { return }
        library.collections.removeAll { $0.id == id }
        try writeCatalog(library)
    }

    public func reorderFavorites(_ bookIDs: [UUID]) throws {
        guard case .ready(var library) = catalog else { throw LibraryError.unavailableCatalog }
        let previous = library.favoriteBookIDs
        guard bookIDs.count == previous.count, Set(bookIDs) == Set(previous) else {
            throw LibraryError.invalidOrder
        }
        guard bookIDs != previous else { return }
        library.favoriteBookIDs = bookIDs
        try writeCatalog(library)
    }

    public func saveBookmark(_ bookmark: Book.Bookmark, for id: UUID) throws {
        guard case .ready(var library) = catalog,
              let index = library.books.firstIndex(where: { $0.id == id }) else {
            throw LibraryError.missingBook
        }
        guard bookmark.position.isFinite, bookmark.position >= 0 else { throw LibraryError.invalidBookmark }
        var bookmarks = library.books[index].bookmarks ?? []
        if let existing = bookmarks.firstIndex(where: { $0.id == bookmark.id }) {
            bookmarks[existing] = bookmark
        } else {
            bookmarks.append(bookmark)
        }
        library.books[index].bookmarks = bookmarks
        try writeCatalog(library)
    }

    public func removeBookmark(_ bookmarkID: UUID, for id: UUID) throws {
        guard case .ready(var library) = catalog,
              let index = library.books.firstIndex(where: { $0.id == id }) else {
            throw LibraryError.missingBook
        }
        guard let bookmarks = library.books[index].bookmarks,
              bookmarks.contains(where: { $0.id == bookmarkID }) else { return }
        library.books[index].bookmarks = bookmarks.filter { $0.id != bookmarkID }
        try writeCatalog(library)
    }

    public func saveChapterMarkers(_ markers: [Book.ChapterMarker], for id: UUID) throws {
        guard case .ready(var library) = catalog,
              let index = library.books.firstIndex(where: { $0.id == id }) else {
            throw LibraryError.missingBook
        }
        let book = library.books[index]
        guard book.chapters == nil,
              Set(markers.map(\.id)).count == markers.count,
              markers.allSatisfy({ !$0.title.isEmpty && $0.hasValidStart(duration: book.duration) }) else {
            throw LibraryError.invalidChapterMarkers
        }
        library.books[index].chapterMarkers = markers.sorted { $0.start < $1.start }
        try writeCatalog(library)
    }

    public func saveChapterDrafts(_ drafts: [ChapterSuggestion], for id: UUID) throws {
        guard case .ready(var library) = catalog,
              let index = library.books.firstIndex(where: { $0.id == id && $0.chapters == nil }) else {
            throw LibraryError.missingBook
        }
        library.books[index].chapterDrafts = drafts.isEmpty ? nil : drafts
        try writeCatalog(library)
    }

    public func applyChapterSuggestions(
        _ suggestions: [ChapterSuggestion],
        confirmed: Set<ChapterSuggestion>,
        replacing: Bool,
        embeddedMarkers: [Book.ChapterMarker],
        playbackDuration: TimeInterval?,
        for id: UUID
    ) throws {
        guard case .ready(var library) = catalog,
              let index = library.books.firstIndex(where: { $0.id == id && $0.chapters == nil }) else {
            throw LibraryError.missingBook
        }
        let book = library.books[index]
        let duration = PlaybackTime.knownDuration(playbackDuration) ?? book.duration
        var markers = replacing ? [] : book.resolvedChapterMarkers(embedded: embeddedMarkers, duration: duration)
        let review = ChapterSuggestionReview(suggestions, confirmed: confirmed, duration: duration, keeping: markers)
        guard review.readyCount > 0 else { throw LibraryError.noConfirmedChapters }

        var drafts: [ChapterSuggestion] = []
        for row in review.rows {
            if case let .ready(start) = row.status {
                markers.append(.init(title: row.suggestion.title, start: start))
            } else {
                drafts.append(row.suggestion)
            }
        }
        library.books[index].chapterMarkers = markers.sorted { $0.start < $1.start }
        library.books[index].chapterDrafts = drafts.isEmpty ? nil : drafts
        try writeCatalog(library)
    }

    public func setPlaybackSpeed(_ speed: Book.PlaybackSpeed, for id: UUID) throws {
        guard case .ready(var library) = catalog else { throw LibraryError.unavailableCatalog }
        guard let index = library.books.firstIndex(where: { $0.id == id }) else { throw LibraryError.missingBook }
        guard library.books[index].playbackSpeed != speed else { return }
        library.books[index].savedPlaybackSpeed = speed == .normal ? nil : speed
        try writeCatalog(library)
    }

    public func setFinished(for id: UUID, isFinished: Bool) throws {
        guard case .ready(var library) = catalog else { throw LibraryError.unavailableCatalog }
        guard let index = library.books.firstIndex(where: { $0.id == id }) else { throw LibraryError.missingBook }
        guard library.books[index].isFinished != isFinished else { return }
        library.books[index].isFinished = isFinished
        try writeCatalog(library)
    }

    public func saveProgress(
        for id: UUID,
        position: TimeInterval,
        duration: TimeInterval,
        pausedAt: Date? = nil,
        updateLastPlayed: Bool = true,
        historyEntries: [Book.ListeningHistoryEntry] = [],
        finishedPlayback: Bool = false
    ) throws {
        guard case .ready(var library) = catalog,
              let index = library.books.firstIndex(where: { $0.id == id }) else {
            throw LibraryError.missingBook
        }
        if finishedPlayback || library.books[index].isFinished == nil {
            library.books[index].isFinished = finishedPlayback || library.books[index].listeningStatus == .finished
        }
        library.books[index].duration = PlaybackTime.knownDuration(duration) ?? library.books[index].duration
        library.books[index].position = PlaybackTime.clamp(position, duration: library.books[index].duration)
        if updateLastPlayed { library.books[index].lastPlayed = Date() }
        library.books[index].pausedAt = pausedAt
        if !historyEntries.isEmpty {
            let recent = library.books[index].listeningHistory ?? []
            let updated = Array(historyEntries.reversed()) + recent
            library.books[index].listeningHistory = Array(updated.prefix(100))
        }
        try writeCatalog(library)
    }

    private static func isAbsent(_ url: URL) -> Bool {
        do {
            _ = try FileManager.default.attributesOfItem(atPath: url.path)
            return false
        } catch let error as CocoaError {
            return error.code == .fileReadNoSuchFile
        } catch {
            return false
        }
    }

    private func removeUnreferencedAudio(keeping books: [Book]) {
        let files = FileManager.default
        let audio = audioDirectory
        guard (try? audio.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
              let entries = try? files.contentsOfDirectory(at: audio, includingPropertiesForKeys: nil) else {
            return
        }

        let referencedPaths = Set(books.flatMap(\.audioFilePaths).map { $0.lowercased() })
        for entry in entries {
            let stem = entry.deletingPathExtension().lastPathComponent
            let path = "Audio/" + entry.lastPathComponent
            guard UUID(uuidString: stem)?.uuidString == stem,
                  !referencedPaths.contains(path.lowercased()),
                  (try? entry.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                continue
            }
            try? files.removeItem(at: entry)
        }
    }

    private func writeCatalog(_ library: LibraryCatalog) throws {
        let data = try JSONEncoder().encode(library)
        #if os(iOS)
        try data.write(to: catalogURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: catalogURL, options: .atomic)
        #endif
        catalog = .ready(library)
    }

    private nonisolated static func copyAudio(from source: URL, to destination: URL) async throws {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    let scoped = source.startAccessingSecurityScopedResource()
                    defer { if scoped { source.stopAccessingSecurityScopedResource() } }

                    let files = FileManager.default
                    try files.createDirectory(
                        at: destination.deletingLastPathComponent(),
                        withIntermediateDirectories: true
                    )
                    var coordinationError: NSError?
                    var copyResult: Result<Void, Error>?
                    NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
                        copyResult = Result {
                            let values = try url.resourceValues(forKeys: [.isRegularFileKey])
                            guard values.isRegularFile == true else { throw LibraryError.notAFile }
                            try files.copyItem(at: url, to: destination)
                            #if os(iOS)
                            try files.setAttributes(
                                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                ofItemAtPath: destination.path
                            )
                            #endif
                        }
                    }
                    if let coordinationError { throw coordinationError }
                    guard let copyResult else { throw LibraryError.unreadableSource }
                    try copyResult.get()
                })
            }
        }
    }

    private enum LibraryError: LocalizedError {
        case invalidPath
        case invalidOrder
        case invalidTitle
        case invalidChapterSelection
        case invalidChapterDuration
        case invalidBookmark
        case invalidChapterMarkers
        case noConfirmedChapters
        case missingBook
        case notAFile
        case unreadableSource
        case invalidFolderName
        case duplicateFolderName
        case missingFolder
        case unavailableCatalog

        var errorDescription: String? {
            switch self {
            case .invalidOrder: "The library changed. Try reordering its current items again."
            case .invalidPath: "This audiobook's saved file location is invalid."
            case .invalidTitle: "Enter a title for this audiobook."
            case .invalidChapterSelection: "Choose at least two MP3 files to import as chapters."
            case .invalidChapterDuration: "Each MP3 chapter must have a known playback duration."
            case .invalidBookmark: "The current listening position can’t be bookmarked."
            case .invalidChapterMarkers: "Enter a name and a start time within the audiobook."
            case .noConfirmedChapters: "Confirm at least one chapter with a start time that can be applied."
            case .missingBook: "This audiobook is unavailable in the library."
            case .notAFile: "Choose an audio file from Files."
            case .unreadableSource: "The selected file could not be read. Try downloading it in Files first."
            case .invalidFolderName: "Enter a folder name."
            case .duplicateFolderName: "A folder with this name already exists here."
            case .missingFolder: "This folder is unavailable in the library."
            case .unavailableCatalog: "The library is unavailable."
            }
        }
    }
}
