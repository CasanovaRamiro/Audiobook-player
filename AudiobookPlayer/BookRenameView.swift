import AudiobookCore
import Foundation
import SwiftUI
import UIKit

struct BookMetadataEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: BookMetadata
    @State private var issue: String?

    private let book: Book
    private let playback: PlaybackController

    init(book: Book, playback: PlaybackController) {
        self.book = book
        self.playback = playback
        _draft = State(initialValue: book.metadata)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(BookMetadata.Field.allCases, id: \.self) { field in
                        if field == .description {
                            TextField(field.label, text: text(for: field), axis: .vertical)
                                .lineLimit(3...8)
                        } else {
                            TextField(field.label, text: text(for: field))
                        }
                    }
                }
                Section {
                    NavigationLink("Copy metadata prompt") {
                        MetadataPromptPreview(prompt: metadataPrompt)
                    }
                    NavigationLink("Paste metadata response") {
                        MetadataResponseEditor(draft: $draft)
                    }
                } header: {
                    Text("External AI")
                }
                if let issue {
                    Text(issue)
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle("Edit Metadata")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: draft) { _, _ in issue = nil }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
            }
        }
    }

    private var metadataPrompt: String {
        let details = draft.normalized
        var knownDetails = BookMetadata.Field.allCases.compactMap { field in
            details[field].map { "\(field.label): \($0)" }
        }
        if let seconds = PlaybackTime.knownDuration(playback.duration ?? book.duration) {
            knownDetails.append("Audiobook duration: \(audiobookTime(seconds))")
        }
        let context = knownDetails.isEmpty ? "No details provided." : knownDetails.joined(separator: "\n")
        return """
        Identify the audiobook using the details below and suggest accurate metadata. Match the narrator and duration to the recording when possible. Use null for unknown or uncertain values. Write a short, spoiler-free description when you can identify the book.

        Return one JSON object using the keys below. Values must be strings or null. Use JSON escapes for line breaks inside strings.

        {"title": null, "author": null, "narrator": null, "series": null, "description": null}

        Known details
        \(context)
        """
    }

    private func text(for field: BookMetadata.Field) -> Binding<String> {
        Binding(
            get: { draft[field] ?? "" },
            set: { draft[field] = $0 }
        )
    }

    private func save() {
        do {
            try playback.saveBookMetadata(draft, for: book.id)
            dismiss()
        } catch {
            issue = error.localizedDescription
        }
    }
}

private struct MetadataPromptPreview: View {
    let prompt: String
    @State private var copied = false

    var body: some View {
        Form {
            Section {
                Text(prompt)
                    .textSelection(.enabled)
            } footer: {
                Text("You can paste this prompt into an external AI tool.")
            }
            Button(copied ? "Copied. Copy again" : "Copy prompt") {
                UIPasteboard.general.string = prompt
                copied = true
            }
        }
        .navigationTitle("Metadata Prompt")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct MetadataResponseEditor: View {
    @Binding var draft: BookMetadata
    @Environment(\.dismiss) private var dismiss
    @State private var response = ""
    @State private var suggestions: BookMetadata?
    @State private var issue: String?

    var body: some View {
        Group {
            if let suggestions {
                MetadataSuggestionsView(current: draft.normalized, suggested: suggestions) { selected in
                    for field in selected {
                        draft[field] = suggestions[field]
                    }
                    dismiss()
                } editResponse: {
                    self.suggestions = nil
                }
            } else {
                Form {
                    Section {
                        PasteButton(payloadType: String.self) { items in
                            if let response = items.first { self.response = response }
                        }
                        TextEditor(text: $response)
                            .frame(minHeight: 140)
                            .accessibilityLabel("Metadata response")
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .onChange(of: response) { _, _ in issue = nil }
                    } header: {
                        Text("JSON Response")
                    } footer: {
                        Text("Paste the JSON returned by the external AI.")
                    }
                    if let issue {
                        Text(issue)
                            .foregroundStyle(.red)
                    }
                    Button("Review suggestions") { review() }
                        .disabled(response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .navigationTitle(suggestions == nil ? "Paste Metadata" : "Review Suggestions")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func review() {
        do {
            suggestions = try BookMetadata.parseResponse(response)
        } catch {
            issue = "Paste one JSON object with title, author, narrator, series, and description as text or null."
        }
    }
}

private struct MetadataSuggestionsView: View {
    let current: BookMetadata
    let suggested: BookMetadata
    let apply: (Set<BookMetadata.Field>) -> Void
    let editResponse: () -> Void
    @State private var selected: Set<BookMetadata.Field>

    init(
        current: BookMetadata,
        suggested: BookMetadata,
        apply: @escaping (Set<BookMetadata.Field>) -> Void,
        editResponse: @escaping () -> Void
    ) {
        self.current = current
        self.suggested = suggested
        self.apply = apply
        self.editResponse = editResponse
        _selected = State(initialValue: Set(BookMetadata.Field.allCases.filter {
            current[$0] == nil && suggested[$0] != nil
        }))
    }

    var body: some View {
        Form {
            ForEach(BookMetadata.Field.allCases, id: \.self) { field in
                Section {
                    if let value = suggested[field], value != current[field] {
                        Toggle(isOn: selection(for: field)) {
                            comparison(for: field, suggestedValue: value)
                        }
                        .accessibilityLabel("Apply suggested \(field.label.lowercased())")
                        .accessibilityValue("Current: \(current[field] ?? "Empty"). Suggested: \(value)")
                    } else {
                        comparison(for: field, suggestedValue: suggested[field] == nil ? "No suggestion" : "Unchanged")
                    }
                } header: {
                    Text(field.label)
                }
            }
            Section {
                Button("Apply selected fields") { apply(selected) }
                    .disabled(selected.isEmpty)
                Button("Edit pasted response", action: editResponse)
            } footer: {
                Text("Review the applied values in the editor, then tap Save to keep them.")
            }
        }
    }

    private func comparison(for field: BookMetadata.Field, suggestedValue: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Current: \(current[field] ?? "Empty")")
                .foregroundStyle(.secondary)
            Text("Suggested: \(suggestedValue)")
        }
    }

    private func selection(for field: BookMetadata.Field) -> Binding<Bool> {
        Binding(
            get: { selected.contains(field) },
            set: { isSelected in
                if isSelected {
                    selected.insert(field)
                } else {
                    selected.remove(field)
                }
            }
        )
    }
}
