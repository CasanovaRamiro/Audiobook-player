import Foundation

public struct Book: Codable, Identifiable, Equatable, Sendable {
    public enum ListeningStatus: CaseIterable, Hashable, Sendable {
        case notStarted
        case inProgress
        case finished
    }

    public struct Chapter: Codable, Equatable, Sendable {
        public let title: String
        public let audioFilePath: String
        public let duration: TimeInterval
    }

    public struct ChapterMarker: Codable, Identifiable, Equatable, Sendable {
        public let id: UUID
        public let title: String
        public let start: TimeInterval

        public init(id: UUID = UUID(), title: String, start: TimeInterval) {
            self.id = id
            self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            self.start = start
        }

        public func hasValidStart(duration: TimeInterval?) -> Bool {
            start.isFinite && start >= 0 && (duration.map { start < $0 } ?? true)
        }
    }

    public struct Bookmark: Codable, Identifiable, Equatable, Sendable {
        public let id: UUID
        public internal(set) var position: TimeInterval
        public let note: String?

        public init(id: UUID = UUID(), position: TimeInterval, note: String? = nil) {
            self.id = id
            self.position = position
            let text = note?.trimmingCharacters(in: .whitespacesAndNewlines)
            self.note = text?.isEmpty == false ? text : nil
        }
    }

    public struct ListeningHistoryEntry: Codable, Identifiable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable {
            case sessionStarted
            case sessionStopped
            case sleepTimerStopped
            case beforeJump
        }

        public let id: UUID
        public let timestamp: Date
        public internal(set) var position: TimeInterval
        public let kind: Kind

        public init(position: TimeInterval, kind: Kind, timestamp: Date = .now) {
            id = UUID()
            self.timestamp = timestamp
            self.position = position
            self.kind = kind
        }
    }

    public enum PlaybackSpeed: Int, CaseIterable, Codable, Sendable {
        case threeQuarter = 75
        case normal = 100
        case oneAndQuarter = 125
        case oneAndHalf = 150
        case oneAndThreeQuarter = 175
        case double = 200

        public var multiplier: Double { Double(rawValue) / 100 }
    }

    var savedPlaybackSpeed: PlaybackSpeed?
    public var playbackSpeed: PlaybackSpeed { savedPlaybackSpeed ?? .normal }

    public let id: UUID
    public internal(set) var title: String
    public internal(set) var author: String?
    public internal(set) var narrator: String?
    public internal(set) var series: String?
    public internal(set) var description: String?
    public internal(set) var audioFilePath: String
    public internal(set) var duration: TimeInterval?
    public internal(set) var position: TimeInterval = 0
    public internal(set) var lastPlayed: Date?
    public internal(set) var pausedAt: Date?
    public internal(set) var folderID: UUID?
    public internal(set) var chapters: [Chapter]?
    /// A saved list replaces the embedded chapters, even when the saved list is empty.
    public internal(set) var chapterMarkers: [ChapterMarker]?
    public internal(set) var chapterDrafts: [ChapterSuggestion]?
    public internal(set) var listeningHistory: [ListeningHistoryEntry]?
    public internal(set) var bookmarks: [Bookmark]?
    // Older catalogs infer completion from their saved position until it is changed or progress is saved.
    var isFinished: Bool? = false

    public var listeningStatus: ListeningStatus {
        let legacyFinished = PlaybackTime.knownDuration(duration).map { position >= $0 } ?? false
        if isFinished ?? legacyFinished { return .finished }
        return lastPlayed != nil || position > 0 ? .inProgress : .notStarted
    }

    public var metadata: BookMetadata {
        BookMetadata(title: title, author: author, narrator: narrator, series: series, description: description)
    }

    public var isStandaloneMP3: Bool {
        chapters == nil && audioFilePath.lowercased().hasSuffix(".mp3")
    }

    public var isGroupedMP3: Bool {
        guard let chapters, !chapters.isEmpty else { return false }
        return chapters.allSatisfy { $0.audioFilePath.lowercased().hasSuffix(".mp3") }
    }

    var audioFilePaths: [String] { chapters?.map(\.audioFilePath) ?? [audioFilePath] }

    public func resolvedChapterMarkers(embedded: [ChapterMarker], duration: TimeInterval?) -> [ChapterMarker] {
        chapterMarkers ?? embedded.filter { $0.hasValidStart(duration: duration) }
    }

    public func chapter(at position: TimeInterval) -> (index: Int, position: TimeInterval)? {
        guard let chapters else { return nil }
        let position = PlaybackTime.clamp(position, duration: duration)
        var start: TimeInterval = 0
        for (index, chapter) in chapters.enumerated() {
            let end = start + chapter.duration
            if position < end || index == chapters.count - 1 {
                return (index, PlaybackTime.clamp(position - start, duration: chapter.duration))
            }
            start = end
        }
        return nil
    }
}


public struct ChapterSpan: Equatable, Sendable {
    public let number: Int?
    public let title: String
    public let start: TimeInterval
    public let end: TimeInterval?

    public var duration: TimeInterval? { end.map { $0 - start } }

    public func elapsed(at position: TimeInterval) -> TimeInterval {
        PlaybackTime.clamp(position - start, duration: duration)
    }

