import AVFoundation
import AudiobookCore
import Foundation
import MediaPlayer
import Observation

@MainActor
@Observable
final class PlaybackController {
    enum Selection {
        case none
        case loading(Book)
        case ready(Book)
        case failed(Book, String)

        var book: Book? {
            switch self {
            case .none: nil
            case .loading(let book), .ready(let book), .failed(let book, _): book
            }
        }
    }

    enum SleepTimer {
        case timed(ContinuousClock.Instant)
        case endOfChapter(end: TimeInterval)
    }

    private struct PendingSeek {
        let id = UUID()
        var startsPlayback = false
        let resumeTarget: TimeInterval?
    }

    private struct UndoJump {
        let bookID: UUID
        let entry: Book.ListeningHistoryEntry
        let deadline: ContinuousClock.Instant
    }

    private enum PlaybackSession {
        case whenReady
        case starting
        case listening
    }

    private enum SeekTarget {
        case absolute(TimeInterval)
        case relative(TimeInterval)
    }

    private static let majorJumpDistance: TimeInterval = 30

    private(set) var selection: Selection = .none
    private(set) var position: TimeInterval = 0
    private(set) var duration: TimeInterval?
    private(set) var isPlaying = false
    private(set) var issue: String?
    private(set) var sleepTimer: SleepTimer?
    private var undoJump: UndoJump?
    private(set) var embeddedMarkers: [Book.ChapterMarker] = []
    private(set) var isLoadingEmbeddedMarkers = false
    private(set) var embeddedChapterIssue: String?

    func chapterTimeline(for book: Book) -> ChapterTimeline {
        let isSelected = selection.book?.id == book.id
        return ChapterTimeline(book: book, duration: isSelected ? duration : book.duration,
                               embeddedMarkers: isSelected ? embeddedMarkers : [])
    }

    private var selectedBook: Book? {
        guard let book = selection.book else { return nil }
        return library.books.first { $0.id == book.id } ?? book
    }

    private var chapterTimeline: ChapterTimeline? { selectedBook.map(chapterTimeline(for:)) }

    var canJumpToPreviousChapter: Bool { chapterTimeline?.previousChapter(at: position) != nil }
    var canJumpToNextChapter: Bool { chapterTimeline?.nextChapter(at: position) != nil }

    var canUndoJump: Bool { undoJump != nil }

    private let library: LibraryStore
    private let player = AVPlayer()
    @ObservationIgnored private var itemID = UUID()
    @ObservationIgnored private var openingTask: Task<Void, Never>?
    @ObservationIgnored private var embeddedChaptersTask: Task<Void, Never>?
    @ObservationIgnored private var publishedChapter: ChapterSpan?
    @ObservationIgnored private var sleepTimerTask: Task<Void, Never>?
    @ObservationIgnored private var chapterFadeObservation: Any?
    @ObservationIgnored private var pendingSeek: PendingSeek?
    @ObservationIgnored private var pausedAt: Date?
    @ObservationIgnored private var playbackSession: PlaybackSession?
    @ObservationIgnored private var unsavedHistory: [UUID: [Book.ListeningHistoryEntry]] = [:]
    @ObservationIgnored private var unsavedCompletions: Set<UUID> = []
    @ObservationIgnored private var undoJumpTask: Task<Void, Never>?
    @ObservationIgnored private var reachedPlaybackEnd = false
    @ObservationIgnored private var didSeekToBookEnd = false
    @ObservationIgnored private var nextSave = ContinuousClock.now
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var rateObservation: NSKeyValueObservation?
    @ObservationIgnored private var timeObservation: Any?
    @ObservationIgnored private var endObservation: (any NSObjectProtocol)?
    @ObservationIgnored private var commands: [(command: MPRemoteCommand, target: Any)] = []

    private static let sleepFadeDuration: Duration = .seconds(5)

