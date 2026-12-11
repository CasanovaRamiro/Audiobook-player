import Foundation

public struct Folder: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
}

public struct LibraryCatalog: Codable, Sendable {
    private enum Version: Int, Codable, Sendable {
        case withFolders = 1
    }

    private let version: Version
    public internal(set) var books: [Book]
    public internal(set) var folders: [Folder]

    init(books: [Book] = []) {
        version = .withFolders
        self.books = books
        folders = []
    }

    static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        if let books = try? decoder.decode([Book].self, from: data) {
            return Self(books: books)
        }
        return try decoder.decode(Self.self, from: data)
    }
}
