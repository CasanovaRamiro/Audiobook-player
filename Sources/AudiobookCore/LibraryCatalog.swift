import Foundation

public struct Folder: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
}

public struct LibraryCatalog: Codable, Sendable {
    private enum Version: Int, Codable, Sendable {
        case withFolders = 1
        case withBookMembership = 2
    }

    private enum CodingKeys: String, CodingKey {
        case version, books, folders
    }

    private let version = Version.withBookMembership
    public internal(set) var books: [Book]
    public internal(set) var folders: [Folder]

    init(books: [Book] = []) {
        self.books = books
        folders = []
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        _ = try container.decode(Version.self, forKey: .version)
        books = try container.decode([Book].self, forKey: .books)
        folders = try container.decode([Folder].self, forKey: .folders)
        let destinations = Set(folders.map(\.id))
        let memberships = Set(books.compactMap(\.folderID))
        guard memberships.isSubset(of: destinations) else {
            throw DecodingError.dataCorruptedError(
                forKey: .books, in: container,
                debugDescription: "An audiobook references an unknown folder."
            )
        }
    }

    static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        if let books = try? decoder.decode([Book].self, from: data),
           books.allSatisfy({ $0.folderID == nil }) {
            return Self(books: books)
        }
        return try decoder.decode(Self.self, from: data)
    }
}
