import AudiobookCore
import Foundation
import SwiftUI

struct LibraryView: View {
    let library: LibraryStore
    let playback: PlaybackController

    @State private var creatingFolder = false
    @State private var choosingFile = false
    @State private var bookAction: BookAction?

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
        }
        .sheet(item: $bookAction) { action in
            switch action {
            case .open:
                PlayerView(playback: playback)
            case .rename(let book):
                BookRenameView(book: book, playback: playback)
            case .move(let book):
                MoveBookView(book: book, library: library)
            }
        }
    }

    private func show(_ action: BookAction) {
        if case .open(let book) = action {
            playback.open(book)
        }
        bookAction = action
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
                        FolderView(folder: folder, library: library, show: show)
                    } label: {
                        Label(folder.name, systemImage: "folder")
                    }
                }

                ForEach(catalog.books.filter { $0.folderID == nil }) { book in
                    BookRow(book: book, show: show)
                }
            }
        }
    }
}

private enum BookAction: Identifiable {
    case open(Book)
    case rename(Book)
    case move(Book)

    var id: UUID {
        switch self {
        case .open(let book), .rename(let book), .move(let book): book.id
        }
    }
}

private struct FolderView: View {
    let folder: Folder
    let library: LibraryStore
    let show: (BookAction) -> Void

    var body: some View {
        let books = library.books.filter { $0.folderID == folder.id }
        Group {
            if books.isEmpty {
                ContentUnavailableView("Empty folder", systemImage: "folder")
            } else {
                List(books) { book in
                    BookRow(book: book, show: show)
                }
            }
        }
        .navigationTitle(folder.name)
    }
}

private struct BookRow: View {
    let book: Book
    let show: (BookAction) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button {
                show(.open(book))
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
                show(.rename(book))
            } label: {
                Image(systemName: "pencil")
                    .foregroundStyle(.tint)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Rename \(book.title)")

            Button {
                show(.move(book))
            } label: {
                Image(systemName: "folder")
                    .foregroundStyle(.tint)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Move \(book.title)")
        }
        .buttonStyle(.plain)
    }
}

private struct MoveBookView: View {
    let book: Book
    let library: LibraryStore

    @Environment(\.dismiss) private var dismiss
    @State private var issue: String?

    var body: some View {
        NavigationStack {
            List {
                if let issue {
                    Text(issue)
                        .foregroundStyle(.red)
                }
                destination("Library Root", systemImage: "books.vertical", folderID: nil)
                if !library.folders.isEmpty {
                    Section("Folders") {
                        ForEach(library.folders) { folder in
                            destination(folder.name, systemImage: "folder", folderID: folder.id)
                        }
                    }
                }
            }
            .navigationTitle("Move Audiobook")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func destination(_ name: String, systemImage: String, folderID: UUID?) -> some View {
        let isCurrent = folderID == book.folderID
        return Button {
            do {
                try library.moveBook(for: book.id, to: folderID)
                dismiss()
            } catch {
                issue = error.localizedDescription
            }
        } label: {
            HStack {
                Label(name, systemImage: systemImage)
                if isCurrent {
                    Spacer()
                    Text("Current")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .disabled(isCurrent)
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
