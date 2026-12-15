import Foundation

public struct Folder: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let parentID: UUID?
}

public struct BookCollection: Codable, Identifiable, Sendable {
    public let id: UUID
    public internal(set) var name: String
    public internal(set) var bookIDs: [UUID]
}

public enum LibraryItemID: Codable, Hashable, Sendable {
    case book(UUID)
    case folder(UUID)
}

public struct LibraryCatalog: Codable, Sendable {
    private enum Version: Int, Codable, Sendable {
        case withFolders = 1
        case withBookMembership = 2
        case withSubfolders = 3
        case withChapters = 4
        case withManualOrder = 5
        case withFavorites = 6
    }

    private enum CodingKeys: String, CodingKey {
        case version, books, folders, order, favoriteBookIDs, queuedBookIDs, collections
    }

    private let version = Version.withFavorites
    public internal(set) var books: [Book]
    public internal(set) var folders: [Folder]
    public internal(set) var order: [LibraryItemID]
    public internal(set) var favoriteBookIDs: [UUID]

    public internal(set) var queuedBookIDs: [UUID]
    public internal(set) var collections: [BookCollection]

    public var queuedBooks: [Book] {
        let booksByID = Dictionary(books.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return queuedBookIDs.compactMap { booksByID[$0] }
    }

    public var favoriteBooks: [Book] {
        guard !favoriteBookIDs.isEmpty else { return [] }
        let booksByID = Dictionary(books.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return favoriteBookIDs.compactMap { booksByID[$0] }
    }

    public var continueListeningBook: Book? {
        books.lazy.compactMap { book -> (book: Book, played: Date)? in
            guard let played = book.lastPlayed, book.listeningStatus != .finished else { return nil }
            return (book, played)
        }.max { $0.played < $1.played }?.book
    }

    init(books: [Book] = []) {
        self.books = books
        folders = []
        order = books.map { .book($0.id) }
        favoriteBookIDs = []
        queuedBookIDs = []
        collections = []
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(Version.self, forKey: .version)
        books = try container.decode([Book].self, forKey: .books)
        folders = try container.decode([Folder].self, forKey: .folders)
        guard books.allSatisfy({ book in
            guard let chapters = book.chapters else { return true }
            return version.rawValue >= Version.withChapters.rawValue
                && !chapters.isEmpty
                && chapters.first?.audioFilePath == book.audioFilePath
                && chapters.allSatisfy { PlaybackTime.knownDuration($0.duration) != nil }
                && PlaybackTime.knownDuration(chapters.reduce(0) { $0 + $1.duration }) != nil
        }) else {
            throw DecodingError.dataCorruptedError(
                forKey: .books, in: container,
                debugDescription: "An audiobook has an invalid chapter list."
            )
        }

        let items = folders.map { LibraryItemID.folder($0.id) } + books.map { .book($0.id) }
        if version.rawValue >= Version.withManualOrder.rawValue {
            order = try container.decode([LibraryItemID].self, forKey: .order)
            guard order.count == items.count, Set(order) == Set(items), Set(order).count == order.count else {
                throw DecodingError.dataCorruptedError(
                    forKey: .order, in: container,
                    debugDescription: "The library order must reference every book and folder exactly once."
                )
            }
        } else {
            order = items
        }

        if version.rawValue >= Version.withFavorites.rawValue {
            favoriteBookIDs = try container.decode([UUID].self, forKey: .favoriteBookIDs)
            let favorites = Set(favoriteBookIDs)
            guard favorites.count == favoriteBookIDs.count, favorites.isSubset(of: Set(books.map(\.id))) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .favoriteBookIDs, in: container,
                    debugDescription: "Favorites must reference existing audiobooks without duplicates."
                )
            }
        } else {
            favoriteBookIDs = []
        }

        queuedBookIDs = try container.decodeIfPresent([UUID].self, forKey: .queuedBookIDs) ?? []
        guard Set(queuedBookIDs).count == queuedBookIDs.count,
              Set(queuedBookIDs).isSubset(of: Set(books.map(\.id))) else {
            throw DecodingError.dataCorruptedError(
                forKey: .queuedBookIDs, in: container,
                debugDescription: "Up Next must reference existing audiobooks without duplicates."
            )
        }

        collections = try container.decodeIfPresent([BookCollection].self, forKey: .collections) ?? []
        let bookIDs = Set(books.map(\.id))
        guard Set(collections.map(\.id)).count == collections.count,
              collections.allSatisfy({ collection in
                  !collection.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                      && Set(collection.bookIDs).count == collection.bookIDs.count
                      && Set(collection.bookIDs).isSubset(of: bookIDs)
              }) else {
            throw DecodingError.dataCorruptedError(
                forKey: .collections, in: container,
                debugDescription: "A collection has an invalid ID, name, or audiobook reference."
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

    public func items(in folderID: UUID?, matching status: Book.ListeningStatus? = nil) -> [LibraryItemID] {
        let members = Set(
            folders.filter { $0.parentID == folderID }.map { LibraryItemID.folder($0.id) }
                + books.filter { $0.folderID == folderID && (status == nil || $0.listeningStatus == status) }
                    .map { .book($0.id) }
        )
        return order.filter { members.contains($0) }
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
