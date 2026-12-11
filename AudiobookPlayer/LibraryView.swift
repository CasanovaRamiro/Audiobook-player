import AudiobookCore
import Foundation
import SwiftUI

struct LibraryView: View {
    let library: LibraryStore
    let playback: PlaybackController

    @State private var creatingFolder = false
    @State private var choosingFile = false
    @State private var bookAction: BookAction?
    @State private var renamingFolder: Folder?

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
            .navigationDestination(for: UUID.self) { folderID in
                FolderView(folderID: folderID, library: library, show: show, renamingFolder: $renamingFolder)
            }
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
                NewFolderView(library: library, parentID: nil)
            }
        }
        .sheet(item: $renamingFolder) { folder in
            FolderRenameView(folder: folder, library: library)
        }
        .sheet(item: $bookAction) { action in
            switch action {
            case .open:
                PlayerView(playback: playback)
            case .rename(let book):
                BookRenameView(book: book, playback: playback)
            case .move(let book):
                MoveBookView(book: book, library: library) {
                    bookAction = nil
                }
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

                ForEach(catalog.folders.filter { $0.parentID == nil }) { folder in
                    FolderRow(folder: folder) { renamingFolder = folder }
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
    let folderID: UUID
    let library: LibraryStore
    let show: (BookAction) -> Void
    @Binding var renamingFolder: Folder?

    @State private var creatingFolder = false

    var body: some View {
        let folders = library.folders
        let folder = folders.first { $0.id == folderID }
        let children = folders.filter { $0.parentID == folderID }
        let books = library.books.filter { $0.folderID == folderID }
        Group {
            if children.isEmpty, books.isEmpty {
                ContentUnavailableView("Empty folder", systemImage: "folder")
            } else {
                List {
                    ForEach(children) { child in
                        FolderRow(folder: child) { renamingFolder = child }
                    }
                    ForEach(books) { book in
                        BookRow(book: book, show: show)
                    }
                }
            }
        }
        .navigationTitle(folder?.name ?? "")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    creatingFolder = true
                } label: {
                    Label("New Folder", systemImage: "folder.badge.plus")
                }
            }
        }
        .sheet(isPresented: $creatingFolder) {
            NewFolderView(library: library, parentID: folderID)
        }
    }
}

private struct FolderRow: View {
    let folder: Folder
    let rename: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            FolderLink(folder: folder)
            Spacer()
            Button(action: rename) {
                Image(systemName: "pencil")
                    .foregroundStyle(.tint)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Rename folder \(folder.name)")
        }
    }
}

private struct FolderLink: View {
    let folder: Folder

    var body: some View {
        NavigationLink(value: folder.id) {
            Label(folder.name, systemImage: "folder")
        }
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
    let close: () -> Void

    @State private var issue: String?

    var body: some View {
        NavigationStack {
            destinationList(in: nil)
                .navigationDestination(for: UUID.self) { folderID in
                    if let folder = library.folders.first(where: { $0.id == folderID }) {
                        destinationList(in: folder)
                    }
                }
        }
    }

    private func destinationList(in folder: Folder?) -> some View {
        let folders = library.folders.filter { $0.parentID == folder?.id }
        return List {
            if let issue {
                Text(issue)
                    .foregroundStyle(.red)
            }
            if let folder {
                Section {
                    destination("Move Here", systemImage: "folder", folderID: folder.id)
                } header: {
                    Text(folderPath(to: folder))
                }
            } else {
                destination("Move to Library Root", systemImage: "books.vertical", folderID: nil)
            }
            if !folders.isEmpty {
                Section("Folders") {
                    ForEach(folders) { child in
                        FolderLink(folder: child)
                    }
                }
            }
        }
        .navigationTitle(folder?.name ?? "Move Audiobook")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Cancel", action: close)
            }
        }
    }

    private func folderPath(to folder: Folder) -> String {
        let folders = library.folders
        var names = [folder.name]
        var parentID = folder.parentID
        while let id = parentID, let parent = folders.first(where: { $0.id == id }) {
            names.append(parent.name)
            parentID = parent.parentID
        }
        return names.reversed().joined(separator: " / ")
    }

    private func destination(_ name: String, systemImage: String, folderID: UUID?) -> some View {
        let isCurrent = folderID == book.folderID
        return Button {
            do {
                try library.moveBook(for: book.id, to: folderID)
                close()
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

private struct FolderRenameView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var issue: String?

    private let folderID: UUID
    private let library: LibraryStore

    init(folder: Folder, library: LibraryStore) {
        folderID = folder.id
        self.library = library
        _name = State(initialValue: folder.name)
    }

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
            .navigationTitle("Rename Folder")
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
            try library.renameFolder(for: folderID, to: name)
            dismiss()
        } catch {
            issue = error.localizedDescription
        }
    }
}

private struct NewFolderView: View {
    let library: LibraryStore
    let parentID: UUID?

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
            try library.createFolder(named: name, in: parentID)
            dismiss()
        } catch {
            issue = error.localizedDescription
        }
    }
}
