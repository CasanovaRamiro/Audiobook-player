import AudiobookCore
import Foundation
import SwiftUI
import UIKit

struct ChapterPromptView: View {
    let title: String
    let duration: TimeInterval?
    let audioURL: URL?
    @Environment(\.dismiss) private var dismiss
    @State private var narrator: String?
    @State private var edition: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Narrator", text: Binding(get: { narrator ?? "" }, set: { narrator = $0 }),
                              prompt: Text("Optional"))
                    TextField("Edition", text: Binding(get: { edition ?? "" }, set: { edition = $0 }),
                              prompt: Text("Optional"))
                } header: {
                    Text("Recording details")
                } footer: {
                    Text("These details are used only in this prompt.")
                }

                Section("Prompt preview") {
                    Text(prompt)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                }
                Button("Copy Chapters Prompt", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = prompt
                    dismiss()
                }
            }
            .navigationTitle("Chapters Prompt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task {
                guard let audioURL else { return }
                let details = await AudioImport.recordingDetails(at: audioURL)
                guard !Task.isCancelled else { return }
                narrator = narrator ?? details.narrator
                edition = edition ?? details.edition
            }
        }
    }

    private var prompt: String {
        var details = ["Title: \(title)"]
        if let narrator = narrator?.trimmingCharacters(in: .whitespacesAndNewlines), !narrator.isEmpty {
            details.append("Narrator: \(narrator)")
        }
        if let edition = edition?.trimmingCharacters(in: .whitespacesAndNewlines), !edition.isEmpty {
            details.append("Edition: \(edition)")
        }
        if let duration = PlaybackTime.knownDuration(duration) {
            let time = Duration.seconds(duration).formatted(.time(pattern: .hourMinuteSecond)
                .locale(Locale(identifier: "en_US_POSIX")))
            details.append("Recording duration: \(time)")
        }
        return """
        Find chapters for this exact single-file audiobook recording. Use these recording details to identify the release:

        \(details.joined(separator: "\n"))

        Return one line per chapter in playback order using this format:
        start | title | source

        Use seconds, M:SS, or H:MM:SS for the time from the start of the audio. Provide a source for each title or timestamp where available. Leave an unverified start or missing source blank, keeping both pipe separators. Only use timestamps supported for this specific recording. Do not guess, transfer times from another edition, or estimate from page counts or duration.

        Return chapter lines only. Do not include a header, Markdown table, or commentary. Keep pipe characters out of field values.
        """
    }
}

struct ChapterReviewView: View {
    let bookID: UUID
    let library: LibraryStore
    let playback: PlaybackController
    let embeddedMarkers: [Book.ChapterMarker]
    @Environment(\.dismiss) private var dismiss
    @State private var suggestions: [ChapterSuggestion]
    @State private var confirmed: Set<ChapterSuggestion> = []
    @State private var isPasting: Bool
    @State private var response = ""
    @State private var replacing = false
    @State private var confirmsReplacement = false
    @State private var issue: String?

