import AudiobookCore
import Foundation
import SwiftUI

struct ChapterListView: View {
    let bookID: UUID
    let embeddedMarkers: [Book.ChapterMarker]
    let library: LibraryStore
    let playback: PlaybackController
    @Environment(\.dismiss) private var dismiss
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
    private var duration: TimeInterval? { playbackDuration ?? book?.duration }

    private var markers: [Book.ChapterMarker] {
        book?.resolvedChapterMarkers(embedded: embeddedMarkers, duration: duration) ?? []
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if markers.isEmpty {
                        Text("No chapters yet.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(markers) { marker in
                        HStack {
                            Button {
                                playback.jump(to: marker.start, in: bookID)
                                dismiss()
                            } label: {
                                HStack {
                                    Text(marker.title)
                                    Spacer()
                                    Text(audiobookTime(marker.start))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(playbackDuration == nil)
                            Button {
                                draft = ChapterDraft(marker: marker)
                            } label: {
                                Image(systemName: "pencil")
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Edit \(marker.title)")
                        }
                        .swipeActions(allowsFullSwipe: false) {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                save(markers.filter { $0.id != marker.id })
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

    private var nextTitle: String { "Chapter \(markers.count + 1)" }

    private func save(_ markers: [Book.ChapterMarker]) {
        do {
            try library.saveChapterMarkers(markers, for: bookID)
        } catch {
            issue = error.localizedDescription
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
