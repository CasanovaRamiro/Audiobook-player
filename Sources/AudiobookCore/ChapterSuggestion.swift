import Foundation

public struct ChapterSuggestion: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let timestamp: String
    public let title: String
    public let source: String
    public let unparsedLine: String?

    public init(id: UUID = UUID(), timestamp: String, title: String, source: String) {
        self.id = id
        self.timestamp = timestamp.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.source = source.trimmingCharacters(in: .whitespacesAndNewlines)
        unparsedLine = nil
    }

    private init(unparsedLine: String) {
        id = UUID()
        timestamp = ""
        title = ""
        source = ""
        self.unparsedLine = unparsedLine
    }

    public static func parse(_ response: String) -> [Self] {
        var lines = response.split(whereSeparator: \.isNewline)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if lines.count >= 2,
           lines[0].trimmingCharacters(in: .whitespaces).hasPrefix("```"),
           lines[lines.count - 1].trimmingCharacters(in: .whitespaces) == "```" {
            lines.removeLast()
            lines.removeFirst()
        }
        return lines.map { line in
            let fields = line.split(separator: "|", omittingEmptySubsequences: false)
            guard fields.count == 3 else { return Self(unparsedLine: String(line)) }
            return Self(timestamp: String(fields[0]), title: String(fields[1]), source: String(fields[2]))
        }
    }
}

public enum ChapterTimestamp {
    public static func parse(_ input: String) -> TimeInterval? {
        let parts = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count), let last = parts.last,
              !last.isEmpty, last.utf8.allSatisfy({ (48...57).contains($0) || $0 == 46 }),
              let seconds = Double(last), seconds.isFinite,
              parts.count == 1 || seconds < 60 else { return nil }

        var total = seconds
        var unit: TimeInterval = 60
        for part in parts.dropLast().reversed() {
            guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }),
                  let value = Int(part), unit != 60 || parts.count != 3 || value < 60 else { return nil }
            total += Double(value) * unit
            unit *= 60
        }
        return total
    }
}

public struct ChapterSuggestionReview {
    public enum Status: Equatable {
        case malformed
        case missingTitle
        case untimed
        case invalidTimestamp
        case unknownDuration
        case outOfRange
        case duplicateStart
        case existingStart
        case unconfirmed
        case ready(TimeInterval)
    }

    public struct Row: Identifiable {
        public let suggestion: ChapterSuggestion
        public let status: Status

        public var id: UUID { suggestion.id }
    }

    public let rows: [Row]

    public var readyCount: Int {
        rows.count { row in
            if case .ready = row.status { return true }
            return false
        }
    }

    public init(
        _ suggestions: [ChapterSuggestion],
        confirmed: Set<ChapterSuggestion> = [],
        duration: TimeInterval?,
        keeping markers: [Book.ChapterMarker] = []
    ) {
        let duration = PlaybackTime.knownDuration(duration)
        let occupied = Set(markers.map(\.start))
        let parsed = suggestions.map { ChapterTimestamp.parse($0.timestamp) }
        let counts = Dictionary(grouping: parsed.compactMap { $0 }, by: { $0 }).mapValues(\.count)
        rows = zip(suggestions, parsed).map { suggestion, start in
            let status = Self.status(suggestion, start: start, duration: duration, counts: counts,
                                     occupied: occupied, confirmed: confirmed)
            return Row(suggestion: suggestion, status: status)
        }
    }

    private static func status(
        _ suggestion: ChapterSuggestion,
        start: TimeInterval?,
        duration: TimeInterval?,
        counts: [TimeInterval: Int],
        occupied: Set<TimeInterval>,
        confirmed: Set<ChapterSuggestion>
    ) -> Status {
        guard suggestion.unparsedLine == nil else { return .malformed }
        guard !suggestion.title.isEmpty else { return .missingTitle }
        guard !suggestion.timestamp.isEmpty else { return .untimed }
        guard let start else { return .invalidTimestamp }
        guard let duration else { return .unknownDuration }
        guard start < duration else { return .outOfRange }
        guard counts[start, default: 0] == 1 else { return .duplicateStart }
        guard !occupied.contains(start) else { return .existingStart }
        return confirmed.contains(suggestion) ? .ready(start) : .unconfirmed
    }
}