    init(library: LibraryStore) {
        self.library = library
        timeObservation = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 600),
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePosition() }
        }
        rateObservation = player.observe(\.timeControlStatus, options: .new) { @Sendable [weak self] _, _ in
            Task { @MainActor in self?.playbackStatusChanged() }
        }
        registerRemoteCommands()
        setRemoteCommandsEnabled(false)
    }

    isolated deinit {
        sleepTimerTask?.cancel()
        undoJumpTask?.cancel()
        openingTask?.cancel()
        embeddedChaptersTask?.cancel()
        if let timeObservation { player.removeTimeObserver(timeObservation) }
        if let chapterFadeObservation { player.removeTimeObserver(chapterFadeObservation) }
        if let endObservation { NotificationCenter.default.removeObserver(endObservation) }
        for (command, target) in commands {
            command.removeTarget(target)
        }
    }

    func open(_ book: Book, startPlaying: Bool = false) {
        if selection.book?.id == book.id {
            switch selection {
            case .ready:
                if startPlaying {
                    play()
                } else if playbackSession == .whenReady {
                    playbackSession = nil
                }
                return
            case .loading:
                playbackSession = startPlaying ? .whenReady : nil
                return
            case .none, .failed:
                break
            }
        }

        if isPlaying {
            pause()
        } else if pendingSeek != nil || issue != nil {
            saveProgress()
        }
        load(book, startPlaying: startPlaying)
    }

    func prepareForLibraryRestore() {
        saveProgress()
        resetPlayer()
        cancelSleepTimer()
        unsavedHistory.removeAll()
        selection = .none
    }

    func requirePausedForAddToBook(_ sourceID: UUID) throws {
        guard selection.book?.id == sourceID, !isPlaying, pendingSeek == nil, playbackSession == nil else {
            throw AddToBookPlaybackError()
        }
    }

    func addToBook(_ review: LibraryStore.AddToBookReview) throws {
        guard case .standalone(let source) = review.source else { throw LibraryStore.AddToBookError.invalidSelection }
        try requirePausedForAddToBook(source.id)
        let destination = try library.addToBook(review)
        unsavedHistory[source.id] = nil
        load(destination, startPlaying: false)
    }

    func importChapter(_ review: LibraryStore.AddToBookReview) async throws {
        let destinationID = review.destination.id
        let destination = try await library.importChapter(review, inspect: AudioImport.chapterDuration(of:)) {
            if selection.book?.id == destinationID, isPlaying || pendingSeek != nil || playbackSession != nil {
                throw ChapterImportPlaybackError()
            }
        }
        if selection.book?.id == destinationID {
            load(destination, startPlaying: false)
        }
    }

    private struct ChapterImportPlaybackError: LocalizedError {
        var errorDescription: String? { "Pause the destination book and try again." }
    }

    private struct AddToBookPlaybackError: LocalizedError {
        var errorDescription: String? { "Pause the standalone MP3 and try again." }
    }

    private func load(_ book: Book, startPlaying: Bool) {
        resetPlayer()
        playbackSession = startPlaying ? .whenReady : nil
        selection = .loading(book)
        player.defaultRate = Float(book.playbackSpeed.multiplier)
        position = book.position
        pausedAt = book.pausedAt
        duration = book.duration

        do {
            let urls = try library.audioURLs(for: book)
            guard urls.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) else {
                fail(book, message: "A saved audio file is missing. Import the audiobook again from Files.")
                return
            }
            if let url = urls.first, book.chapters == nil {
                install(AVPlayerItem(url: url))
                if book.chapterMarkers == nil, url.pathExtension.lowercased() == "m4b" {
                    loadEmbeddedChapters(at: url)
                }
            } else {
                openChapters(urls)
            }
        } catch {
            fail(book, message: error.localizedDescription)
        }
    }

    private func loadEmbeddedChapters(at url: URL) {
        let openingID = itemID
        isLoadingEmbeddedMarkers = true
        embeddedChaptersTask = Task { [weak self] in
            do {
                let markers = try await AudioImport.embeddedChapters(at: url)
                    .sorted { $0.start < $1.start }
                try Task.checkCancellation()
                guard let self, self.itemID == openingID else { return }
                self.embeddedMarkers = markers
            } catch {
                guard let self, self.itemID == openingID, !Task.isCancelled else { return }
                self.embeddedChapterIssue = "Embedded chapters could not be read."
            }
            guard let self, self.itemID == openingID else { return }
            self.isLoadingEmbeddedMarkers = false
            self.embeddedChaptersTask = nil
            if let bookID = self.selection.book?.id { self.chapterMarkersDidChange(for: bookID) }
        }
    }

    func chapterMarkersDidChange(for bookID: UUID) {
        guard case .ready(let book) = selection, book.id == bookID else { return }
        refreshPosition()
        retargetChapterSleepTimer(at: position)
        updateNowPlaying()
    }

    private func openChapters(_ urls: [URL]) {
        let openingID = itemID
        openingTask = Task { [weak self] in
            do {
                let item = try await Self.chapterItem(for: urls)
                guard let self, self.itemID == openingID else { return }
                self.openingTask = nil
                self.install(item)
            } catch {
                guard let self, self.itemID == openingID, let book = self.selection.book else { return }
                self.fail(book, message: error.localizedDescription)
            }
        }
    }

    private static func chapterItem(for urls: [URL]) async throws -> AVPlayerItem {
        let composition = AVMutableComposition(urlAssetInitializationOptions: [
            AVURLAssetPreferPreciseDurationAndTimingKey: true,
        ])
        guard let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ChapterPlaybackError()
        }
        for url in urls {
            try Task.checkCancellation()
            let chapter = try await AudioImport.chapterAudio(at: url)
            try Task.checkCancellation()
            try withExtendedLifetime(chapter.asset) {
                // An invalid start time appends at the end of the track.
                try track.insertTimeRange(chapter.range, of: chapter.track, at: .invalid)
            }
        }
        return AVPlayerItem(asset: composition)
    }

    private func install(_ item: AVPlayerItem) {
        let observedID = itemID
        statusObservation = item.observe(\.status, options: [.initial, .new]) { @Sendable [weak self] _, _ in
            Task { @MainActor in self?.itemStatusChanged(id: observedID) }
        }
        endObservation = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishPlayback(id: observedID) }
        }
        player.replaceCurrentItem(with: item)
    }

    private struct ChapterPlaybackError: LocalizedError {
        var errorDescription: String? { "The audiobook’s chapters could not be opened." }
    }

    func togglePlayback() {
        if isPlaying { pause() } else { play() }
    }

    func startSleepTimer(minutes: Int) {
        setSleepDeadline(.now + .seconds(minutes * 60))
    }

    var canStartChapterSleepTimer: Bool { futureChapterEnd(at: position) != nil }

    func startChapterSleepTimer() {
        refreshPosition()
        guard let end = futureChapterEnd(at: position) else { return }
        cancelSleepTimer()
        setChapterSleepTimer(end: end)
    }

    func extendSleepTimer() {
        expireSleepTimerIfNeeded()
        switch sleepTimer {
        case .timed(let deadline):
            setSleepDeadline(deadline + .seconds(5 * 60))
        case .endOfChapter:
            startSleepTimer(minutes: 5)
        case nil:
            break
        }
    }

    func cancelSleepTimer() {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        if case .endOfChapter = sleepTimer {
            player.currentItem?.forwardPlaybackEndTime = .invalid
            if let chapterFadeObservation { player.removeTimeObserver(chapterFadeObservation) }
            chapterFadeObservation = nil
        }
        sleepTimer = nil
        player.volume = 1
    }

    func expireSleepTimerIfNeeded() {
        guard case .timed(let deadline) = sleepTimer, deadline <= .now else { return }
        if case .ready = selection, pendingSeek != nil {
            pendingSeek = nil
            player.currentItem?.cancelPendingSeeks()
            if !isPlaying { saveProgress() }
        }
        pause(recording: .sleepTimerStopped)
        cancelSleepTimer()
    }

    private func futureChapterEnd(at position: TimeInterval) -> TimeInterval? {
        guard case .ready = selection, let chapter = chapterTimeline?.chapter(at: position),
              chapter.number != nil, let end = chapter.end, end > position else { return nil }
        return end
    }

    private func setChapterSleepTimer(end: TimeInterval) {
        sleepTimer = .endOfChapter(end: end)
        if pendingSeek == nil {
            player.currentItem?.forwardPlaybackEndTime = CMTime(seconds: end, preferredTimescale: 1_000_000)
        }
        if chapterFadeObservation == nil {
            chapterFadeObservation = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateSleepFade() }
            }
        }
        updateSleepFade()
    }

    private func retargetChapterSleepTimer(at position: TimeInterval) {
        guard case .endOfChapter = sleepTimer else { return }
        guard let end = futureChapterEnd(at: position) else {
            cancelSleepTimer()
            return
        }
        setChapterSleepTimer(end: end)
    }

    private func setSleepDeadline(_ deadline: ContinuousClock.Instant) {
        cancelSleepTimer()
        sleepTimer = .timed(deadline)
        sleepTimerTask = Task { [weak self] in
            var nextUpdate = deadline - Self.sleepFadeDuration
            do {
                while true {
                    try await Task.sleep(until: nextUpdate, tolerance: .zero, clock: .continuous)
                    try Task.checkCancellation()
                    let now = ContinuousClock.now
                    if now >= deadline {
                        self?.expireSleepTimerIfNeeded()
                        return
                    }
                    self?.updateSleepFade()
                    nextUpdate = min(deadline, now + .milliseconds(100))
                }
            } catch {
                return
            }
        }
    }

    private var sleepVolume: Float {
        let remaining: Duration
        switch sleepTimer {
        case .timed(let deadline):
            remaining = ContinuousClock.now.duration(to: deadline)
        case .endOfChapter(let end):
            let currentTime = player.currentTime().seconds
            guard currentTime.isFinite else { return 1 }
            remaining = .seconds((end - currentTime) / Double(player.defaultRate))
        case nil:
            return 1
        }
        return Float(min(1, max(0, remaining / Self.sleepFadeDuration)))
    }

    private func updateSleepFade() {
        guard player.timeControlStatus == .playing else { return }
        if case .endOfChapter = sleepTimer, pendingSeek != nil { return }
        player.volume = sleepVolume
    }

    func skip(by offset: TimeInterval) {
        seekToSelectedPosition(.relative(offset), minimumHistoryDistance: Self.majorJumpDistance)
    }

    func jumpToPreviousChapter() {
        refreshPosition()
        guard let chapter = chapterTimeline?.previousChapter(at: position), let book = selection.book else { return }
        jump(to: chapter.start, in: book.id)
    }

    func jumpToNextChapter() {
        refreshPosition()
        guard let chapter = chapterTimeline?.nextChapter(at: position), let book = selection.book else { return }
        jump(to: chapter.start, in: book.id)
    }

    private func seekInPublishedChapter(to elapsed: TimeInterval) {
        guard let chapter = publishedChapter else { return }
        seek(to: chapter.absolutePosition(at: elapsed))
    }

    func seek(to position: TimeInterval) {
        guard duration != nil else { return }
        seekToSelectedPosition(.absolute(position), minimumHistoryDistance: Self.majorJumpDistance)
    }

    func jump(to position: TimeInterval, in bookID: UUID) {
        guard selection.book?.id == bookID else { return }
        seekToSelectedPosition(.absolute(position), minimumHistoryDistance: 0)
    }

    func undoLastJump() {
        guard let undoJump else { return }
        clearUndoJump()
        guard undoJump.bookID == selection.book?.id, .now < undoJump.deadline else { return }
        seekToSelectedPosition(.absolute(undoJump.entry.position), minimumHistoryDistance: nil)
    }

    private func seekToSelectedPosition(_ target: SeekTarget, minimumHistoryDistance: TimeInterval?) {
        guard case .ready(let book) = selection else { return }
        refreshPosition()
        let requestedPosition = switch target {
        case .absolute(let destination): destination
        case .relative(let offset): position + offset
        }
        let destination = PlaybackTime.clamp(requestedPosition, duration: duration)
        let fromTime = CMTime(seconds: position, preferredTimescale: 600)
        let toTime = CMTime(seconds: destination, preferredTimescale: 600)

        if fromTime == toTime {
            if pausedAt != nil {
                pausedAt = nil
                seekCurrentItem(to: destination)
            }
            return
        }

        if let minimumHistoryDistance, abs(destination - position) >= minimumHistoryDistance {
            recordPlaybackStart(for: book.id)
            let entry = Book.ListeningHistoryEntry(position: position, kind: .beforeJump)
            guard saveProgress(for: book.id, beforeJump: entry) else { return }
            offerUndoJump(for: book.id, entry: entry)
        }

        pausedAt = nil
        seekCurrentItem(to: destination)
    }

    private func offerUndoJump(for bookID: UUID, entry: Book.ListeningHistoryEntry) {
        undoJumpTask?.cancel()
        let deadline = ContinuousClock.now + .seconds(10)
        undoJump = UndoJump(bookID: bookID, entry: entry, deadline: deadline)
        undoJumpTask = Task { [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard !Task.isCancelled, self?.undoJump?.entry.id == entry.id else { return }
            self?.clearUndoJump()
        }
    }

    private func clearUndoJump() {
        undoJumpTask?.cancel()
        undoJumpTask = nil
        undoJump = nil
    }

    func currentPosition() -> TimeInterval {
        refreshPosition()
        return position
    }

    func saveBookMetadata(_ metadata: BookMetadata, for id: UUID) throws {
        let book = try library.saveBookMetadata(metadata, for: id)
        guard selection.book?.id == id else { return }

        switch selection {
        case .none:
            break
        case .loading:
            selection = .loading(book)
        case .ready:
            selection = .ready(book)
            refreshPosition()
            updateNowPlaying()
        case .failed(_, let message):
            selection = .failed(book, message)
        }
    }

    func setPlaybackSpeed(_ speed: Book.PlaybackSpeed, for id: UUID) throws {
        try library.setPlaybackSpeed(speed, for: id)
        guard selection.book?.id == id else { return }
        refreshPosition()
        let rate = Float(speed.multiplier)
        player.defaultRate = rate
        if isPlaying, player.rate != 0 {
            player.rate = rate
        }
        updateSleepFade()
        updateNowPlaying()
    }

    func setFinished(_ isFinished: Bool, for id: UUID) throws {
        try library.setFinished(for: id, isFinished: isFinished)
        unsavedCompletions.remove(id)
    }

    func saveProgress() {
        guard case .ready(let book) = selection else { return }
        refreshPosition()
        recordPlaybackStart(for: book.id)
        saveProgress(for: book.id)
    }

    private func recordPlaybackStart(for bookID: UUID) {
        guard playbackSession == .starting, player.timeControlStatus == .playing || reachedPlaybackEnd else { return }
        playbackSession = .listening
        unsavedHistory[bookID, default: []].append(.init(position: position, kind: .sessionStarted))
    }

    @discardableResult
    private func saveProgress(for bookID: UUID, beforeJump: Book.ListeningHistoryEntry? = nil) -> Bool {
        var history = unsavedHistory[bookID] ?? []
        if let beforeJump { history.append(beforeJump) }
        nextSave = .now.advanced(by: .seconds(5))
        do {
            try library.saveProgress(
                for: bookID, position: position, duration: duration ?? 0,
                pausedAt: pausedAt, updateLastPlayed: history.contains { $0.kind == .sessionStarted },
                historyEntries: history, finishedPlayback: unsavedCompletions.contains(bookID)
            )
            unsavedHistory[bookID] = nil
            unsavedCompletions.remove(bookID)
            issue = nil
            return true
        } catch {
            issue = beforeJump == nil ? "Listening progress could not be saved."
                : "Listening history could not be saved. Try the jump again."
            return false
        }
    }

    private func itemStatusChanged(id: UUID) {
        guard id == itemID, let item = player.currentItem, let book = selection.book else { return }
        if item.status == .failed {
            if isPlaying { pause() } else { saveProgress() }
            fail(book, message: item.error?.localizedDescription ?? "This audiobook could not be played.")
            return
        }
        guard item.status == .readyToPlay, case .loading = selection, pendingSeek == nil else { return }
        duration = PlaybackTime.knownDuration(item.duration.seconds) ?? book.duration
        position = PlaybackTime.clamp(book.position, duration: duration)
        if position > 0 {
            seekCurrentItem(to: position)
        } else {
            markReady(book)
        }
    }

    private func markReady(_ book: Book) {
        selection = .ready(book)
        setRemoteCommandsEnabled(true)
        updateNowPlaying()
        if playbackSession == .whenReady { play() }
    }

    private func seekCurrentItem(to requestedPosition: TimeInterval, resumingPause: Bool = false) {
        guard let item = player.currentItem else { return }
        let destination = PlaybackTime.clamp(requestedPosition, duration: duration)
        var request = PendingSeek(startsPlayback: pendingSeek?.startsPlayback ?? false,
                                  resumeTarget: resumingPause ? destination : nil)
        if case .endOfChapter = sleepTimer {
            request.startsPlayback = isPlaying
            player.pause()
            item.forwardPlaybackEndTime = .invalid
        }
        pendingSeek = request
        reachedPlaybackEnd = false
        if !resumingPause { position = destination }
        let requestedTime = CMTime(seconds: destination, preferredTimescale: 600)
        let itemEnd = item.duration
        let hasItemEnd = PlaybackTime.knownDuration(itemEnd.seconds) != nil
        // AVPlayer can report an end after the seek callback clears pendingSeek.
        didSeekToBookEnd = duration.map { destination >= $0 } == true || (hasItemEnd && requestedTime >= itemEnd)
        let time = didSeekToBookEnd && hasItemEnd ? itemEnd : requestedTime
        let requestID = request.id
        item.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { @Sendable [weak self] finished in
            Task { @MainActor in self?.finishSeek(requestID, finished: finished) }
        }
    }

    private func finishSeek(_ request: UUID, finished: Bool) {
        guard let seek = pendingSeek, seek.id == request else { return }
        pendingSeek = nil
        if !finished { didSeekToBookEnd = false }
        switch selection {
        case .loading(let book):
            if finished {
                markReady(book)
            } else {
                fail(book, message: "The saved listening position could not be restored.")
            }
        case .ready:
            if let resumeTarget = seek.resumeTarget {
                if finished {
                    position = resumeTarget
                    pausedAt = nil
                } else {
                    player.pause()
                    isPlaying = false
                    playbackSession = nil
                }
            }
            if !finished, seek.resumeTarget == nil { refreshPosition(afterFailedSeek: true) }
            retargetChapterSleepTimer(at: position)
            if seek.startsPlayback, isPlaying, !didSeekToBookEnd {
                saveProgress()
                startPlayer()
            } else if isPlaying, didSeekToBookEnd || player.timeControlStatus == .paused {
                pause()
            } else {
                saveProgress()
            }
            if !finished { issue = "The audiobook could not move to that position." }
            updateNowPlaying()
        case .none, .failed:
            break
        }
    }

    private func play() {
        expireSleepTimerIfNeeded()
        guard case .ready = selection, !isPlaying else { return }
        playbackSession = nil
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)
        } catch {
            issue = "Audio playback could not start. Try again."
            return
        }

        refreshPosition()
        let atBookEnd = didSeekToBookEnd || duration.map { position >= $0 } == true
        if pausedAt != nil {
            player.pause()
            let target = atBookEnd ? 0 : chapterTimeline?.resumePosition(at: position) ?? position
            seekCurrentItem(to: target, resumingPause: true)
        } else if pendingSeek == nil {
            if atBookEnd {
                seekCurrentItem(to: 0)
            } else if reachedPlaybackEnd {
                seekCurrentItem(to: position)
            }
        }

        issue = nil
        isPlaying = true
        nextSave = .now.advanced(by: .seconds(5))
        if pendingSeek != nil {
            pendingSeek?.startsPlayback = true
        } else {
            startPlayer()
        }
        updateNowPlaying()
    }

    private func startPlayer() {
        player.volume = sleepVolume
        if playbackSession != .listening { playbackSession = .starting }
        player.play()
        if player.timeControlStatus == .playing { saveProgress() }
    }

    private func pause(recording reason: Book.ListeningHistoryEntry.Kind = .sessionStopped) {
        guard case .ready(let book) = selection, isPlaying else { return }
        refreshPosition()
        recordPlaybackStart(for: book.id)
        player.pause()
        if pendingSeek?.resumeTarget != nil {
            pendingSeek = nil
            player.currentItem?.cancelPendingSeeks()
            retargetChapterSleepTimer(at: position)
        }
        pendingSeek?.startsPlayback = false
        refreshPosition()
        isPlaying = false
        pausedAt = pausedAt ?? .now
        if playbackSession == .listening {
            unsavedHistory[book.id, default: []].append(.init(position: position, kind: reason))
        }
        playbackSession = nil
        saveProgress(for: book.id)
        updateNowPlaying()
    }

    private func playbackStatusChanged() {
        guard case .ready = selection else { return }
        if !isPlaying || pendingSeek?.resumeTarget != nil, player.timeControlStatus != .paused {
            player.pause()
        }
        if isPlaying, pendingSeek == nil, player.timeControlStatus == .paused {
            if reachedChapterSleepEnd {
                finishPlayback(id: itemID)
            } else {
                pause()
            }
        } else {
            if playbackSession == .starting, player.timeControlStatus == .playing {
                saveProgress()
            }
            updateNowPlaying()
        }
    }

    private var reachedChapterSleepEnd: Bool {
        guard case .endOfChapter(let end) = sleepTimer else { return false }
        let currentTime = pausedAt == nil ? player.currentTime().seconds : position
        return currentTime >= end - 0.001
    }

    private func finishPlayback(id: UUID) {
        guard id == itemID, case .ready(let book) = selection, pendingSeek == nil,
              !reachedPlaybackEnd, !didSeekToBookEnd else { return }
        let observedTime = player.currentTime().seconds
        let currentTime = pausedAt == nil ? observedTime : position
        let itemDuration = PlaybackTime.knownDuration(player.currentItem?.duration.seconds)
            ?? PlaybackTime.knownDuration(duration)
        let reason: Book.ListeningHistoryEntry.Kind
        let bookEnd: TimeInterval?
        if case .endOfChapter(let end) = sleepTimer, reachedChapterSleepEnd {
            reason = .sleepTimerStopped
            bookEnd = itemDuration.flatMap { end >= $0 ? $0 : nil }
            position = end
        } else {
            guard let end = itemDuration ?? PlaybackTime.knownDuration(observedTime),
                  currentTime >= end - 0.001 else { return }
            reason = .sessionStopped
            bookEnd = end
        }
        if let bookEnd {
            duration = bookEnd
            position = bookEnd
            unsavedCompletions.insert(book.id)
        }
        reachedPlaybackEnd = true
        if isPlaying {
            pause(recording: reason)
        } else {
            saveProgress()
            updateNowPlaying()
        }
        if case .endOfChapter = sleepTimer { cancelSleepTimer() }
    }

    private func fail(_ book: Book, message: String) {
        resetPlayer()
        selection = .failed(book, message)
    }

    private func resetPlayer() {
        itemID = UUID()
        openingTask?.cancel()
        openingTask = nil
        embeddedChaptersTask?.cancel()
        embeddedChaptersTask = nil
        embeddedMarkers = []
        isLoadingEmbeddedMarkers = false
        embeddedChapterIssue = nil
        publishedChapter = nil
        pendingSeek = nil
        pausedAt = nil
        playbackSession = nil
        clearUndoJump()
        reachedPlaybackEnd = false
        didSeekToBookEnd = false
        statusObservation = nil
        if let endObservation { NotificationCenter.default.removeObserver(endObservation) }
        endObservation = nil
        player.pause()
        if case .endOfChapter = sleepTimer { cancelSleepTimer() }
        player.currentItem?.cancelPendingSeeks()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        issue = nil
        setRemoteCommandsEnabled(false)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func refreshPosition(afterFailedSeek: Bool = false) {
        guard pendingSeek == nil, !reachedPlaybackEnd, pausedAt == nil || afterFailedSeek else { return }
        let time = player.currentTime().seconds
        if time.isFinite { position = PlaybackTime.clamp(time, duration: duration) }
    }

    private func updatePosition() {
        guard case .ready = selection, pendingSeek == nil else { return }
        refreshPosition()
        if isPlaying, .now >= nextSave { saveProgress() }
        if chapterTimeline?.chapter(at: position) != publishedChapter { updateNowPlaying() }
    }

    private func updateNowPlaying() {
        guard case .ready = selection, let book = selectedBook else { return }
        let timeline = chapterTimeline(for: book)
        let chapter = timeline.chapter(at: position)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: book.title,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: chapter.elapsed(at: position),
            MPNowPlayingInfoPropertyPlaybackRate: player.rate,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: player.defaultRate,
        ]
        if timeline.chapterCount > 0 {
            info[MPMediaItemPropertyTitle] = chapter.number.map { "Chapter \($0) · \(chapter.title)" } ?? chapter.title
            info[MPMediaItemPropertyArtist] = book.title
        }
        if let duration = chapter.duration { info[MPMediaItemPropertyPlaybackDuration] = duration }
        publishedChapter = chapter
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func registerRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        let interval = PlaybackTime.skipInterval
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: interval)]
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: interval)]
        center.previousTrackCommand.isEnabled = false
        center.nextTrackCommand.isEnabled = false
        register(center.playCommand) { $0.play() }
        register(center.pauseCommand) { $0.pause() }
        register(center.togglePlayPauseCommand) { $0.togglePlayback() }
        register(center.skipBackwardCommand) { $0.skip(by: -interval) }
        register(center.skipForwardCommand) { $0.skip(by: interval) }
        let positionCommand = center.changePlaybackPositionCommand
        let target = positionCommand.addTarget { @Sendable [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let elapsed = event.positionTime
            Task { @MainActor in self?.seekInPublishedChapter(to: elapsed) }
            return .success
        }
        commands.append((positionCommand, target))
    }

    private func register(
        _ command: MPRemoteCommand,
        action: @escaping @MainActor @Sendable (PlaybackController) -> Void
    ) {
        let target = command.addTarget { @Sendable [weak self] _ in
            Task { @MainActor in
                if let self { action(self) }
            }
            return .success
        }
        commands.append((command, target))
    }

    private func setRemoteCommandsEnabled(_ enabled: Bool) {
        for (command, _) in commands { command.isEnabled = enabled }
    }
}
