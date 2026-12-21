@testable import AudiobookCore
import Foundation
import Testing

@Test func skipsClampToBookBounds() {
    let skip = PlaybackTime.skipInterval
    #expect(skip == 15)
    #expect(PlaybackTime.clamp(2 - skip, duration: 90) == 0)
    #expect(PlaybackTime.clamp(2 + skip, duration: 90) == 17)
    #expect(PlaybackTime.clamp(89 + skip, duration: 90) == 90)
    #expect(PlaybackTime.clamp(89 + skip, duration: nil) == 104)
    #expect(PlaybackTime.clamp(.nan, duration: 90) == 0)
}

@Test func resumeRewindsFiveSecondsWithinCurrentChapter() {
    let book = Book(id: UUID(), title: "Book", audioFilePath: "Audio/book.m4b", duration: 300)
    let wholeBook = ChapterTimeline(book: book, duration: nil, embeddedMarkers: [])
    #expect(wholeBook.resumePosition(at: 90) == 85)
    #expect(wholeBook.resumePosition(at: 3) == 0)
    #expect(wholeBook.resumePosition(at: 0) == 0)

    let timeline = ChapterTimeline(book: book, duration: nil, embeddedMarkers: [
        .init(title: "First", start: 20), .init(title: "Second", start: 120),
    ])
    #expect(timeline.resumePosition(at: 13) == 8)
    #expect(timeline.resumePosition(at: 20) == 20)
    #expect(timeline.resumePosition(at: 119) == 114)
    #expect(timeline.resumePosition(at: 120) == 120)
    #expect(timeline.resumePosition(at: 123) == 120)
    #expect(timeline.resumePosition(at: 135) == 130)
}

@Test func chapterTimelineUsesAdjacentGroupedChapterStartsAndActualEnd() {
    let book = Book(id: UUID(), title: "Book", audioFilePath: "Audio/first.mp3", duration: 190,
                    chapters: [.init(title: "One", audioFilePath: "Audio/first.mp3", duration: 70),
                               .init(title: "Two", audioFilePath: "Audio/second.mp3", duration: 120)])
    let timeline = ChapterTimeline(book: book, duration: 192, embeddedMarkers: [])
    let first = timeline.chapter(at: 69)
    let second = timeline.chapter(at: 70)
    #expect(first.number == 1 && first.duration == 70)
    #expect(second.number == 2 && second.duration == 122)
    #expect(second.elapsed(at: 70) == 0)
    #expect(second.absolutePosition(at: 25) == 95)
    #expect(timeline.nextChapter(at: 69) == second)
    #expect(timeline.previousChapter(at: 150) == first)
    #expect(timeline.previousChapter(at: 0) == nil)
    #expect(timeline.nextChapter(at: 192) == nil)
    #expect(timeline.chapter(at: 192).elapsed(at: 192) == 122)
}

@Test func chapterTimelineResolvesUnmarkedIntroductionAndManualOverride() {
    var book = Book(id: UUID(), title: "Book", audioFilePath: "Audio/book.m4b", duration: 300)
    let embedded: [Book.ChapterMarker] = [.init(title: "Embedded", start: 0)]
    #expect(ChapterTimeline(book: book, duration: nil, embeddedMarkers: embedded).chapter(at: 10).title == "Embedded")

    book.chapterMarkers = [.init(title: "First", start: 20), .init(title: "Second", start: 120)]
    let timeline = ChapterTimeline(book: book, duration: nil, embeddedMarkers: embedded)
    #expect(timeline.chapter(at: 19).number == nil)
    #expect(timeline.chapter(at: 19).duration == 20)
    #expect(timeline.nextChapter(at: 19)?.start == 20)
    #expect(timeline.previousChapter(at: 20) == nil)
    #expect(timeline.chapter(at: 120).title == "Second")

    book.chapterMarkers = []
    let wholeBook = ChapterTimeline(book: book, duration: nil, embeddedMarkers: embedded)
    #expect(wholeBook.chapterCount == 0)
    #expect(wholeBook.chapter(at: 150).elapsed(at: 150) == 150)
    #expect(wholeBook.chapter(at: 150).duration == 300)
}

@Test func historyMergesOnlyShortOrdinaryPausesWithinOneChapter() {
    let book = Book(id: UUID(), title: "Book", audioFilePath: "Audio/book.m4b", duration: 600)
    let timeline = ChapterTimeline(book: book, duration: nil, embeddedMarkers: [
        .init(title: "First", start: 0), .init(title: "Second", start: 300),
    ])
    typealias Entry = Book.ListeningHistoryEntry
    let entries: [Entry] = [
        .init(position: 20, kind: .sessionStarted, timestamp: Date(timeIntervalSince1970: 0)),
        .init(position: 100, kind: .sessionStopped, timestamp: Date(timeIntervalSince1970: 90)),
        .init(position: 90, kind: .sessionStarted, timestamp: Date(timeIntervalSince1970: 209)),
        .init(position: 299, kind: .sessionStopped, timestamp: Date(timeIntervalSince1970: 400)),
        .init(position: 300, kind: .sessionStarted, timestamp: Date(timeIntervalSince1970: 410)),
        .init(position: 350, kind: .sessionStopped, timestamp: Date(timeIntervalSince1970: 500)),
        .init(position: 350, kind: .sessionStarted, timestamp: Date(timeIntervalSince1970: 620)),
        .init(position: 440, kind: .sleepTimerStopped, timestamp: Date(timeIntervalSince1970: 720)),
        .init(position: 430, kind: .sessionStarted, timestamp: Date(timeIntervalSince1970: 725)),
    ]
    let blocks = ListeningHistoryBlock.recentBlocks(from: Array(entries.reversed()), timeline: timeline)
    #expect(blocks.map(\.entries) == [Array(entries[8...]), Array(entries[6...7]), Array(entries[4...5]), Array(entries[0...3])])
    #expect(blocks[3].start?.position == 20)
    #expect(blocks[3].stop?.position == 299)
    #expect(blocks[1].stop?.kind == .sleepTimerStopped)
}

@Test func historyRetainsJumpDetailsAndTruncatedEvents() {
    let book = Book(id: UUID(), title: "Book", audioFilePath: "Audio/book.m4b", duration: 300)
    let timeline = ChapterTimeline(book: book, duration: nil, embeddedMarkers: [])
    typealias Entry = Book.ListeningHistoryEntry
    let date = Date(timeIntervalSince1970: 0)
    let entries: [Entry] = [
        .init(position: 20, kind: .sessionStopped, timestamp: date),
        .init(position: 20, kind: .sessionStarted, timestamp: date.addingTimeInterval(10)),
        .init(position: 40, kind: .beforeJump, timestamp: date.addingTimeInterval(30)),
        .init(position: 100, kind: .sessionStopped, timestamp: date.addingTimeInterval(50)),
        .init(position: 100, kind: .beforeJump, timestamp: date.addingTimeInterval(60)),
        .init(position: 150, kind: .sessionStarted, timestamp: date.addingTimeInterval(70)),
    ]
    let blocks = ListeningHistoryBlock.recentBlocks(from: Array(entries.reversed()), timeline: timeline)
    #expect(blocks.map(\.entries) == [Array(entries[5...]), [entries[4]], Array(entries[1...3]), [entries[0]]])
    #expect(blocks[2].start?.position == 20)
    #expect(blocks[2].stop?.position == 100)
    #expect(blocks[3].start == nil)
}
