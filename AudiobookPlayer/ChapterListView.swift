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
    @State private var issue: String?

    private var book: Book? { library.books.first { $0.id == bookID } }
    private var duration: TimeInterval? { playback.duration ?? book?.duration }

    private var markers: [Book.ChapterMarker] {
        book?.chapterMarkers ?? embeddedMarkers.filter { $0.hasValidStart(duration: duration) }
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
                                playback.seek(to: marker.start)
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
                            .disabled(playback.duration == nil)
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
                    .disabled(playback.duration == nil || playback.position >= (duration ?? 0))
                    Button("Enter timestamp", systemImage: "clock") {
                        draft = ChapterDraft(title: nextTitle)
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
        let start = input == draft.timestamp ? draft.start : Self.parseTime(input)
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

    private static func parseTime(_ input: String) -> TimeInterval? {
        let parts = input.split(separator: ":", omittingEmptySubsequences: false)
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