    init(book: Book, library: LibraryStore, playback: PlaybackController,
         embeddedMarkers: [Book.ChapterMarker], startPasting: Bool) {
        bookID = book.id
        self.library = library
        self.playback = playback
        self.embeddedMarkers = embeddedMarkers
        _suggestions = State(initialValue: book.chapterDrafts ?? [])
        _isPasting = State(initialValue: startPasting)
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
            if isPasting {
                pasteForm
            } else {
                reviewForm
            }
        }
    }

    private var pasteForm: some View {
        Form {
            Section {
                TextEditor(text: $response)
                    .frame(minHeight: 180)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Chapter response")
            } header: {
                Text("Response")
            } footer: {
                Text("Paste one chapter per line in the format start | title | source. Leave unknown start times blank.")
            }
            if let issue {
                Text(issue).foregroundStyle(.red)
            }
        }
        .navigationTitle("Paste Chapters")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    if suggestions.isEmpty {
                        dismiss()
                    } else {
                        response = ""
                        issue = nil
                        isPasting = false
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Review", action: parseResponse)
                    .disabled(response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var reviewForm: some View {
        let review = ChapterSuggestionReview(suggestions, confirmed: confirmed, duration: duration,
                                             keeping: replacing ? [] : markers)
        return Form {
            Section {
                if review.rows.isEmpty {
                    Text("No chapter suggestions.")
                        .foregroundStyle(.secondary)
                }
                ForEach(review.rows) { row in
                    NavigationLink {
                        ChapterSuggestionEditor(suggestion: row.suggestion, duration: duration,
                                                isConfirmed: confirmed.contains(row.suggestion)) { updated, verified in
                            update(row.suggestion, with: updated, verified: verified)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.suggestion.unparsedLine
                                 ?? (row.suggestion.title.isEmpty ? "Unnamed chapter" : row.suggestion.title))
                                .lineLimit(2)
                            if !row.suggestion.timestamp.isEmpty {
                                Text(row.suggestion.timestamp)
                                    .font(.subheadline.monospacedDigit())
                            }
                            Text(row.status.label)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Button("Paste More", systemImage: "doc.on.clipboard") { isPasting = true }
            } header: {
                Text("Suggested chapters")
            } footer: {
                Text("Tap a chapter to edit it, check its source, or confirm its start time against this recording.")
            }

            Section {
                if !markers.isEmpty {
                    Toggle("Replace Existing Chapters", isOn: $replacing)
                }
                Button(applyTitle(review.readyCount), role: replacing ? .destructive : nil) {
                    if replacing { confirmsReplacement = true } else { apply() }
                }
                .disabled(review.readyCount == 0)
                Button("Save Drafts", action: saveDrafts)
                    .disabled(suggestions.isEmpty && (book?.chapterDrafts ?? []).isEmpty)
            } footer: {
                Text("Applying saves the other entries as drafts.")
            }
            if let issue {
                Text(issue).foregroundStyle(.red)
            }
        }
        .navigationTitle("Review Chapters")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
        }
        .alert("Replace Existing Chapters?", isPresented: $confirmsReplacement) {
            Button("Cancel", role: .cancel) {}
            Button("Replace Chapters", role: .destructive, action: apply)
        } message: {
            Text("This removes the audiobook’s current chapter markers and applies the confirmed chapters.")
        }
    }

    private func parseResponse() {
        let pasted = ChapterSuggestion.parse(response)
        guard !pasted.isEmpty else {
            issue = "Paste at least one chapter line."
            return
        }
        suggestions.append(contentsOf: pasted)
        response = ""
        issue = nil
        isPasting = false
    }

    private func update(_ current: ChapterSuggestion, with replacement: ChapterSuggestion?, verified: Bool) {
        guard let index = suggestions.firstIndex(where: { $0.id == current.id }) else { return }
        confirmed.remove(current)
        if let replacement {
            suggestions[index] = replacement
            if verified { confirmed.insert(replacement) }
        } else {
            suggestions.remove(at: index)
        }
    }

    private func applyTitle(_ count: Int) -> String {
        switch count {
        case 0: "Apply Chapters"
        case 1: "Apply 1 Chapter"
        default: "Apply \(count) Chapters"
        }
    }

    private func apply() {
        do {
            try library.applyChapterSuggestions(suggestions, confirmed: confirmed, replacing: replacing,
                                                embeddedMarkers: embeddedMarkers, playbackDuration: playbackDuration,
                                                for: bookID)
            playback.chapterMarkersDidChange(for: bookID)
            dismiss()
        } catch {
            issue = error.localizedDescription
        }
    }

    private func saveDrafts() {
        do {
            try library.saveChapterDrafts(suggestions, for: bookID)
            dismiss()
        } catch {
            issue = error.localizedDescription
        }
    }
}

private struct ChapterSuggestionEditor: View {
    let suggestion: ChapterSuggestion
    let duration: TimeInterval?
    let save: (ChapterSuggestion?, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var timestamp: String
    @State private var title: String
    @State private var source: String
    @State private var confirmed: ChapterSuggestion?

    init(suggestion: ChapterSuggestion, duration: TimeInterval?, isConfirmed: Bool,
         save: @escaping (ChapterSuggestion?, Bool) -> Void) {
        self.suggestion = suggestion
        self.duration = duration
        self.save = save
        _timestamp = State(initialValue: suggestion.timestamp)
        _title = State(initialValue: suggestion.title)
        _source = State(initialValue: suggestion.source)
        _confirmed = State(initialValue: isConfirmed ? suggestion : nil)
    }

    private var edited: ChapterSuggestion {
        let row = ChapterSuggestion(id: suggestion.id, timestamp: timestamp, title: title, source: source)
        if suggestion.unparsedLine != nil, row.timestamp.isEmpty, row.title.isEmpty, row.source.isEmpty {
            return suggestion
        }
        return row
    }

    var body: some View {
        let editorStatus = ChapterSuggestionReview([edited], confirmed: Set([confirmed].compactMap { $0 }),
                                                   duration: duration).rows[0].status
        Form {
            if let line = suggestion.unparsedLine {
                Section("Original text") {
                    Text(line)
                        .textSelection(.enabled)
                }
            }
            Section {
                TextField("Chapter name", text: $title)
                TextField("Start time", text: $timestamp)
                    .keyboardType(.numbersAndPunctuation)
                    .monospacedDigit()
                TextField("Source", text: $source, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } footer: {
                Text("Enter seconds, M:SS, or H:MM:SS. Leave an unknown start time blank.")
            }

            Section {
                switch editorStatus {
                case .unconfirmed:
                    Button("Confirm Timestamp", systemImage: "checkmark.circle") {
                        confirmed = edited
                    }
                case .ready:
                    Button("Clear Timestamp Confirmation", systemImage: "checkmark.circle.fill") {
                        confirmed = nil
                    }
                default:
                    Text(editorStatus.label)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("Confirm after checking this start time against the recording or a reliable source for this edition.")
            }

            Section {
                Button("Remove from Review", role: .destructive) {
                    save(nil, false)
                    dismiss()
                }
            }
        }
        .navigationTitle("Edit Suggestion")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: edited) { confirmed = nil }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    save(edited, confirmed == edited)
                    dismiss()
                }
            }
        }
    }
}

private extension ChapterSuggestionReview.Status {
    var label: String {
        switch self {
        case .malformed: "Repair this line or remove it"
        case .missingTitle: "Needs a chapter name"
        case .untimed: "No start time"
        case .invalidTimestamp: "Invalid start time"
        case .unknownDuration: "Audiobook duration is unavailable"
        case .outOfRange: "Start time is outside this audiobook"
        case .duplicateStart: "Shares a start time with another suggestion"
        case .existingStart: "An existing chapter starts here"
        case .unconfirmed: "Needs timestamp confirmation"
        case .ready: "Confirmed"
        }
    }
}
