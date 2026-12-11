import AudiobookCore
import SwiftUI

struct LibraryView: View {
    let library: LibraryStore
    let playback: PlaybackController

    @State private var creatingFolder = false
    @State private var choosingFile = false
    @State private var showingPlayer = false
    @State private var renamingBook: Book?

    var body: some View {
        NavigationStack {
            Group {
                switch library.catalog {
                case .ready(let catalog):
                    libraryContent(catalog)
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
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button {
                            creatingFolder = true
                        } label: {
                            Label("New Folder", systemImage: "folder.badge.plus")
                        }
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
                allowedContentTypes: AudioImport.supportedContentTypes
            ) { result in
                switch result {
                case .success(let url):
                    Task { await library.importBook(from: url, inspect: AudioImport.duration(of:)) }
                case .failure(let error):
                    library.reportImportFailure(error)
                }
            }
            .sheet(isPresented: $creatingFolder) {
                NewFolderView(library: library)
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
    private func libraryContent(_ catalog: LibraryCatalog) -> some View {
        if catalog.books.isEmpty, catalog.folders.isEmpty, case .idle = library.importState {
            ContentUnavailableView(
                "No audiobooks",
                systemImage: "books.vertical",
                description: Text("Import an M4B or MP3 file from Files.")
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

                ForEach(catalog.folders) { folder in
                    NavigationLink {
                        ContentUnavailableView("Empty folder", systemImage: "folder")
                            .navigationTitle(folder.name)
                    } label: {
                        Label(folder.name, systemImage: "folder")
                    }
                }

                ForEach(catalog.books) { book in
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

private struct NewFolderView: View {
    let library: LibraryStore

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var issue: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                    .submitLabel(.done)
                    .onSubmit(save)
                    .onChange(of: name) { _, _ in issue = nil }
                if let issue {
                    Text(issue)
                        .foregroundStyle(.red)
                }
            }
            .navigationTitle("New Folder")
            .navigationBarTitleDisplayMode(.inline)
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

    private func save() {
        do {
            try library.createFolder(named: name)
            dismiss()
        } catch {
            issue = error.localizedDescription
        }
    }
}
