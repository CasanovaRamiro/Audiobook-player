import AudiobookCore
import Foundation
import SwiftUI

struct AddToBookView: View {
    enum Source {
        case standalone(UUID)
        case files(URL)
    }

    let source: Source
    let library: LibraryStore
    let playback: PlaybackController

    @Environment(\.dismiss) private var dismiss
    @State private var destinationID: UUID?
    @State private var insertionIndex: Int?
    @State private var inspection: Inspection = .checking
    @State private var review: LibraryStore.AddToBookReview?
    @State private var issue: String?
    @State private var classification: Classification = .completeBook
    @State private var chapterDestination: ChapterDestination = .newBook
    @State private var title = ""
    @State private var importTask: Task<Void, Never>?

    private enum Classification: String, CaseIterable {
        case completeBook = "Complete book"
        case chapter = "Chapter of a book"
    }

    private enum ChapterDestination: String, CaseIterable {
        case newBook = "New grouped book"
        case existingBook = "Existing grouped book"
    }

    private enum Inspection {
        case checking
        case ready(TimeInterval)
        case failed(String)
    }

    private var destinations: [Book] {
        library.books.filter(\.isGroupedMP3)
    }

    private var destination: Book? {
        destinations.first { $0.id == destinationID }
    }

    private var canReview: Bool {
        guard case .ready = inspection, let chapters = destination?.chapters, let insertionIndex else {
            return false
        }
        return (0...chapters.count).contains(insertionIndex)
    }

    private var file: URL? {
        if case .files(let file) = source { return file }
        return nil
    }

    private var isChoosingPlacement: Bool {
        file == nil || (classification == .chapter && chapterDestination == .existingBook)
    }

    private var titleForSheet: String {
        if review != nil { return file == nil ? "Review Move" : "Review Import" }
        return file == nil ? "Add to Book" : "Import MP3"
    }

