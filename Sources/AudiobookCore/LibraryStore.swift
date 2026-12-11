import Foundation
import Observation

@MainActor
@Observable
public final class LibraryStore {
    public enum Catalog {
        case ready([Book])
        case unavailable
    }

    public enum ImportState {
        case idle
        case importing
        case failed(String)
    }

    public private(set) var catalog: Catalog
    public private(set) var importState: ImportState = .idle

    public var books: [Book] {
        guard case let .ready(books) = catalog else { return [] }
        return books
    }

    private let directory: URL
    private var catalogURL: URL { directory.appendingPathComponent("library.json") }
    private var audioDirectory: URL { directory.appendingPathComponent("Audio", isDirectory: true) }

    public init(directory: URL) {
        self.directory = directory
        let url = directory.appendingPathComponent("library.json")
        do {
            let data = try Data(contentsOf: url)
            catalog = .ready(try JSONDecoder().decode([Book].self, from: data))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile && Self.isAbsent(url) {
            catalog = .ready([])
        } catch {
            catalog = .unavailable
        }
        if case let .ready(books) = catalog {
            removeUnreferencedAudio(keeping: books)
        }
    }

    public func audioURL(for book: Book) throws -> URL {
        let components = book.audioFilePath.split(separator: "/", omittingEmptySubsequences: false)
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
        if case .importing = importState { return }
        guard case .ready = catalog else { return }
        importState = .importing

        let id = UUID()
        let fileName = source.pathExtension.isEmpty
            ? id.uuidString
            : id.uuidString + "." + source.pathExtension
        let destination = audioDirectory.appendingPathComponent(fileName)
        var saved = false
        defer {
            if !saved { try? FileManager.default.removeItem(at: destination) }
        }

        do {
            try await Self.copyAudio(from: source, to: destination)
            try Task.checkCancellation()
            let duration = try await inspect(destination)
            try Task.checkCancellation()
            let book = Book(
                id: id,
                title: source.deletingPathExtension().lastPathComponent,
                audioFilePath: "Audio/" + fileName,
                duration: PlaybackTime.knownDuration(duration)
            )
            try writeCatalog(books + [book])
            saved = true
            importState = .idle
        } catch is CancellationError {
            importState = .idle
        } catch {
            importState = .failed(error.localizedDescription)
        }
    }

    public func reportImportFailure(_ error: Error) {
        importState = .failed(error.localizedDescription)
    }

    public func renameBook(for id: UUID, to title: String) throws -> Book {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw LibraryError.invalidTitle }
        guard case .ready(var books) = catalog,
              let index = books.firstIndex(where: { $0.id == id }) else {
            throw LibraryError.missingBook
        }
        books[index].title = title
        try writeCatalog(books)
        return books[index]
    }

    public func saveProgress(for id: UUID, position: TimeInterval, duration: TimeInterval) throws {
        guard case .ready(var books) = catalog,
              let index = books.firstIndex(where: { $0.id == id }) else {
            throw LibraryError.missingBook
        }
        books[index].duration = PlaybackTime.knownDuration(duration) ?? books[index].duration
        books[index].position = PlaybackTime.clamp(position, duration: books[index].duration)
        books[index].lastPlayed = Date()
        try writeCatalog(books)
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

        let referencedPaths = Set(books.map { $0.audioFilePath.lowercased() })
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

    private func writeCatalog(_ books: [Book]) throws {
        let data = try JSONEncoder().encode(books)
        #if os(iOS)
        try data.write(to: catalogURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: catalogURL, options: .atomic)
        #endif
        catalog = .ready(books)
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
        case invalidTitle
        case missingBook
        case notAFile
        case unreadableSource

        var errorDescription: String? {
            switch self {
            case .invalidPath: "This audiobook's saved file location is invalid."
            case .invalidTitle: "Enter a title for this audiobook."
            case .missingBook: "This audiobook is unavailable in the library."
            case .notAFile: "Choose an audio file from Files."
            case .unreadableSource: "The selected file could not be read. Try downloading it in Files first."
            }
        }
    }
}
