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

    private enum BookSheet: Identifiable {
        case rename
        case move

        var id: Self { self }
    }

    private var currentBook: Book? {
        guard let id = playback.selection.book?.id else { return nil }
        return library.books.first { $0.id == id }
    }

    var body: some View {
        let book = currentBook
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if let book {
                        bookHeading(book.title)
                    }

                    switch playback.selection {
                    case .none:
                        EmptyView()
                    case .loading:
                        ProgressView("Opening audiobook…")
                    case .ready(let book):
                        VStack(alignment: .leading, spacing: 12) {
                            if let chapters = book.chapters,
                               let chapter = book.chapter(at: scrubPreview ?? playback.position) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Chapter \(chapter.index + 1) of \(chapters.count)")
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Text(chapters[chapter.index].title)
                                        .font(.headline)
                                }
                                .accessibilityElement(children: .combine)
                            }
                            progress
                        }
                        VStack(spacing: 12) {
                            primaryControls
                            longerSkips
                        }
                        sleepTimerControls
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
            .navigationTitle("Player")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let book {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            let isFavorite = library.isFavorite(book.id)
                            Button(isFavorite ? "Unfavorite" : "Favorite") {
                                setFavorite(!isFavorite, for: book.id)
                            }
                            Button("Rename") { bookSheet = .rename }
                            if library.folders.contains(where: { $0.id != book.folderID }) {
                                Button("Move to Another Folder") { bookSheet = .move }
                            }
                            if book.folderID != nil {
                                Button("Move to Library Root") { moveToRoot(book) }
                            }
                        } label: {
                            Label("Audiobook actions", systemImage: "ellipsis")
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $bookSheet) { sheet in
                if let book = currentBook {
                    switch sheet {
                    case .rename:
                        BookRenameView(book: book, playback: playback)
                    case .move:
                        MoveBookView(bookID: book.id, library: library)
                    }
                }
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
            .alert("Could not update audiobook", isPresented: Binding(
                get: { bookIssue != nil },
                set: { if !$0 { bookIssue = nil } }
            )) {
                Button("OK", role: .cancel) { bookIssue = nil }
            } message: {
                Text(bookIssue ?? "")
            }
        }
    }

    private func bookHeading(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "book.closed")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.tint)
                .frame(width: 48, height: 48)
                .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            Text(title)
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
    private var sleepTimerControls: some View {
        if let deadline = playback.sleepDeadline {
            VStack(spacing: 8) {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let seconds = max(0, (ContinuousClock.now.duration(to: deadline) / .seconds(1)).rounded(.up))
                    Label(audiobookTime(seconds), systemImage: "moon")
                        .monospacedDigit()
                        .accessibilityLabel("Sleep timer remaining")
                        .accessibilityValue(audiobookTime(seconds))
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

    private var progress: some View {
        let position = scrubPreview ?? playback.position
        return VStack(spacing: 0) {
            if let duration = playback.duration {
                seekBar(position: position, duration: duration)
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
        }
    }

    private func seekBar(position: TimeInterval, duration: TimeInterval) -> some View {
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

func audiobookTime(_ seconds: TimeInterval) -> String {
    let pattern: Duration.TimeFormatStyle.Pattern = seconds >= 3600 ? .hourMinuteSecond : .minuteSecond
    return Duration.seconds(seconds).formatted(.time(pattern: pattern))
}