    var body: some View {
        NavigationStack {
            Form {
                if let review {
                    reviewSections(review)
                } else {
                    if let file { classificationSections(file) }
                    if isChoosingPlacement {
                        if destinations.isEmpty {
                            ContentUnavailableView(
                                "No Grouped MP3 Books", systemImage: "books.vertical",
                                description: Text("Import MP3 audio as chapters to create a destination.")
                            )
                        } else {
                            placementSection
                        }
                    }
                }
            }
            .disabled(importTask != nil)
            .navigationTitle(titleForSheet)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        importTask?.cancel()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if importTask != nil {
                        ProgressView()
                    } else if let review {
                        if file == nil {
                            Button("Add Chapter", role: .destructive) { commit(review) }
                        } else {
                            Button("Import Chapter") { commit(review) }
                        }
                    } else if isChoosingPlacement {
                        if !destinations.isEmpty {
                            Button("Review", action: showReview)
                                .disabled(!canReview)
                        }
                    } else if let file {
                        Button("Import") { importNewBook(from: file) }
                            .disabled(classification == .chapter && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .task(id: isChoosingPlacement && !destinations.isEmpty) {
                if isChoosingPlacement && !destinations.isEmpty { await inspectSource() }
            }
            .onChange(of: destinationID) {
                insertionIndex = nil
            }
            .alert(titleForSheet, isPresented: Binding(
                get: { issue != nil },
                set: { if !$0 { issue = nil } }
            )) {
                Button("OK", role: .cancel) { issue = nil }
            } message: {
                Text(issue ?? "")
            }
        }
        .interactiveDismissDisabled(importTask != nil)
    }

    @ViewBuilder
    private func classificationSections(_ file: URL) -> some View {
        Section {
            Text(file.lastPathComponent)
            Picker("Import as", selection: $classification) {
                ForEach(Classification.allCases, id: \.self) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.inline)
        }

        if classification == .chapter {
            Section("Destination") {
                Picker("Book", selection: $chapterDestination) {
                    ForEach(ChapterDestination.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.inline)
                if chapterDestination == .newBook {
                    TextField("Book title", text: $title)
                }
            }
        }
    }

    private func importNewBook(from file: URL) {
        let classification = classification
        let title = title
        Task {
            switch classification {
            case .completeBook:
                await library.importBook(from: file, inspect: AudioImport.duration(of:))
            case .chapter:
                await library.importChapterBook(from: file, title: title, inspect: AudioImport.chapterDuration(of:))
            }
        }
        dismiss()
    }

    private var placementSection: some View {
        Section("Chapter Placement") {
            Picker("Book", selection: $destinationID) {
                Text("Choose a book").tag(nil as UUID?)
                ForEach(destinations) { book in
                    Text(destinationLabel(book)).tag(Optional(book.id))
                }
            }
            .pickerStyle(.navigationLink)

            if let chapters = destination?.chapters {
                Picker("Insert chapter", selection: $insertionIndex) {
                    Text("Choose a position").tag(nil as Int?)
                    ForEach(chapters.indices, id: \.self) { index in
                        Text("Before \(index + 1). \(chapters[index].title)").tag(Optional(index))
                    }
                    Text("After the last chapter").tag(Optional(chapters.count))
                }
                .pickerStyle(.navigationLink)
            }

            switch inspection {
            case .checking:
                ProgressView("Checking MP3…")
            case .ready:
                EmptyView()
            case .failed(let message):
                Text(message).foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder
    private func reviewSections(_ review: LibraryStore.AddToBookReview) -> some View {
        let chapters = review.updatedDestination.chapters ?? []
        if case .standalone(let source) = review.source {
            Section {
                Text("The standalone MP3’s title and audio become the new chapter. The standalone entry and any favorite shortcut, other metadata, custom chapter markers, drafts, and listening history will be removed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            positionSection("Standalone MP3", book: source, after: "Entry removed")
        }

        positionSection(
            "Destination", book: review.destination, after: audiobookTime(review.updatedDestination.position),
            note: progressNote(for: review)
        )

        Section("Chapter Order") {
            ForEach(chapters.indices, id: \.self) { index in
                LabeledContent {
                    if index == review.insertionIndex { Text("New chapter") }
                } label: {
                    Text("\(index + 1). \(chapters[index].title)")
                }
            }
            Button("Change Placement") { self.review = nil }
        }
    }

    private func progressNote(for review: LibraryStore.AddToBookReview) -> String {
        if review.destination.lastPlayed != nil { return "Keeps the same place in the destination audio." }
        switch review.source {
        case .standalone: return "Uses the standalone MP3’s saved position in the new chapter."
        case .files: return "Starts at the beginning of the new chapter."
        }
    }

    private func positionSection(
        _ title: LocalizedStringKey, book: Book, after: String, note: String? = nil
    ) -> some View {
        Section(title) {
            Text(book.title).font(.headline)
            LabeledContent("Saved position before", value: audiobookTime(book.position))
            LabeledContent("Saved position after", value: after)
            if let note {
                Text(note).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func destinationLabel(_ book: Book) -> String {
        guard destinations.contains(where: { $0.id != book.id && $0.title == book.title }) else { return book.title }
        var folders: [String] = []
        var nextFolder = book.folderID
        while let folder = library.folders.first(where: { $0.id == nextFolder }) {
            folders.append(folder.name)
            nextFolder = folder.parentID
        }
        let location = folders.isEmpty ? "Library" : folders.reversed().joined(separator: " / ")
        return "\(book.title) · \(location) · \(book.chapters?.first?.title ?? "") · \(audiobookTime(book.duration ?? 0))"
    }

    private func inspectSource() async {
        inspection = .checking
        do {
            let audioURL: URL
            switch source {
            case .standalone(let id):
                guard let book = library.books.first(where: { $0.id == id && $0.isStandaloneMP3 }) else {
                    throw LibraryStore.AddToBookError.invalidSelection
                }
                audioURL = try library.audioURL(for: book)
            case .files(let file):
                audioURL = file
            }
            let scoped = audioURL.startAccessingSecurityScopedResource()
            defer { if scoped { audioURL.stopAccessingSecurityScopedResource() } }
            guard let duration = try await AudioImport.chapterDuration(of: audioURL) else {
                throw LibraryStore.AddToBookError.invalidSelection
            }
            try Task.checkCancellation()
            inspection = .ready(duration)
        } catch {
            guard !Task.isCancelled else { return }
            inspection = .failed(error.localizedDescription)
        }
    }

    private func showReview() {
        guard case .ready(let duration) = inspection, let destinationID, let insertionIndex else { return }
        do {
            switch source {
            case .standalone(let id):
                review = try library.reviewAddToBook(
                    sourceID: id, destinationID: destinationID,
                    insertionIndex: insertionIndex, chapterDuration: duration
                )
            case .files(let file):
                review = try library.reviewChapterImport(
                    from: file, destinationID: destinationID,
                    insertionIndex: insertionIndex, chapterDuration: duration
                )
            }
        } catch {
            review = nil
            issue = error.localizedDescription
        }
    }

    private func commit(_ review: LibraryStore.AddToBookReview) {
        switch review.source {
        case .standalone:
            do {
                try playback.addToBook(review)
                dismiss()
            } catch {
                handleCommitError(error, review: review)
            }
        case .files:
            importTask = Task {
                defer { importTask = nil }
                do {
                    try await playback.importChapter(review)
                    dismiss()
                } catch {
                    if !Task.isCancelled { handleCommitError(error, review: review) }
                }
            }
        }
    }

    private func handleCommitError(_ error: Error, review: LibraryStore.AddToBookReview) {
        if case LibraryStore.AddToBookError.staleReview = error {
            if destination?.chapters == review.destination.chapters {
                showReview()
                if self.review != nil { issue = error.localizedDescription }
            } else {
                self.review = nil
                insertionIndex = nil
                issue = "The destination changed. Choose a position in the updated chapter order."
            }
        } else {
            issue = error.localizedDescription
        }
    }
}
