import Foundation

public struct BookMetadata: Decodable, Equatable, Sendable {
    public enum Field: String, CaseIterable, Sendable {
        case title, author, narrator, series, description

        public var label: String { rawValue.capitalized }

        fileprivate var keyPath: WritableKeyPath<BookMetadata, String?> {
            switch self {
            case .title: \.title
            case .author: \.author
            case .narrator: \.narrator
            case .series: \.series
            case .description: \.description
            }
        }
    }

    public var title: String?
    public var author: String?
    public var narrator: String?
    public var series: String?
    public var description: String?

    public init(
        title: String? = nil,
        author: String? = nil,
        narrator: String? = nil,
        series: String? = nil,
        description: String? = nil
    ) {
        self.title = title
        self.author = author
        self.narrator = narrator
        self.series = series
        self.description = description
    }

    public subscript(field: Field) -> String? {
        get { self[keyPath: field.keyPath] }
        set { self[keyPath: field.keyPath] = newValue }
    }

    public static func parseResponse(_ response: String) throws -> Self {
        let trimmed = response.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = trimmed.split(whereSeparator: \.isNewline)
        let json: String
        if lines.count >= 3, let first = lines.first,
           ["```json", "```"].contains(first.trimmingCharacters(in: .whitespaces).lowercased()),
           lines.last == "```" {
            json = lines.dropFirst().dropLast().joined(separator: "\n")
        } else {
            json = trimmed
        }
        return try JSONDecoder().decode(Self.self, from: Data(json.utf8)).normalized
    }

    public var normalized: Self {
        var metadata = self
        for field in Field.allCases {
            let value = metadata[field]?.trimmingCharacters(in: .whitespacesAndNewlines)
            metadata[field] = value == "" ? nil : value
        }
        return metadata
    }
}
