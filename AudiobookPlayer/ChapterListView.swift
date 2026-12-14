import AudiobookCore
import Foundation
import SwiftUI

struct ChapterProgress {
    let number: Int
    let total: Int
    let title: String

    var numberLabel: Text { Text("Chapter \(number) of \(total)") }

    init?(book: Book, position: TimeInterval, duration: TimeInterval?, embeddedMarkers: [Book.ChapterMarker]) {
        if let chapters = book.chapters {
            guard let chapter = book.chapter(at: position) else { return nil }
            number = chapter.index + 1
            total = chapters.count
            title = chapters[chapter.index].title
        } else {
            let duration = PlaybackTime.knownDuration(duration)
            let markers = book.resolvedChapterMarkers(embedded: embeddedMarkers, duration: duration)
                .filter { $0.hasValidStart(duration: duration) }
                .sorted { $0.start < $1.start }
            let position = PlaybackTime.clamp(position, duration: duration)
            guard let index = markers.lastIndex(where: { $0.start <= position }) else { return nil }
            number = index + 1
            total = markers.count
            title = markers[index].title
        }
    }
}

struct ChapterListView: View {
    let bookID: UUID
    let embeddedMarkers: [Book.ChapterMarker]
    let library: LibraryStore
    let playback: PlaybackController
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .body) private var statusIconWidth: CGFloat = 24
    @State private var draft: ChapterDraft?
    @State private var assistance: Assistance?
    @State private var issue: String?

    private enum Assistance: Identifiable {
        case prompt
        case paste
        case drafts

        var id: Self { self }
    }

    private var book: Book? { library.books.first { $0.id == bookID } }
    private var playbackDuration: TimeInterval? {
        playback.selection.book?.id == bookID ? PlaybackTime.knownDuration(playback.duration) : nil
    }
    private var duration: TimeInterval? { playbackDuration ?? PlaybackTime.knownDuration(book?.duration) }

    private var markers: [Book.ChapterMarker] {
        book?.resolvedChapterMarkers(embedded: embeddedMarkers, duration: duration) ?? []
    }

    private var chapterRows: [ChapterRow] {
        let duration = duration
        let position = PlaybackTime.clamp(
            playback.selection.book?.id == bookID ? playback.position : book?.position ?? 0,
            duration: duration
        )
        var nextStart = duration
        var end = duration
        return markers.reversed().map { marker in
            guard marker.hasValidStart(duration: duration) else {
                return ChapterRow(marker: marker, end: nil, position: nil)
            }
            if marker.start != nextStart {
                end = nextStart
                nextStart = marker.start
            }
            return ChapterRow(marker: marker, end: end, position: position)
        }.reversed()
    }

    var body: some View {
        let chapterRows = chapterRows
        NavigationStack {
            List {
                if let chapters = book?.chapters {
                    groupedChapters(chapters)
                } else {
                    markerSections(chapterRows)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Chapters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $draft) { draft in
                ChapterEditorView(draft: draft, duration: duration) { marker in
                    var updated = markers
                    if let index = updated.firstIndex(where: { $0.id == marker.id }) {
                        updated[index] = marker
                    } else {
                        updated.append(marker)
                    }
                    try library.saveChapterMarkers(updated, for: bookID)
                }
            }
            .sheet(item: $assistance) { assistance in
                if let book {
                    switch assistance {
                    case .prompt:
                        ChapterPromptView(title: book.title, duration: duration, audioURL: try? library.audioURL(for: book))
                    case .paste, .drafts:
                        ChapterReviewView(book: book, library: library, playback: playback,
                                          embeddedMarkers: embeddedMarkers, startPasting: assistance == .paste)
                    }
                }
            }
            .alert("Could not delete chapter", isPresented: Binding(
                get: { issue != nil },
                set: { if !$0 { issue = nil } }
            )) {
                Button("OK", role: .cancel) { issue = nil }
            } message: {
                Text(issue ?? "")
            }
        }
    }

    private func groupedChapters(_ chapters: [Book.Chapter]) -> some View {
        var start: TimeInterval = 0
        let entries = chapters.map { chapter in
            let entry = (chapter: chapter, start: start)
            start += chapter.duration
            return entry
        }
        let currentIndex = book?.chapter(at: playback.position)?.index
        return ForEach(Array(entries.enumerated()), id: \.element.chapter.audioFilePath) { index, entry in
            Button {
                playback.jump(to: entry.start, in: bookID)
                dismiss()
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.chapter.title)
                        .font(.headline)
                    Text("Chapter \(index + 1) of \(chapters.count) · \(audiobookTime(entry.chapter.duration))")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(playbackDuration == nil)
            .accessibilityAddTraits(index == currentIndex ? .isSelected : [])
            .listRowBackground(index == currentIndex ? Color.accentColor.opacity(0.10) : nil)
        }
    }

    @ViewBuilder
    private func markerSections(_ chapterRows: [ChapterRow]) -> some View {
        Section {
            if chapterRows.isEmpty {
                Text("No chapters yet.")
                    .foregroundStyle(.secondary)
            }
            ForEach(chapterRows) { row in
                HStack(spacing: 8) {
                    Button {
                        playback.jump(to: row.marker.start, in: bookID)
                        dismiss()
                    } label: {
                        chapterLabel(row)
                    }
                    .buttonStyle(.plain)
                    .disabled(playbackDuration == nil)
                    .accessibilityLabel(row.marker.title)
                    .accessibilityValue(row.accessibilitySummary)
                    Button {
                        draft = ChapterDraft(marker: row.marker)
                    } label: {
                        Image(systemName: "pencil")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Edit \(row.marker.title)")
                }
                .listRowBackground(
                    row.state == .current
                        ? Color.accentColor.opacity(0.10).background(
                            Color(uiColor: .secondarySystemGroupedBackground)
                        )
                        : nil
                )
                .swipeActions(allowsFullSwipe: false) {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        save(markers.filter { $0.id != row.id })
                    }
                }
            }
        }

        Section {
            Button("Mark chapter here", systemImage: "mappin") {
                let position = playback.currentPosition()
                draft = ChapterDraft(title: nextTitle, start: position, duration: duration)
            }
            .disabled(playbackDuration == nil || playback.position >= (duration ?? 0))
            Button("Enter timestamp", systemImage: "clock") {
                draft = ChapterDraft(title: nextTitle)
            }
        }

        Section("Chapter assistance") {
            Button("Copy chapters prompt", systemImage: "doc.on.doc") { assistance = .prompt }
            Button("Paste chapters", systemImage: "doc.on.clipboard") { assistance = .paste }
            if let drafts = book?.chapterDrafts, !drafts.isEmpty {
                Button {
                    assistance = .drafts
                } label: {
                    Label {
                        LabeledContent("Review chapter drafts", value: String(drafts.count))
                    } icon: {
                        Image(systemName: "list.bullet.clipboard")
                    }
                }
            }
        }
    }

    private func chapterLabel(_ row: ChapterRow) -> some View {
        let statusColor = row.state == .current ? Color.accentColor : .secondary
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: row.state.symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(statusColor)
                .frame(width: statusIconWidth, height: statusIconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(row.marker.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { chapterDetails(row, statusColor: statusColor) }
                        .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 3) { chapterDetails(row, statusColor: statusColor) }
                }
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.secondary)

                if let progress = row.progress {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func chapterDetails(_ row: ChapterRow, statusColor: Color) -> some View {
        Text(row.state.label)
            .fontWeight(.semibold)
            .foregroundStyle(statusColor)
        Text(row.startLabel)
        if let durationLabel = row.durationLabel {
            Text(durationLabel)
        }
    }

    private var nextTitle: String { "Chapter \(markers.count + 1)" }

    private func save(_ markers: [Book.ChapterMarker]) {
        do {
            try library.saveChapterMarkers(markers, for: bookID)
        } catch {
            issue = error.localizedDescription
        }
    }
}

private struct ChapterRow: Identifiable {
    enum State {
        case earlier
        case current
        case ahead

        var label: String {
            switch self {
            case .earlier: String(localized: "Earlier")
            case .current: String(localized: "Current")
            case .ahead: String(localized: "Ahead")
            }
        }

        var symbol: String {
            switch self {
            case .earlier: "checkmark"
            case .current: "circle.inset.filled"
            case .ahead: "circle"
            }
        }
    }

    let marker: Book.ChapterMarker
    let end: TimeInterval?
    let state: State
    let progress: Double?

    var id: UUID { marker.id }
    var startLabel: String { String(localized: "Starts at \(audiobookTime(marker.start))") }
    var durationLabel: String? {
        end.map { String(localized: "Duration \(audiobookTime($0 - marker.start))") }
    }
    var accessibilitySummary: String {
        var parts = [state.label, startLabel]
        if let durationLabel { parts.append(durationLabel) }
        if let progress {
            let percent = progress.formatted(.percent.precision(.fractionLength(0)))
            parts.append(String(localized: "Position \(percent)"))
        }
        return parts.joined(separator: ", ")
    }

    init(marker: Book.ChapterMarker, end: TimeInterval?, position: TimeInterval?) {
        self.marker = marker
        self.end = end
        if let position, position >= marker.start {
            if let end, position >= end {
                state = .earlier
                progress = nil
            } else {
                state = .current
                progress = end.map { (position - marker.start) / ($0 - marker.start) }
            }
        } else {
            state = .ahead
            progress = nil
        }
    }
}

private struct ChapterDraft: Identifiable {
    let id: UUID
    let title: String
    let start: TimeInterval?
    let isEditing: Bool

    init(title: String, start: TimeInterval? = nil, duration: TimeInterval? = nil) {
        id = UUID()
        self.title = title
        self.start = start.flatMap { time in
            if let duration, time >= duration { return nil }
            return time
        }
        isEditing = false
    }

    init(marker: Book.ChapterMarker) {
        id = marker.id
        title = marker.title
        start = marker.start
        isEditing = true
    }

    var timestamp: String {
        guard let start else { return "" }
        let locale = Locale(identifier: "en_US_POSIX")
        if start.rounded(.down) == start {
            let pattern: Duration.TimeFormatStyle.Pattern = start >= 3600 ? .hourMinuteSecond : .minuteSecond
            return Duration.seconds(start).formatted(.time(pattern: pattern).locale(locale))
        }
        return start.formatted(.number.grouping(.never).precision(.fractionLength(0...3))
            .locale(locale))
    }
}

private struct ChapterEditorView: View {
    let draft: ChapterDraft
    let duration: TimeInterval?
    let save: (Book.ChapterMarker) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var timestamp: String
    @State private var issue: String?

    init(draft: ChapterDraft, duration: TimeInterval?, save: @escaping (Book.ChapterMarker) throws -> Void) {
        self.draft = draft
        self.duration = duration
        self.save = save
        _title = State(initialValue: draft.title)
        _timestamp = State(initialValue: draft.timestamp)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $title)
                Section {
                    TextField("Start time", text: $timestamp)
                        .keyboardType(.numbersAndPunctuation)
                        .monospacedDigit()
                } footer: {
                    Text("Enter seconds, M:SS, or H:MM:SS.")
                }
                if let issue {
                    Text(issue)
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle(draft.isEditing ? "Edit Chapter" : "New Chapter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: saveDraft)
                }
            }
        }
    }

    private func saveDraft() {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            issue = "Enter a chapter name."
            return
        }
        let input = timestamp.trimmingCharacters(in: .whitespacesAndNewlines)
        let start = input == draft.timestamp ? draft.start : ChapterTimestamp.parse(input)
        guard let start else {
            issue = "Enter a valid start time."
            return
        }
        let marker = Book.ChapterMarker(id: draft.id, title: title, start: start)
        guard marker.hasValidStart(duration: duration) else {
            issue = "Enter a start time within the audiobook."
            return
        }
        do {
            try save(marker)
            dismiss()
        } catch {
            issue = error.localizedDescription
        }
    }
}
