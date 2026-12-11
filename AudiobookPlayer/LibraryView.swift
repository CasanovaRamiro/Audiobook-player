import AudiobookCore
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    let library: LibraryStore
    let playback: PlaybackController

    @State private var choosingFile = false
    @State private var showingPlayer = false
    @State private var renamingBook: Book?

    var body: some View {
        NavigationStack {
            Group {
                switch library.catalog {
                case .ready(let books):
                    libraryContent(books)
                case .unavailable:
                    ContentUnavailableView(
                        "Library unavailable",
                        systemImage: "exclamationmark.triangle",
                        description: Text("The catalog could not be opened. Try reopening the app.")
                    )
                }
            }
            .navigationTitle("Audiobooks")
            .toolbar {
                if case .ready = library.catalog {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            choosingFile = true
                        } label: {
                            Label("Import audiobook", systemImage: "plus")
                        }
                        .disabled(isImporting)
                    }
                }
            }
            .fileImporter(
                isPresented: $choosingFile,
                allowedContentTypes: [UTType(filenameExtension: "m4b", conformingTo: .audio) ?? .audio]
            ) { result in
                switch result {
                case .success(let url):
                    Task { await library.importBook(from: url, inspect: AudioImport.duration(of:)) }
                case .failure(let error):
                    library.reportImportFailure(error)
                }
            }
            .sheet(isPresented: $showingPlayer) {
                PlayerView(playback: playback)
            }
            .sheet(item: $renamingBook) { book in
                BookRenameView(book: book, playback: playback)
            }
        }
    }

    private var isImporting: Bool {
        if case .importing = library.importState { return true }
        return false
    }

    @ViewBuilder
    private func libraryContent(_ books: [Book]) -> some View {
        if books.isEmpty, case .idle = library.importState {
            ContentUnavailableView(
                "No audiobooks",
                systemImage: "books.vertical",
                description: Text("Import an M4B from Files.")
            )
        } else {
            List {
                switch library.importState {
                case .idle:
                    EmptyView()
                case .importing:
                    ProgressView("Importing audiobook…")
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }

                ForEach(books) { book in
                    HStack(spacing: 8) {
                        Button {
                            playback.open(book)
                            showingPlayer = true
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(book.title)
                                if book.position > 0 {
                                    Text("Saved at \(audiobookTime(book.position))")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }

                        Button {
                            renamingBook = book
                        } label: {
                            Image(systemName: "pencil")
                                .foregroundStyle(.tint)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Rename \(book.title)")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
