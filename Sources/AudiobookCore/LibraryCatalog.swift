import Foundation

public struct Folder: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let parentID: UUID?
}

public struct LibraryCatalog: Codable, Sendable {
    private enum Version: Int, Codable, Sendable {
        case withFolders = 1
        case withBookMembership = 2
        case withSubfolders = 3
        case withChapters = 4
    }

    private enum CodingKeys: String, CodingKey {
        case version, books, folders
    }

    private let version = Version.withChapters
    public internal(set) var books: [Book]
    public internal(set) var folders: [Folder]

    init(books: [Book] = []) {
        self.books = books
        folders = []
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Version.self, forKey: .version)
        books = try container.decode([Book].self, forKey: .books)
        folders = try container.decode([Folder].self, forKey: .folders)
        guard books.allSatisfy({ book in
            guard let chapters = book.chapters else { return true }
            return version == .withChapters
                && chapters.count >= 2
                && chapters.first?.audioFilePath == book.audioFilePath
                && chapters.allSatisfy { PlaybackTime.knownDuration($0.duration) != nil }
                && PlaybackTime.knownDuration(chapters.reduce(0) { $0 + $1.duration }) != nil
        }) else {
            throw DecodingError.dataCorruptedError(
                forKey: .books, in: container,
                debugDescription: "An audiobook has an invalid chapter list."
            )
        }

        var foldersByID: [UUID: Folder] = [:]
        for folder in folders {
            guard foldersByID.updateValue(folder, forKey: folder.id) == nil else {
                throw DecodingError.dataCorruptedError(
                    forKey: .folders, in: container,
                    debugDescription: "Multiple folders have the same ID."
                )
            }
        }

        var validatedIDs = Set<UUID>()
        for folder in folders where !validatedIDs.contains(folder.id) {
            var path = Set<UUID>()
            var nextID: UUID? = folder.id
            while let id = nextID, !validatedIDs.contains(id) {
                guard let ancestor = foldersByID[id], path.insert(id).inserted else {
                    throw DecodingError.dataCorruptedError(
                        forKey: .folders, in: container,
                        debugDescription: "A folder's parent chain is missing a folder or contains a cycle."
                    )
                }
                nextID = ancestor.parentID
            }
            validatedIDs.formUnion(path)
        }

        guard books.compactMap(\.folderID).allSatisfy({ foldersByID[$0] != nil }) else {
            throw DecodingError.dataCorruptedError(
                forKey: .books, in: container,
                debugDescription: "An audiobook references an unknown folder."
            )
        }
    }

    static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        if let books = try? decoder.decode([Book].self, from: data),
           books.allSatisfy({ $0.folderID == nil && $0.chapters == nil }) {
            return Self(books: books)
        }
        return try decoder.decode(Self.self, from: data)
    }
}
