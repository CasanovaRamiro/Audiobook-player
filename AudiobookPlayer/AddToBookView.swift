import AudiobookCore
import Foundation
import SwiftUI

struct AddToBookView: View {
    let sourceID: UUID
    let library: LibraryStore
    let playback: PlaybackController

    @Environment(\.dismiss) private var dismiss
    @State private var destinationID: UUID?
    @State private var insertionIndex: Int?
    @State private var inspection: Inspection = .checking
    @State private var review: LibraryStore.AddToBookReview?
    @State private var issue: String?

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

    var body: some View {
        NavigationStack {
            Form {
                if let review {
                    reviewSections(review)
                } else if destinations.isEmpty {
                    ContentUnavailableView(
                        "No Grouped MP3 Books", systemImage: "books.vertical",
                        description: Text("Import two or more MP3 files as chapters to create a destination.")
                    )
                } else {
                    placementSection
                }
            }
            .navigationTitle(review == nil ? "Add to Book" : "Review Move")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let review {
                        Button("Add Chapter", role: .destructive) { commit(review) }
                    } else if !destinations.isEmpty {
                        Button("Review", action: showReview)
                            .disabled(!canReview)
                    }
                }
            }
            .task(id: destinations.isEmpty) {
                if !destinations.isEmpty { await inspectSource() }
            }
            .onChange(of: destinationID) {
                insertionIndex = nil
            }
            .alert("Add to Book", isPresented: Binding(
                get: { issue != nil },
                set: { if !$0 { issue = nil } }
            )) {
                Button("OK", role: .cancel) { issue = nil }
            } message: {
                Text(issue ?? "")
            }
        }
    }

    private var placementSection: some View {
        Section("Destination") {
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
        Section {
            Text("The standalone MP3’s title and audio become the new chapter. The standalone entry and any favorite shortcut, other metadata, custom chapter markers, drafts, and listening history will be removed.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }

        positionSection("Standalone MP3", book: review.source, after: "Entry removed")
        positionSection(
            "Destination", book: review.destination, after: audiobookTime(review.updatedDestination.position),
            note: review.destination.lastPlayed == nil
                ? "Uses the standalone MP3’s saved position in the new chapter."
                : "Keeps the same place in the destination audio."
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
            guard let source = library.books.first(where: { $0.id == sourceID && $0.isStandaloneMP3 }),
                  let duration = try await AudioImport.chapterDuration(of: library.audioURL(for: source)) else {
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
            review = try library.reviewAddToBook(
                sourceID: sourceID, destinationID: destinationID,
                insertionIndex: insertionIndex, chapterDuration: duration
            )
        } catch {
            review = nil
            issue = error.localizedDescription
        }
    }

    private func commit(_ review: LibraryStore.AddToBookReview) {
        do {
            try playback.addToBook(review)
            dismiss()
        } catch LibraryStore.AddToBookError.staleReview {
            if destination?.chapters == review.destination.chapters {
                showReview()
                if self.review != nil { issue = LibraryStore.AddToBookError.staleReview.localizedDescription }
            } else {
                self.review = nil
                insertionIndex = nil
                issue = "The destination changed. Choose a position in the updated chapter order."
            }
        } catch {
            issue = error.localizedDescription
        }
    }
}
