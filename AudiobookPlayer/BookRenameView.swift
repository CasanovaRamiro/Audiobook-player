import AudiobookCore
import Foundation
import SwiftUI

struct BookRenameView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var issue: String?

    private let bookID: UUID
    private let playback: PlaybackController

    init(book: Book, playback: PlaybackController) {
        bookID = book.id
        self.playback = playback
        _title = State(initialValue: book.title)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $title)
                    .submitLabel(.done)
                    .onSubmit(saveTitle)
                    .onChange(of: title) { _, _ in issue = nil }
                if let issue {
                    Text(issue)
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle("Rename Audiobook")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: saveTitle)
                }
            }
        }
    }

    private func saveTitle() {
        do {
            try playback.renameBook(for: bookID, to: title)
            dismiss()
        } catch {
            issue = error.localizedDescription
        }
    }
}
