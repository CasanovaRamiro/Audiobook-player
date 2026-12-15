import AudiobookCore
import Foundation
import SwiftUI

struct PlayerView: View {
    let library: LibraryStore
    let playback: PlaybackController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutDirection) private var layoutDirection
    @GestureState private var scrubPreview: TimeInterval? = nil
    @State private var bookSheet: BookSheet?
    @State private var bookIssue: String?
    @State private var isEnteringSleepDuration = false
    @State private var sleepMinutesInput = ""
    @State private var embeddedChapters: (bookID: UUID, markers: [Book.ChapterMarker])?

    private enum BookSheet: Hashable, Identifiable {
        case metadata
        case move
        case addToBook(UUID)
        case chapters
        case history
        case bookmarks(UUID)

        var id: Self { self }
    }

    private var currentBook: Book? {
        guard let id = playback.selection.book?.id else { return nil }
        return library.books.first { $0.id == id }
    }

    var body: some View {
        let book = currentBook
        let markers = book.flatMap(chapterMarkers)
        let embeddedMarkers = embeddedChapters?.bookID == book?.id ? embeddedChapters?.markers ?? [] : []
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if let book {
                        bookHeading(book)
                    }

                    switch playback.selection {
                    case .none:
                        EmptyView()
                    case .loading:
                        ProgressView("Opening audiobook…")
                    case .ready(let selectedBook):
                        let book = book ?? selectedBook
                        VStack(alignment: .leading, spacing: 12) {
                            if let chapter = ChapterProgress(book: book, position: scrubPreview ?? playback.position,
                                                              duration: playback.duration, embeddedMarkers: embeddedMarkers) {
                                VStack(alignment: .leading, spacing: 4) {
                                    chapter.numberLabel
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Text(chapter.title)
                                        .font(.headline)
                                }
                                .accessibilityElement(children: .combine)
                            }
                            progress(markers: markers ?? [], embeddedMarkers: embeddedMarkers)
                            if book.chapters != nil || markers != nil {
                                Button {
                                    bookSheet = .chapters
                                } label: {
                                    Label("Chapters", systemImage: "list.bullet")
                                }
                                .buttonStyle(.bordered)
                            } else {
                                ProgressView("Loading chapters…")
                            }
                        }
                        VStack(spacing: 12) {
                            primaryControls
                            longerSkips
                        }
                        sleepTimerControls(embeddedMarkers: embeddedMarkers)
                        if let issue = playback.issue {
                            Text(issue)
                                .foregroundStyle(.red)
                        }
                    case .failed(_, let message):
                        Label(message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
                .frame(maxWidth: 440)
                .frame(maxWidth: .infinity)
                .padding(24)
            }
            .safeAreaInset(edge: .bottom) {
                if playback.canUndoJump {
                    Button(action: playback.undoLastJump) {
                        Label("Undo Jump", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(.bar)
                }
            }
            .navigationTitle("Player")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let book {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Menu {
                            let isFavorite = library.isFavorite(book.id)
                            Button(isFavorite ? "Unfavorite" : "Favorite") {
                                setFavorite(!isFavorite, for: book.id)
                            }
                            let isFinished = book.listeningStatus == .finished
                            Button(isFinished ? "Mark as Unfinished" : "Mark as Finished") {
                                do {
                                    try playback.setFinished(!isFinished, for: book.id)
                                } catch {
                                    bookIssue = error.localizedDescription
                                }
                            }
                            Picker("Playback Speed", selection: Binding(
                                get: { book.playbackSpeed },
                                set: { speed in
                                    do {
                                        try playback.setPlaybackSpeed(speed, for: book.id)
                                    } catch {
                                        bookIssue = error.localizedDescription
                                    }
                                }
                            )) {
                                ForEach(Book.PlaybackSpeed.allCases, id: \.self) { speed in
                                    Text(speed.multiplier.formatted() + "×").tag(speed)
                                }
                            }
                            .pickerStyle(.menu)
                            Button("Bookmarks", systemImage: "bookmark") {
                                bookSheet = .bookmarks(book.id)
                            }
                            Button("Edit Metadata") { bookSheet = .metadata }
                            if book.isStandaloneMP3 {
                                Button("Add to Book") {
                                    do {
                                        try playback.requirePausedForAddToBook(book.id)
                                        bookSheet = .addToBook(book.id)
                                    } catch {
                                        bookIssue = error.localizedDescription
                                    }
                                }
                            }
                            if library.folders.contains(where: { $0.id != book.folderID }) {
                                Button("Move to Another Folder") { bookSheet = .move }
                            }
                            if book.folderID != nil {
                                Button("Move to Library Root") { moveToRoot(book) }
                            }
                        } label: {
                            Label("Audiobook actions", systemImage: "ellipsis")
                        }
                        Button {
                            bookSheet = .history
                        } label: {
                            Label("Listening History", systemImage: "clock.arrow.circlepath")
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $bookSheet) { sheet in
                switch sheet {
                case .metadata:
                    if let book = currentBook {
                        BookMetadataEditor(book: book, playback: playback)
                    }
                case .move:
                    if let book = currentBook {
                        MoveBookView(bookID: book.id, library: library)
                    }
                case .addToBook(let sourceID):
                    AddToBookView(source: .standalone(sourceID), library: library, playback: playback)
                case .chapters:
                    if let book = currentBook {
                        ChapterListView(bookID: book.id, embeddedMarkers: embeddedChapters?.markers ?? [],
                                        library: library, playback: playback)
                    }
                case .bookmarks(let bookID):
                    BookmarksView(bookID: bookID, library: library, playback: playback)
                case .history:
                    if let book = currentBook {
                        ListeningHistoryView(bookID: book.id, library: library, playback: playback)
                    }
                }
            }
            .task(id: book?.id) {
                if let book { await loadEmbeddedChapters(for: book) }
            }
            .alert("Custom Sleep Timer", isPresented: $isEnteringSleepDuration) {
                TextField("Minutes", text: $sleepMinutesInput)
                    .keyboardType(.numberPad)
                Button("Cancel", role: .cancel) {}
                Button("Start") {
                    if let customSleepMinutes { playback.startSleepTimer(minutes: customSleepMinutes) }
                }
                .disabled(customSleepMinutes == nil)
            } message: {
                Text("Enter 1 to 1,440 minutes.")
            }
            .alert("Audiobook", isPresented: Binding(
                get: { bookIssue != nil },
                set: { if !$0 { bookIssue = nil } }
            )) {
                Button("OK", role: .cancel) { bookIssue = nil }
            } message: {
                Text(bookIssue ?? "")
            }
        }
    }

    private func chapterMarkers(for book: Book) -> [Book.ChapterMarker]? {
        guard book.chapters == nil else { return nil }
        if let saved = book.chapterMarkers { return saved }
        guard book.audioFilePath.lowercased().hasSuffix(".m4b") else { return [] }
        return embeddedChapters?.bookID == book.id ? embeddedChapters?.markers : nil
    }

    private func loadEmbeddedChapters(for book: Book) async {
        guard chapterMarkers(for: book) == nil, book.chapters == nil else { return }
        do {
            let url = try library.audioURL(for: book)
            let markers = try await AudioImport.embeddedChapters(at: url)
            try Task.checkCancellation()
            embeddedChapters = (book.id, markers.sorted { $0.start < $1.start })
        } catch {
            guard !Task.isCancelled else { return }
            embeddedChapters = (book.id, [])
            bookIssue = "Embedded chapters could not be read."
        }
    }

    private func bookHeading(_ book: Book) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            BookCoverView(book: book, library: library, size: 144, allowsPreview: true)
            Text(book.title)
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func moveToRoot(_ book: Book) {
        do {
            try library.moveBook(for: book.id, to: nil)
        } catch {
            bookIssue = error.localizedDescription
        }
    }

    private func setFavorite(_ isFavorite: Bool, for id: UUID) {
        do {
            try library.setFavorite(for: id, isFavorite: isFavorite)
        } catch {
            bookIssue = error.localizedDescription
        }
    }

    private var customSleepMinutes: Int? {
        guard let minutes = Int(sleepMinutesInput), (1...1_440).contains(minutes) else { return nil }
        return minutes
    }

    @ViewBuilder
    private func sleepTimerControls(embeddedMarkers: [Book.ChapterMarker]) -> some View {
        if let timer = playback.sleepTimer {
            VStack(spacing: 8) {
                switch timer {
                case .timed(let deadline):
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        sleepCountdown(ContinuousClock.now.duration(to: deadline) / .seconds(1))
                    }
                case .endOfChapter(let end, _):
                    Text("End of chapter")
                    sleepCountdown((end - playback.position) / (currentBook?.playbackSpeed.multiplier ?? 1))
                }
                HStack {
                    Button("Cancel", action: playback.cancelSleepTimer)
                        .accessibilityLabel("Cancel sleep timer")
                    Button("Add 5 minutes", action: playback.extendSleepTimer)
                }
                .buttonStyle(.bordered)
            }
        } else {
            Menu {
                if playback.canStartChapterSleepTimer(embeddedMarkers: embeddedMarkers) {
                    Button("End of chapter") { playback.startChapterSleepTimer(embeddedMarkers: embeddedMarkers) }
                }
                ForEach([10, 20, 30, 45, 60], id: \.self) { minutes in
                    Button("\(minutes) minutes") { playback.startSleepTimer(minutes: minutes) }
                }
                Button("Custom…") {
                    sleepMinutesInput = ""
                    isEnteringSleepDuration = true
                }
            } label: {
                Label("Sleep Timer", systemImage: "moon")
            }
            .buttonStyle(.bordered)
        }
    }

    private func sleepCountdown(_ remaining: TimeInterval) -> some View {
        let time = audiobookTime(max(0, remaining.rounded(.up)))
        return Label(time, systemImage: "moon")
            .monospacedDigit()
            .accessibilityLabel("Sleep timer remaining")
            .accessibilityValue(time)
    }

    private func progress(markers: [Book.ChapterMarker], embeddedMarkers: [Book.ChapterMarker]) -> some View {
        let position = scrubPreview ?? playback.position
        let remaining = playback.remainingTime(at: position, embeddedMarkers: embeddedMarkers)
        let bookTime = remaining.book.map { Text("\(audiobookTime($0.rounded(.up))) left in book") }
        let chapterTime = remaining.chapter.map { Text("\(audiobookTime($0.rounded(.up))) left in chapter") }
        return VStack(spacing: 0) {
            if let duration = playback.duration {
                seekBar(position: position, duration: duration, markers: markers)
            }
            HStack {
                Text(audiobookTime(position))
                Spacer()
                if let duration = playback.duration {
                    Text(audiobookTime(duration))
                }
            }
            .font(.subheadline.monospacedDigit())
            .foregroundStyle(.secondary)
            .accessibilityHidden(playback.duration != nil)

            if bookTime != nil || chapterTime != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        bookTime
                        if bookTime != nil && chapterTime != nil { Spacer(minLength: 0) }
                        chapterTime
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        bookTime
                        chapterTime
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
            }
        }
    }

    private func seekBar(position: TimeInterval, duration: TimeInterval,
                         markers: [Book.ChapterMarker]) -> some View {
        let thumbSize: CGFloat = 16
        return GeometryReader { geometry in
            let trackWidth = max(1, geometry.size.width - thumbSize)
            let offset = trackWidth * (position / duration)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.quaternary)
                    .frame(height: 6)
                    .padding(.horizontal, thumbSize / 2)
                Capsule()
                    .fill(.tint)
                    .frame(width: offset, height: 6)
                    .padding(.leading, thumbSize / 2)
                ForEach(markers.filter { $0.hasValidStart(duration: duration) }) { marker in
                    Capsule()
                        .fill(.primary.opacity(0.8))
                        .frame(width: 2, height: 12)
                        .padding(.leading, thumbSize / 2 - 1 + trackWidth * (marker.start / duration))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                Circle()
                    .fill(.tint)
                    .frame(width: thumbSize, height: thumbSize)
                    .padding(.leading, offset)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .updating($scrubPreview) { value, preview, _ in
                        guard isScrubGesture(value) else {
                            preview = nil
                            return
                        }
                        preview = scrubPosition(at: value.location.x - geometry.frame(in: .global).minX,
                                                inset: thumbSize / 2, width: trackWidth,
                                                duration: duration)
                    }
                    .onEnded { value in
                        guard isScrubGesture(value) else { return }
                        playback.seek(to: scrubPosition(at: value.location.x - geometry.frame(in: .global).minX,
                                                        inset: thumbSize / 2,
                                                        width: trackWidth, duration: duration))
                    }
            )
        }
        .frame(height: 44)
        .accessibilityElement()
        .accessibilityLabel("Listening position")
        .accessibilityValue("\(audiobookTime(position)) of \(audiobookTime(duration))")
        .accessibilityAdjustableAction { direction in
            let step = max(PlaybackTime.skipInterval, duration / 20)
            switch direction {
            case .increment: playback.skip(by: step)
            case .decrement: playback.skip(by: -step)
            @unknown default: break
            }
        }
    }

    private func isScrubGesture(_ value: DragGesture.Value) -> Bool {
        let horizontal = abs(value.translation.width)
        let vertical = abs(value.translation.height)
        return vertical < 10 || horizontal > vertical
    }

    private func scrubPosition(at x: CGFloat, inset: CGFloat, width: CGFloat, duration: TimeInterval) -> TimeInterval {
        let fraction = (x - inset) / width
        let progress = layoutDirection == .rightToLeft ? 1 - fraction : fraction
        return PlaybackTime.clamp(progress * duration, duration: duration)
    }

    private var primaryControls: some View {
        HStack(spacing: 16) {
            shortSkip("gobackward.15", by: -PlaybackTime.skipInterval,
                      accessibilityLabel: "Back 15 seconds")

            Button {
                playback.togglePlayback()
            } label: {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                    .font(.largeTitle.weight(.semibold))
                    .frame(minWidth: 68, minHeight: 68)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.circle)
            .accessibilityLabel(playback.isPlaying ? "Pause" : "Play")

            shortSkip("goforward.15", by: PlaybackTime.skipInterval,
                      accessibilityLabel: "Forward 15 seconds")
        }
    }

    private func shortSkip(_ symbol: String, by offset: TimeInterval,
                           accessibilityLabel: LocalizedStringKey) -> some View {
        Button {
            playback.skip(by: offset)
        } label: {
            Image(systemName: symbol)
                .font(.title.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(minWidth: 56, minHeight: 56)
                .background(.tint.opacity(0.12), in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }

    private var longerSkips: some View {
        let backFive = skipButton("−5 min", by: -300, accessibilityLabel: "Back 5 minutes")
        let backOne = skipButton("−1 min", by: -60, accessibilityLabel: "Back 1 minute")
        let forwardOne = skipButton("+1 min", by: 60, accessibilityLabel: "Forward 1 minute")
        let forwardFive = skipButton("+5 min", by: 300, accessibilityLabel: "Forward 5 minutes")

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                backFive
                backOne
                forwardOne
                forwardFive
            }
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    backOne
                    forwardOne
                }
                GridRow {
                    backFive
                    forwardFive
                }
            }
        }
    }

    private func skipButton(_ title: LocalizedStringKey, by offset: TimeInterval,
                            accessibilityLabel: LocalizedStringKey) -> some View {
        Button {
            playback.skip(by: offset)
        } label: {
            Text(title)
                .font(.subheadline.weight(.medium).monospacedDigit())
                .multilineTextAlignment(.center)
                .padding(.horizontal, 10)
                .frame(minWidth: 44, minHeight: 44)
                .background(.quaternary, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct ListeningHistoryView: View {
    let bookID: UUID
    let library: LibraryStore
    let playback: PlaybackController
    @Environment(\.dismiss) private var dismiss

    private var entries: [Book.ListeningHistoryEntry] {
        library.books.first { $0.id == bookID }?.listeningHistory ?? []
    }

    private var canJump: Bool {
        if case .ready(let book) = playback.selection { return book.id == bookID }
        return false
    }

    var body: some View {
        NavigationStack {
            List {
                if entries.isEmpty {
                    Text("No listening history yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(entries) { entry in
                    Button {
                        playback.jump(to: entry.position, in: bookID)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(audiobookTime(entry.position))
                                .font(.headline.monospacedDigit())
                            Text(reason(for: entry.kind))
                            Text(entry.timestamp.formatted(date: .abbreviated, time: .shortened))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canJump)
                    .accessibilityHint("Jump to this position")
                }
            }
            .navigationTitle("Listening History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func reason(for kind: Book.ListeningHistoryEntry.Kind) -> LocalizedStringKey {
        switch kind {
        case .sessionStarted: "Playback started"
        case .sessionStopped: "Playback stopped"
        case .sleepTimerStopped: "Sleep timer stopped playback"
        case .beforeJump: "Before a jump"
        }
    }
}

func audiobookTime(_ seconds: TimeInterval) -> String {
    let pattern: Duration.TimeFormatStyle.Pattern = seconds >= 3600 ? .hourMinuteSecond : .minuteSecond
    return Duration.seconds(seconds).formatted(.time(pattern: pattern))
}

private struct BookmarksView: View {
    let bookID: UUID
    let library: LibraryStore
    let playback: PlaybackController
    @Environment(\.dismiss) private var dismiss
    @State private var editing: Book.Bookmark?
    @State private var note = ""
    @State private var errorMessage: String?

    private var bookmarks: [Book.Bookmark] {
        let saved = library.books.first { $0.id == bookID }?.bookmarks ?? []
        return saved.sorted { $0.position < $1.position }
    }

    private var canBookmark: Bool {
        if case .ready(let book) = playback.selection { return book.id == bookID }
        return false
    }

    var body: some View {
        NavigationStack {
            List {
                Button("Bookmark Current Position", systemImage: "bookmark.badge.plus") {
                    startEditing(Book.Bookmark(position: playback.position))
                }
                .disabled(!canBookmark)

                if bookmarks.isEmpty {
                    Text("No bookmarks yet.")
                        .foregroundStyle(.secondary)
                }
                ForEach(bookmarks) { bookmark in
                    Button {
                        playback.jump(to: bookmark.position, in: bookID)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(audiobookTime(bookmark.position))
                                .font(.headline.monospacedDigit())
                            if let note = bookmark.note {
                                Text(note)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(!canBookmark)
                    .accessibilityHint("Jump to this bookmark")
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("Remove Bookmark", role: .destructive) {
                            update { try library.removeBookmark(bookmark.id, for: bookID) }
                        }
                        Button("Edit Note") { startEditing(bookmark) }
                            .tint(.accentColor)
                    }
                }
            }
            .navigationTitle("Bookmarks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Bookmark Note", isPresented: Binding(
                get: { editing != nil }, set: { if !$0 { editing = nil } }
            ), presenting: editing) { bookmark in
                TextField("Optional note", text: $note)
                Button("Save") {
                    let updated = Book.Bookmark(id: bookmark.id, position: bookmark.position, note: note)
                    update { try library.saveBookmark(updated, for: bookID) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { bookmark in
                Text(audiobookTime(bookmark.position))
            }
            .alert("Couldn’t update bookmarks", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func startEditing(_ bookmark: Book.Bookmark) {
        note = bookmark.note ?? ""
        editing = bookmark
    }

    private func update(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