    public func absolutePosition(at elapsed: TimeInterval) -> TimeInterval {
        start + PlaybackTime.clamp(elapsed, duration: duration)
    }
}

public struct ChapterTimeline: Equatable, Sendable {
    public let spans: [ChapterSpan]
    public let chapterCount: Int

    public init(book: Book, duration: TimeInterval?, embeddedMarkers: [Book.ChapterMarker]) {
        var end = PlaybackTime.knownDuration(duration) ?? PlaybackTime.knownDuration(book.duration)
        var starts: [(title: String, start: TimeInterval)] = []
        if let chapters = book.chapters, !chapters.isEmpty {
            var start: TimeInterval = 0
            for chapter in chapters {
                guard PlaybackTime.knownDuration(chapter.duration) != nil else { continue }
                starts.append((chapter.title, start))
                start += chapter.duration
            }
            end = end ?? PlaybackTime.knownDuration(start)
        } else {
            for marker in book.resolvedChapterMarkers(embedded: embeddedMarkers, duration: end)
                .filter({ $0.hasValidStart(duration: end) }).sorted(by: { $0.start < $1.start }) {
                // Several markers at the same time identify one playable interval.
                if starts.last?.start == marker.start { starts.removeLast() }
                starts.append((marker.title, marker.start))
            }
        }
        if let end { starts.removeAll { $0.start >= end } }
        chapterCount = starts.count
        var spans = starts.enumerated().map { index, chapter in
            ChapterSpan(number: index + 1, title: chapter.title, start: chapter.start,
                        end: index + 1 < starts.count ? starts[index + 1].start : end)
        }
        if let first = starts.first, first.start > 0 {
            spans.insert(ChapterSpan(number: nil, title: "Introduction", start: 0, end: first.start), at: 0)
        } else if starts.isEmpty {
            spans = [ChapterSpan(number: nil, title: "Whole book", start: 0, end: end)]
        }
        self.spans = spans
    }

    public func chapter(at position: TimeInterval) -> ChapterSpan {
        let position = PlaybackTime.clamp(position, duration: spans.last?.end)
        return spans.last { $0.start <= position } ?? spans[0]
    }

    public func previousChapter(at position: TimeInterval) -> ChapterSpan? {
        let current = chapter(at: position)
        return spans.last { $0.number != nil && $0.start < current.start }
    }

    public func nextChapter(at position: TimeInterval) -> ChapterSpan? {
        let current = chapter(at: position)
        return spans.first { $0.number != nil && $0.start > current.start }
    }
}

public struct ListeningHistoryBlock: Identifiable, Equatable, Sendable {
    public typealias Entry = Book.ListeningHistoryEntry
    public private(set) var entries: [Entry]

    public var id: UUID { entries[0].id }
    public var start: Entry? { entries.first.flatMap { $0.kind == .sessionStarted ? $0 : nil } }
    public var stop: Entry? {
        entries.last.flatMap { $0.kind == .sessionStopped || $0.kind == .sleepTimerStopped ? $0 : nil }
    }

    public static func recentBlocks(from entries: [Entry], timeline: ChapterTimeline) -> [ListeningHistoryBlock] {
        var blocks: [ListeningHistoryBlock] = []
        var pending: [Entry] = []
        func appendBlock(_ events: [Entry]) {
            guard !events.isEmpty else { return }
            let block = ListeningHistoryBlock(entries: events)
            if let previous = blocks.last, let stop = previous.stop, let start = block.start,
               previous.start != nil, stop.kind == .sessionStopped,
               (0..<120).contains(start.timestamp.timeIntervalSince(stop.timestamp)),
               timeline.chapter(at: stop.position) == timeline.chapter(at: start.position) {
                blocks[blocks.count - 1].entries.append(contentsOf: block.entries)
            } else {
                blocks.append(block)
            }
        }

        // The catalog stores the most recently recorded events first.
        for entry in entries.reversed() {
            switch entry.kind {
            case .sessionStarted:
                appendBlock(pending)
                pending = [entry]
            case .sessionStopped, .sleepTimerStopped:
                pending.append(entry)
                appendBlock(pending)
                pending = []
            case .beforeJump:
                if pending.isEmpty {
                    appendBlock([entry])
                } else {
                    pending.append(entry)
                }
            }
        }
        appendBlock(pending)
        return Array(blocks.reversed())
    }
}

public enum PlaybackTime {
    public static let skipInterval: TimeInterval = 15

    public static func clamp(_ position: TimeInterval, duration: TimeInterval?) -> TimeInterval {
        let position = position.isFinite ? max(0, position) : 0
        guard let duration = knownDuration(duration) else { return position }
        return min(position, duration)
    }

    public static func resumePosition(_ position: TimeInterval, pausedFor elapsed: TimeInterval) -> TimeInterval {
        let rewind: TimeInterval = switch elapsed {
        case 3600...: 30
        case 60...: 10
        default: 0
        }
        return clamp(position - rewind, duration: nil)
    }

    public static func knownDuration(_ duration: TimeInterval?) -> TimeInterval? {
        guard let duration, duration.isFinite, duration > 0 else { return nil }
        return duration
    }
}
