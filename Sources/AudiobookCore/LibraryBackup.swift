import Darwin
import Foundation

enum LibraryBackup {
    private struct Manifest: Codable {
        let version: Int
    }

    private enum Failure: LocalizedError {
        case invalidBackup, unsupportedVersion, missingAudio

        var errorDescription: String? {
            switch self {
            case .invalidBackup: "Choose an Audiobook Player backup folder."
            case .unsupportedVersion: "This backup was made with an unsupported version."
            case .missingAudio: "A referenced audio file is missing or invalid."
            }
        }
    }

    static func export(_ catalog: LibraryCatalog, from original: URL, to folder: URL) throws {
        try copyLibrary(catalog, from: original, to: folder)
        do {
            try JSONEncoder().encode(Manifest(version: 1))
                .write(to: folder.appendingPathComponent("backup.json"), options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    static func stageBackup(at source: URL, in stage: URL) throws -> LibraryCatalog {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var result: Result<LibraryCatalog, Error>?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { folder in
            result = Result {
                let manifest = folder.appendingPathComponent("backup.json")
                let catalogFile = folder.appendingPathComponent("library.json")
                guard try isRegularFile(manifest), try isRegularFile(catalogFile) else {
                    throw Failure.invalidBackup
                }
                let header = try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: manifest))
                guard header.version == 1 else { throw Failure.unsupportedVersion }
                let restored = try LibraryCatalog.decode(Data(contentsOf: catalogFile))
                guard Set(restored.books.map(\.id)).count == restored.books.count else {
                    throw Failure.invalidBackup
                }
                try copyLibrary(restored, from: folder, to: stage)
                return restored
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw Failure.invalidBackup }
        return try result.get()
    }

    static func prepareLiveDirectory(at library: URL) throws {
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
    }

    static func swap(_ stage: URL, with library: URL) throws {
        let result = stage.path.withCString { first in
            library.path.withCString { second in
                renamex_np(first, second, UInt32(RENAME_SWAP))
            }
        }
        guard result == 0 else {
            let code = errno
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        }
    }

    private static func copyLibrary(_ catalog: LibraryCatalog, from source: URL, to destination: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: destination, withIntermediateDirectories: false)
        do {
            let sourceAudio = source.appendingPathComponent("Audio", isDirectory: true)
            let targetAudio = destination.appendingPathComponent("Audio", isDirectory: true)
            try files.createDirectory(at: targetAudio, withIntermediateDirectories: false)
            let paths = Set(catalog.books.flatMap(\.audioFilePaths))
            if !paths.isEmpty {
                let values = try sourceAudio.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values.isDirectory == true, values.isSymbolicLink != true else {
                    throw Failure.missingAudio
                }
            }
            for path in paths {
                let components = path.split(separator: "/", omittingEmptySubsequences: false)
                guard components.count == 2, components[0] == "Audio",
                      !components[1].isEmpty, components[1] != ".", components[1] != ".." else {
                    throw Failure.invalidBackup
                }
                let name = String(components[1])
                let input = sourceAudio.appendingPathComponent(name, isDirectory: false)
                guard try isRegularFile(input) else { throw Failure.missingAudio }
                try files.copyItem(at: input, to: targetAudio.appendingPathComponent(name))
            }
            let encoded = try JSONEncoder().encode(catalog)
            try encoded.write(to: destination.appendingPathComponent("library.json"), options: .atomic)
        } catch {
            try? files.removeItem(at: destination)
            throw error
        }
    }

    private static func isRegularFile(_ file: URL) throws -> Bool {
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        return values.isRegularFile == true && values.isSymbolicLink != true
    }
}
