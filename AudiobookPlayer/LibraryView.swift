import AudiobookCore
import CoreTransferable
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct LibraryView: View {
    let library: LibraryStore
    let playback: PlaybackController
    @Binding var appearance: AppAppearance
    @AppStorage(PlaybackController.smartRewindKey) private var smartRewindEnabled = false

    @State private var creatingFolder = false
    @State private var choosingFile = false
    @State private var showingStorageManager = false
    @State private var showingListeningDashboard = false
    @State private var importMode: ImportMode = .single
    @State private var chapterSelection: ChapterSelection?
    @State private var mp3Selection: MP3Selection?
    @State private var showingPlayer = false
    @State private var showingQueue = false
    @State private var showingCollections = false
    @State private var renamingFolder: Folder?
    @State private var listeningStatus: Book.ListeningStatus?

    @State private var pendingRestore: URL?
    @State private var confirmingRestore = false
    @State private var backupBusy = false
    @State private var backupNotice: String?
    @State private var exportingBackup = false
    @State private var backupFolder: URL?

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
                FolderView(folderID: folderID, library: library, show: show,
                           renamingFolder: $renamingFolder, listeningStatus: $listeningStatus)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        if case .ready = library.catalog {
                            Button("Up Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
                                showingQueue = true
                            }
                            Button("Series & Collections", systemImage: "books.vertical") {
                                showingCollections = true
                            }
                        }
                        Toggle("Smart Rewind", isOn: $smartRewindEnabled)
                        Section("Library Backup") {
                            if case .ready = library.catalog {
                                Button("Export Backup…") { exportBackup() }
                                    .disabled(isImporting || backupBusy)
                            }
                            Button("Restore Backup…") { chooseFiles(for: .backup) }
                                .disabled(isImporting || backupBusy)
                        }
                        Button {
                            showingStorageManager = true
                        } label: {
                            Label("Storage Manager", systemImage: "internaldrive")
                        }
                        Button {
                            showingListeningDashboard = true
                        } label: {
                            Label("Listening Dashboard", systemImage: "chart.bar.xaxis")
                        }
                        Section("Appearance") {
                            Picker("Appearance", selection: $appearance) {
                                ForEach(AppAppearance.allCases, id: \.self) { option in
                                    Text(option.title).tag(option)
                                }
                            }
                            .pickerStyle(.inline)
                        }
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
                if case .ready = library.catalog {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        ListeningStatusFilter(selection: $listeningStatus)
                        SelectLibraryBooksButton(library: library, folderID: nil, status: listeningStatus)
                        Button {
                            creatingFolder = true
                        } label: {
                            Label("New Folder", systemImage: "folder.badge.plus")
                        }
                        Menu {
                            Button("Single Audiobook") { chooseFiles(for: .single) }
                            Button("MP3 Chapters") { chooseFiles(for: .chapters) }
                        } label: {
                            Label("Import audiobook", systemImage: "plus")
                        }
                        .disabled(isImporting)
                    }
                }
            }
            .fileImporter(
                isPresented: $choosingFile,
                allowedContentTypes: importMode == .backup ? [.folder] :
                    (importMode == .chapters ? [.mp3] : AudioImport.supportedContentTypes),
                allowsMultipleSelection: importMode == .chapters
            ) { result in
                switch result {
                case .success(let files):
                    prepareImport(files)
                case .failure(let error):
                    if importMode == .backup {
                        backupNotice = error.localizedDescription
                    } else {
                        library.reportImportFailure(error)
                    }
                }
            }
            .sheet(isPresented: $creatingFolder) {
                NewFolderView(library: library, parentID: nil)
            }
        }
        .disabled(backupBusy)
        .overlay {
            if backupBusy {
                ProgressView("Preparing library backup…")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .confirmationDialog("Replace this library?", isPresented: $confirmingRestore, titleVisibility: .visible) {
            Button("Replace Library", role: .destructive) {
                guard let source = pendingRestore else { return }
                pendingRestore = nil
                restoreBackup(from: source)
            }
            Button("Cancel", role: .cancel) { pendingRestore = nil }
        } message: {
            Text("This replaces the app’s current books, audio, and progress with the selected backup. Export your current library first if you want to keep it.")
        }
        .alert("Library Backup", isPresented: Binding(
            get: { backupNotice != nil },
            set: { if !$0 { backupNotice = nil } }
        )) {
            Button("OK") { backupNotice = nil }
        } message: {
            Text(backupNotice ?? "")
        }
        .sheet(isPresented: $exportingBackup, onDismiss: cleanBackupExport) {
            if let backupFolder {
                BackupExportPicker(folder: backupFolder) { exportingBackup = false }
                    .ignoresSafeArea()
            }
        }
        .sheet(isPresented: $showingQueue) {
            UpNextView(library: library, playback: playback)
        }
        .sheet(isPresented: $showingCollections) {
            CollectionsView(library: library, playback: playback)
        }
        .sheet(item: $mp3Selection) { selection in
            AddToBookView(source: .files(selection.file), library: library, playback: playback)
        }
        .sheet(item: $chapterSelection) { selection in
            ChapterImportView(files: selection.files) { files, title in
                Task {
                    await library.importChapterBook(from: files, title: title, inspect: AudioImport.chapterDuration(of:))
                }
            }
        }
        .sheet(item: $renamingFolder) { folder in
            FolderRenameView(folder: folder, library: library)
        }
        .sheet(isPresented: $showingStorageManager) {
            StorageManagerView(library: library)
        }
        .sheet(isPresented: $showingListeningDashboard) {
            ListeningDashboardView(library: library)
        }
        .sheet(isPresented: $showingPlayer) {
            PlayerView(library: library, playback: playback)
        }
    }

    private func exportBackup() {
        backupBusy = true
        playback.saveProgress()
        let stamp = UUID().uuidString.prefix(8)
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Audiobook Backup " + stamp, isDirectory: true)
        Task {
            defer { backupBusy = false }
            do {
                try await library.exportBackup(to: folder)
                backupFolder = folder
                exportingBackup = true
            } catch {
                backupNotice = error.localizedDescription
            }
        }
    }

    private func restoreBackup(from source: URL) {
        backupBusy = true
        Task {
            defer { backupBusy = false }
            do {
                try await library.restoreBackup(from: source, beforeReplacing: playback.prepareForLibraryRestore)
                backupNotice = "Library restored."
            } catch {
                backupNotice = error.localizedDescription
            }
        }
    }

    private func cleanBackupExport() {
        guard let folder = backupFolder else { return }
        backupFolder = nil
        Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: folder) }
    }

    private func chooseFiles(for mode: ImportMode) {
        importMode = mode
        choosingFile = true
    }

    private func prepareImport(_ files: [URL]) {
        switch importMode {
        case .backup:
            guard let folder = files.first else { return }
            pendingRestore = folder
            confirmingRestore = true
        case .single:
            guard let file = files.first else { return }
            if file.pathExtension.lowercased() == "mp3" {
                mp3Selection = MP3Selection(file: file)
            } else {
                Task { await library.importBook(from: file, inspect: AudioImport.duration(of:)) }
            }
        case .chapters:
            guard files.count >= 2 else {
                library.reportImportFailure(InsufficientChapters())
                return
            }
            chapterSelection = ChapterSelection(files: files)
        }
    }

    private func show(_ book: Book) {
        playback.open(book)
        showingPlayer = true
    }

    private func resume(_ book: Book) {
        playback.open(book, startPlaying: true)
        showingPlayer = true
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
                description: Text("Import one M4B or MP3 file, or group multiple MP3 files as chapters.")
            )
        } else {
            LibraryRows(library: library, folderID: nil, show: show, resume: resume,
                        listeningStatus: listeningStatus, renamingFolder: $renamingFolder)
        }
    }
}

private struct ListeningStatusFilter: View {
    @Binding var selection: Book.ListeningStatus?

    var body: some View {
        Menu {
            Picker("Listening status", selection: $selection) {
                Text("All").tag(nil as Book.ListeningStatus?)
                ForEach(Book.ListeningStatus.allCases, id: \.self) { status in
                    Text(status.title).tag(Optional(status))
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label("Filter by listening status", systemImage: selection == nil
                  ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .accessibilityValue(selection?.title ?? "All")
    }
}

private extension Book.ListeningStatus {
    var title: String {
        switch self {
        case .notStarted: "Not Started"
        case .inProgress: "In Progress"
        case .finished: "Finished"
        }
    }
}

private enum ImportMode {
    case backup
        case single
    case chapters
}

private struct InsufficientChapters: LocalizedError {
    var errorDescription: String? { "Choose at least two MP3 files to import as chapters." }
}

private struct MP3Selection: Identifiable {
    let id = UUID()
    let file: URL
}

private struct ChapterSelection: Identifiable {
    let id = UUID()
    let files: [URL]

    init(files: [URL]) {
        self.files = files.enumerated().sorted { left, right in
            let order = left.element.lastPathComponent.localizedStandardCompare(right.element.lastPathComponent)
            if order == .orderedSame { return left.offset < right.offset }
            return order == .orderedAscending
        }.map(\.element)
    }
}

private struct ChapterImportView: View {
    let importBook: ([URL], String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var files: [URL]

    init(files: [URL], importBook: @escaping ([URL], String) -> Void) {
        _files = State(initialValue: files)
        self.importBook = importBook
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Book title") {
                    TextField("Title", text: $title)
                }
                Section {
                    ForEach(files, id: \.self) { file in
                        Text(file.lastPathComponent)
                    }
                    .onMove { indices, destination in
                        files.move(fromOffsets: indices, toOffset: destination)
                    }
                } header: {
                    Text("Chapter order")
                } footer: {
                    Text("Drag to change playback order.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Import MP3 Chapters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") {
                        importBook(files, title)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

private struct FolderView: View {
    let folderID: UUID
    let library: LibraryStore
    let show: (Book) -> Void
    @Binding var renamingFolder: Folder?
    @Binding var listeningStatus: Book.ListeningStatus?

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
                LibraryRows(library: library, folderID: folderID, show: show, resume: nil,
                            listeningStatus: listeningStatus, renamingFolder: $renamingFolder)
            }
        }
        .navigationTitle(folder?.name ?? "")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ListeningStatusFilter(selection: $listeningStatus)
                SelectLibraryBooksButton(library: library, folderID: folderID, status: listeningStatus)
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

private struct ContinueListeningBookLabel: View {
    let book: Book
    let library: LibraryStore
    @State private var embeddedMarkers: [Book.ChapterMarker] = []

    private var embeddedChapterURL: URL? {
        guard book.chapters == nil, book.chapterMarkers == nil,
              book.audioFilePath.lowercased().hasSuffix(".m4b") else { return nil }
        return try? library.audioURL(for: book)
    }

    var body: some View {
        let url = embeddedChapterURL
        HStack(spacing: 12) {
            BookCoverView(book: book, library: library, size: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(book.title)
                    .font(.headline)
                if let chapter = ChapterProgress(book: book, position: book.position,
                                                 duration: book.duration, embeddedMarkers: embeddedMarkers) {
                    Text("\(chapter.numberLabel) · \(chapter.title)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let duration = PlaybackTime.knownDuration(book.duration) {
                    Text("\(audiobookTime(duration - book.position)) remaining")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .contentShape(Rectangle())
        .task(id: url) {
            guard let url else { return }
            let markers = (try? await AudioImport.embeddedChapters(at: url)) ?? []
            guard !Task.isCancelled else { return }
            embeddedMarkers = markers
        }
    }
}

private struct LibraryBookLabel: View {
    let book: Book
    let library: LibraryStore

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            BookCoverView(book: book, library: library, size: 52)

            VStack(alignment: .leading, spacing: 4) {
                Text(book.title)
                    .font(.headline)
                if let author = book.author, !author.isEmpty {
                    Text(author)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let narrator = book.narrator, !narrator.isEmpty {
                    Text("Narrated by \(narrator)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(listeningDetail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if book.listeningStatus == .inProgress,
                   let duration = PlaybackTime.knownDuration(book.duration) {
                    let fraction = PlaybackTime.clamp(book.position, duration: duration) / duration
                    ProgressView(value: fraction)
                        .accessibilityLabel("Listening progress")
                }
            }
        }
    }

    private var listeningDetail: String {
        let status = book.listeningStatus.title
        guard book.listeningStatus != .finished, book.position > 0 else { return status }
        return "\(status) · Saved at \(audiobookTime(book.position))"
    }
}

private struct LibraryRows: View {
    let library: LibraryStore
    let folderID: UUID?
    let show: (Book) -> Void
    let resume: ((Book) -> Void)?
    let listeningStatus: Book.ListeningStatus?
    @Binding var renamingFolder: Folder?
    @State private var drag: LibraryDrag?
    @State private var highlightedTarget: LibraryDropTarget?
    @State private var issue: String?

    var body: some View {
        if case .ready(let catalog) = library.catalog {
            Group {
                if let listeningStatus {
                    filteredRows(catalog, matching: listeningStatus)
                } else if #available(iOS 27.0, *) {
                    nativeRows(catalog)
                } else {
                    legacyRows(catalog)
                }
            }
            .onChange(of: listeningStatus) {
                drag = nil
                highlightedTarget = nil
            }
            .onDisappear {
                drag = nil
                highlightedTarget = nil
            }
            .alert("Could not update library", isPresented: Binding(
                get: { issue != nil },
                set: { if !$0 { issue = nil } }
            )) {
                Button("OK", role: .cancel) { issue = nil }
            } message: {
                Text(issue ?? "")
            }
        }
    }

    private func filteredRows(_ catalog: LibraryCatalog, matching status: Book.ListeningStatus) -> some View {
        let items = catalog.items(in: folderID, matching: status)
        let favoriteBooks = folderID == nil ? catalog.favoriteBooks.filter { $0.listeningStatus == status } : []
        return ScrollView {
            LazyVStack(spacing: 12) {
                if folderID == nil {
                    continueListening(catalog)
                    if !favoriteBooks.isEmpty {
                        favoritesHeading
                        ForEach(favoriteBooks, content: bookButton)
                        Divider()
                    }
                    importStatus
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(items, id: \.self) { item in
                    switch item {
                    case .folder(let id):
                        if let folder = catalog.folders.first(where: { $0.id == id }) {
                            folderRowContent(folder)
                        }
                    case .book(let id):
                        if let book = catalog.books.first(where: { $0.id == id }) {
                            bookButton(book)
                        }
                    }
                }
                if items.isEmpty, favoriteBooks.isEmpty {
                    ContentUnavailableView("No matching audiobooks", systemImage: "books.vertical")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private func legacyRows(_ catalog: LibraryCatalog) -> some View {
        let items = catalog.items(in: folderID)
        return ScrollView {
            LazyVStack(spacing: 0) {
                if folderID == nil {
                    continueListening(catalog)
                    if !catalog.favoriteBookIDs.isEmpty {
                        favorites(catalog.favoriteBooks)
                    }
                    importStatus
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(Array(items.enumerated()), id: \.element) { index, item in
                    VStack(spacing: 0) {
                        insertion(.insert(before: item))
                        switch item {
                        case .folder(let id):
                            if let folder = catalog.folders.first(where: { $0.id == id }) {
                                folderRow(folder, at: index, in: items)
                            }
                        case .book(let id):
                            if let book = catalog.books.first(where: { $0.id == id }) {
                                bookButton(book)
                                    .accessibilityActions { libraryReorderActions(at: index, in: items) }
                                    .onDrag { beginDrag(.library(.book(id))) }
                            }
                        }
                    }
                }
                if !items.isEmpty {
                    insertion(.insert(before: nil))
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @available(iOS 27.0, *)
    private func nativeRows(_ catalog: LibraryCatalog) -> some View {
        let items = catalog.items(in: folderID)
        return ScrollView {
            LazyVStack(spacing: 12) {
                if folderID == nil {
                    continueListening(catalog)
                    if !catalog.favoriteBookIDs.isEmpty {
                        favoritesHeading
                        nativeCollection(catalog.favoriteBookIDs.map { NativeLibraryItem(id: .favorite($0)) }, catalog: catalog)
                        Divider()
                    }
                    importStatus
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                nativeCollection(items.map { NativeLibraryItem(id: .library($0)) }, catalog: catalog)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    @available(iOS 27.0, *)
    private func nativeCollection(_ items: [NativeLibraryItem], catalog: LibraryCatalog) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(items) { item in
                nativeRow(item, in: items, catalog: catalog)
                    .padding(.vertical, 8)
            }
            .reorderable()
        }
        .reorderContainer(for: NativeLibraryItem.self) { difference in
            guard difference.sources.count == 1, let source = difference.sources.first,
                  items.contains(where: { $0.id == source }) else { return }
            let next: LibraryDragItem?
            switch difference.destination.position {
            case .before(let id): next = id
            case .end: next = nil
            }
            switch source {
            case .library:
                if case .library(let item) = next {
                    place(source, at: .insert(before: item))
                } else if next == nil {
                    place(source, at: .insert(before: nil))
                }
            case .favorite:
                if case .favorite(let id) = next {
                    place(source, at: .insertFavorite(before: id))
                } else if next == nil {
                    place(source, at: .insertFavorite(before: nil))
                }
            }
        }
        .dragContainer(for: NativeLibraryItem.self) { (id: LibraryDragItem) in
            items.filter { $0.id == id }
        }
        .dragConfiguration(DragConfiguration(allowMove: true))
    }

    @available(iOS 27.0, *)
    @ViewBuilder
    private func nativeRow(_ item: NativeLibraryItem, in items: [NativeLibraryItem], catalog: LibraryCatalog) -> some View {
        let index = items.firstIndex(where: { $0.id == item.id }) ?? 0
        switch item.id {
        case .library(.folder(let id)):
            if let folder = catalog.folders.first(where: { $0.id == id }) {
                folderRowContent(folder)
                    .accessibilityActions { libraryReorderActions(at: index, in: catalog.items(in: folderID)) }
                    .dropDestination(for: NativeLibraryItem.self) { received, session in
                        guard let source = folderDropSource(session, in: catalog),
                              received.count == 1, received.first?.id == source else { return }
                        highlightedTarget = nil
                        place(source, at: .intoFolder(id))
                    }
                    .dropConfiguration { session in
                        DropConfiguration(operation: folderDropSource(session, in: catalog) == nil ? .forbidden : .move)
                    }
                    .onDropSessionUpdated { session in
                        switch session.phase {
                        case .entering, .active:
                            highlightedTarget = folderDropSource(session, in: catalog) == nil ? nil : .intoFolder(id)
                        default:
                            if highlightedTarget == .intoFolder(id) { highlightedTarget = nil }
                        }
                    }
            }
        case .library(.book(let id)):
            if let book = catalog.books.first(where: { $0.id == id }) {
                bookButton(book)
                    .accessibilityActions { libraryReorderActions(at: index, in: catalog.items(in: folderID)) }
            }
        case .favorite(let id):
            if let book = catalog.books.first(where: { $0.id == id }) {
                bookButton(book)
                    .accessibilityActions {
                        reorderActions(at: index, in: catalog.favoriteBookIDs) { source, next in
                            place(.favorite(source), at: .insertFavorite(before: next))
                        }
                    }
            }
        }
    }

    @available(iOS 27.0, *)
    private func folderDropSource(_ session: DropSession, in catalog: LibraryCatalog) -> LibraryDragItem? {
        guard session.suggestedOperations.contains(.move),
              let sources = session.localSession?.draggedItemIDs(for: LibraryDragItem.self),
              sources.count == 1, let source = sources.first,
              case .library(.book(let id)) = source,
              catalog.items(in: folderID).contains(.book(id)) else { return nil }
        return source
    }

    @ViewBuilder
    private func continueListening(_ catalog: LibraryCatalog) -> some View {
        if let resume, let book = catalog.continueListeningBook {
            VStack(alignment: .leading, spacing: 8) {
                Text("Continue listening")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 12) {
                    Button {
                        show(book)
                    } label: {
                        ContinueListeningBookLabel(book: book, library: library)
                            .id(book.id)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the player")
                    Button {
                        resume(book)
                    } label: {
                        Label("Resume", systemImage: "play.fill")
                            .frame(minHeight: 32)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("Resume \(book.title)")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.quaternary, in: .rect(cornerRadius: 12))
            }
            .padding(.bottom, 8)
        }
    }

    private func favorites(_ books: [Book]) -> some View {
        let ids = books.map(\.id)
        return Section {
            ForEach(Array(books.enumerated()), id: \.element.id) { index, book in
                VStack(spacing: 0) {
                    insertion(.insertFavorite(before: book.id))
                    bookButton(book)
                        .accessibilityActions {
                            reorderActions(at: index, in: ids) { id, next in
                                place(.favorite(id), at: .insertFavorite(before: next))
                            }
                        }
                        .onDrag { beginDrag(.favorite(book.id)) }
                }
            }
            insertion(.insertFavorite(before: nil))
        } header: {
            favoritesHeading
                .padding(.top, 8)
        }
    }

    private var favoritesHeading: some View {
        Text("Favorites")
            .font(.headline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var importStatus: some View {
        switch library.importState {
        case .idle:
            EmptyView()
        case .importing:
            ProgressView("Importing audiobook…")
                .padding(.vertical, 12)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
                .padding(.vertical, 12)
        }
    }

    private func insertion(_ target: LibraryDropTarget) -> some View {
        ZStack {
            if highlightedTarget == target {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(height: 3)
            } else if target != .insert(before: nil), target != .insertFavorite(before: nil) {
                Divider()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 16)
        .contentShape(Rectangle())
        .onDrop(of: [.libraryDrag], delegate: dropDelegate(for: target))
        .accessibilityHidden(true)
    }

    private func folderRow(_ folder: Folder, at index: Int, in items: [LibraryItemID]) -> some View {
        folderRowContent(folder)
            .accessibilityActions { libraryReorderActions(at: index, in: items) }
            .onDrag { beginDrag(.library(.folder(folder.id))) }
            .onDrop(of: [.libraryDrag], delegate: dropDelegate(for: .intoFolder(folder.id)))
    }

    private func folderRowContent(_ folder: Folder) -> some View {
        let target = LibraryDropTarget.intoFolder(folder.id)
        let isTargeted = highlightedTarget == target
        return HStack(spacing: 8) {
            NavigationLink(value: folder.id) {
                HStack {
                    Label(folder.name, systemImage: "folder")
                    Spacer(minLength: 0)
                    if isTargeted {
                        Text("Move into folder")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tint)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }

            Button {
                renamingFolder = folder
            } label: {
                Image(systemName: "pencil")
                    .foregroundStyle(.tint)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Rename folder \(folder.name)")
        }
        .buttonStyle(.plain)
        .background(Color.accentColor.opacity(isTargeted ? 0.14 : 0), in: .rect(cornerRadius: 8))
        .contentShape(Rectangle())
    }

    private func bookButton(_ book: Book) -> some View {
        Button {
            show(book)
        } label: {
            LibraryBookLabel(book: book, library: library)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func libraryReorderActions(at index: Int, in items: [LibraryItemID]) -> some View {
        reorderActions(at: index, in: items) { item, next in
            place(.library(item), at: .insert(before: next))
        }
    }

    @ViewBuilder
    private func reorderActions<ID>(
        at index: Int, in items: [ID], placeBefore: @escaping (ID, ID?) -> Void
    ) -> some View {
        if index > 0 {
            Button("Move Up") {
                placeBefore(items[index], items[index - 1])
            }
        }
        if index < items.count - 1 {
            Button("Move Down") {
                placeBefore(items[index], items.dropFirst(index + 2).first)
            }
        }
    }

    private func beginDrag(_ item: LibraryDragItem) -> NSItemProvider {
        let drag = LibraryDrag(item: item)
        self.drag = drag
        highlightedTarget = nil

        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.libraryDrag.identifier,
                                            visibility: .ownProcess) { completion in
            completion(drag.token, nil)
            return nil
        }
        return provider
    }

    private func dropDelegate(for target: LibraryDropTarget) -> LibraryDropDelegate {
        LibraryDropDelegate(
            target: target,
            highlightedTarget: $highlightedTarget,
            accepts: {
                guard let drag else { return false }
                return target.accepts(drag.item)
            },
            receive: { receiveDrop(from: $0, to: target) }
        )
    }

    private func receiveDrop(from provider: NSItemProvider, to target: LibraryDropTarget) {
        guard let expected = drag else { return }
        provider.loadDataRepresentation(forTypeIdentifier: UTType.libraryDrag.identifier) { data, _ in
            Task { @MainActor in
                guard drag?.token == expected.token, data == expected.token else { return }
                drag = nil
                highlightedTarget = nil
                place(expected.item, at: target)
            }
        }
    }

    private func place(_ item: LibraryDragItem, at target: LibraryDropTarget) {
        guard listeningStatus == nil, case .ready(let catalog) = library.catalog else { return }
        do {
            switch (target, item) {
            case (.insert(let next), .library(let source)):
                guard let items = reordered(catalog.items(in: folderID), moving: source, before: next) else { return }
                try library.reorderItems(items, in: folderID)
            case (.insertFavorite(let next), .favorite(let source)):
                guard folderID == nil,
                      let ids = reordered(catalog.favoriteBookIDs, moving: source, before: next) else { return }
                try library.reorderFavorites(ids)
            case (.intoFolder(let destination), .library(.book(let bookID))):
                let items = catalog.items(in: folderID)
                guard items.contains(.book(bookID)), items.contains(.folder(destination)) else { return }
                try library.moveBook(for: bookID, to: destination)
            default:
                return
            }
        } catch {
            issue = error.localizedDescription
        }
    }

    private func reordered<ID: Equatable>(_ items: [ID], moving item: ID, before next: ID?) -> [ID]? {
        guard let source = items.firstIndex(of: item) else { return nil }
        let destination: Int
        if let next {
            guard let index = items.firstIndex(of: next) else { return nil }
            destination = index
        } else {
            destination = items.endIndex
        }
        var reordered = items
        reordered.move(fromOffsets: IndexSet(integer: source), toOffset: destination)
        return reordered
    }
}

private extension UTType {
    static let libraryDrag = UTType(exportedAs: "com.ramirocasanova.audiobookplayer.library-drag",
                                    conformingTo: .data)
}

private struct LibraryDrag: Sendable {
    let item: LibraryDragItem
    let token = Data(UUID().uuidString.utf8)
}

private enum LibraryDragItem: Codable, Hashable, Sendable {
    case library(LibraryItemID)
    case favorite(UUID)
}

private struct NativeLibraryItem: Identifiable, Codable, Transferable {
    let id: LibraryDragItem

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .libraryDrag)
            .visibility(.ownProcess)
    }
}

private enum LibraryDropTarget: Equatable {
    case insert(before: LibraryItemID?)
    case insertFavorite(before: UUID?)
    case intoFolder(UUID)

    func accepts(_ item: LibraryDragItem) -> Bool {
        switch (self, item) {
        case (.insert, .library), (.insertFavorite, .favorite), (.intoFolder, .library(.book)):
            true
        default:
            false
        }
    }
}

private struct LibraryDropDelegate: DropDelegate {
    let target: LibraryDropTarget
    @Binding var highlightedTarget: LibraryDropTarget?
    let accepts: () -> Bool
    let receive: (NSItemProvider) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        accepts() && info.hasItemsConforming(to: [.libraryDrag])
    }

    func dropEntered(info: DropInfo) {
        highlightedTarget = target
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: accepts() ? .move : .forbidden)
    }

    func dropExited(info: DropInfo) {
        if highlightedTarget == target { highlightedTarget = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        dropExited(info: info)
        let providers = info.itemProviders(for: [.libraryDrag])
        guard accepts(), providers.count == 1, let provider = providers.first else { return false }
        receive(provider)
        return true
    }
}

private struct SelectLibraryBooksButton: View {
    let library: LibraryStore
    let folderID: UUID?
    let status: Book.ListeningStatus?
    @State private var selecting = false

    var body: some View {
        if case .ready(let catalog) = library.catalog {
            let orderedIDs = catalog.items(in: folderID, matching: status).compactMap { item -> UUID? in
                guard case .book(let id) = item else { return nil }
                return id
            }
            Button {
                selecting = true
            } label: {
                Label("Select audiobooks", systemImage: "checkmark.circle")
            }
            .disabled(orderedIDs.isEmpty)
            .sheet(isPresented: $selecting) {
                SelectLibraryBooksView(library: library, bookIDs: orderedIDs)
            }
        }
    }
}

private struct SelectLibraryBooksView: View {
    let library: LibraryStore
    let bookIDs: [UUID]
    @Environment(\.dismiss) private var dismiss
    @State private var selection: Set<UUID> = []
    @State private var showingMove = false
    @State private var issue: String?

    var body: some View {
        let booksByID = Dictionary(uniqueKeysWithValues: library.books.map { ($0.id, $0) })
        let books = bookIDs.compactMap { booksByID[$0] }
        let selected = books.filter { selection.contains($0.id) }.map(\.id)

        NavigationStack {
            List {
                if let issue {
                    Text(issue).foregroundStyle(.red)
                }
                ForEach(books) { book in
                    Button {
                        if selection.remove(book.id) == nil { selection.insert(book.id) }
                    } label: {
                        HStack {
                            LibraryBookLabel(book: book, library: library)
                            Spacer()
                            Image(systemName: selection.contains(book.id) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(.tint)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection.contains(book.id) ? [.isSelected] : [])
                }
            }
            .navigationTitle("Select Audiobooks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Menu {
                        Button("Move…", systemImage: "folder") { showingMove = true }
                        Button("Add to Favorites", systemImage: "star") {
                            setFavorites(selected, to: true)
                        }
                        .disabled(selected.allSatisfy { library.isFavorite($0) })
                        Button("Remove from Favorites", systemImage: "star.slash") {
                            setFavorites(selected, to: false)
                        }
                        .disabled(selected.allSatisfy { !library.isFavorite($0) })
                    } label: {
                        Text("Actions (\(selected.count))")
                    }
                    .disabled(selected.isEmpty)
                }
            }
            .sheet(isPresented: $showingMove) {
                MoveBookView(bookIDs: selected, library: library) { selection.removeAll() }
            }
        }
    }

    private func setFavorites(_ selected: [UUID], to isFavorite: Bool) {
        do {
            try library.setFavorites(selected, isFavorite: isFavorite)
            dismiss()
        } catch {
            issue = error.localizedDescription
        }
    }
}

struct MoveBookView: View {
    let bookIDs: [UUID]
    let library: LibraryStore
    let onMove: (() -> Void)?

    init(bookID: UUID, library: LibraryStore) {
        self.init(bookIDs: [bookID], library: library)
    }

    init(bookIDs: [UUID], library: LibraryStore, onMove: (() -> Void)? = nil) {
        self.bookIDs = bookIDs
        self.library = library
        self.onMove = onMove
    }

    @Environment(\.dismiss) private var dismiss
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
                    destination(folderID: folder.id)
                } header: {
                    Text(folderPath(to: folder))
                }
            } else if onMove != nil {
                Section { destination(folderID: nil) }
            }
            if !folders.isEmpty {
                Section("Folders") {
                    ForEach(folders) { child in
                        NavigationLink(value: child.id) {
                            Label(child.name, systemImage: "folder")
                        }
                    }
                }
            }
        }
        .navigationTitle(folder?.name ?? (bookIDs.count == 1 ? "Move Audiobook" : "Move Audiobooks"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Cancel") { dismiss() }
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

    private func destination(folderID: UUID?) -> some View {
        let books = library.books.filter { bookIDs.contains($0.id) }
        let isCurrent = books.count == bookIDs.count && books.allSatisfy { $0.folderID == folderID }
        return Button {
            do {
                try library.moveBooks(bookIDs, to: folderID)
                onMove?()
                dismiss()
            } catch {
                issue = error.localizedDescription
            }
        } label: {
            HStack {
                Label(folderID == nil ? "Move to Library" : "Move Here", systemImage: "folder")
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


private struct BackupExportPicker: UIViewControllerRepresentable {
    let folder: URL
    let onDismiss: () -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [folder], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onDismiss: onDismiss) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onDismiss: () -> Void

        init(onDismiss: @escaping () -> Void) { self.onDismiss = onDismiss }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onDismiss()
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onDismiss()
        }
    }
}

private struct UpNextView: View {
    let library: LibraryStore
    let playback: PlaybackController
    @Environment(\.dismiss) private var dismiss
    @State private var showingPlayer = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            if case .ready(let catalog) = library.catalog {
                List {
                    Section("Queue") {
                        if catalog.queuedBooks.isEmpty {
                            Text("Add books below. Up Next never starts playback automatically.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(catalog.queuedBooks) { book in
                            Button {
                                playback.open(book, startPlaying: true)
                                showingPlayer = true
                            } label: {
                                Label(book.title, systemImage: "play.circle")
                            }
                        }
                        .onDelete { offsets in
                            var ids = catalog.queuedBookIDs
                            ids.remove(atOffsets: offsets)
                            updateQueue(ids)
                        }
                        .onMove { offsets, destination in
                            var ids = catalog.queuedBookIDs
                            ids.move(fromOffsets: offsets, toOffset: destination)
                            updateQueue(ids)
                        }
                    }
                    Section("Add to Up Next") {
                        let queued = Set(catalog.queuedBookIDs)
                        ForEach(catalog.books.filter { !queued.contains($0.id) }) { book in
                            Button {
                                updateQueue(catalog.queuedBookIDs + [book.id])
                            } label: {
                                Label(book.title, systemImage: "plus")
                            }
                        }
                    }
                }
                .navigationTitle("Up Next")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        EditButton()
                    }
                }
            }
        }
        .sheet(isPresented: $showingPlayer) {
            PlayerView(library: library, playback: playback)
        }
        .alert("Couldn’t update Up Next", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func updateQueue(_ ids: [UUID]) {
        do {
            try library.updateQueue(ids)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct CollectionsView: View {
    let library: LibraryStore
    let playback: PlaybackController
    @Environment(\.dismiss) private var dismiss
    @State private var edit: CollectionDraft?
    @State private var showingPlayer = false

    private struct CollectionDraft: Identifiable {
        let id: UUID
        var name: String
        var members: Set<UUID>
    }

    var body: some View {
        NavigationStack {
            if case .ready(let catalog) = library.catalog {
                List {
                    Section("Collections") {
                        Button("New Collection", systemImage: "plus") {
                            edit = CollectionDraft(id: UUID(), name: "", members: [])
                        }
                        ForEach(catalog.collections) { collection in
                            NavigationLink(collection.name) {
                                bookList(catalog.books.filter { collection.bookIDs.contains($0.id) })
                                    .navigationTitle(collection.name)
                                    .toolbar {
                                        Button("Edit") {
                                            edit = CollectionDraft(
                                                id: collection.id, name: collection.name,
                                                members: Set(collection.bookIDs)
                                            )
                                        }
                                    }
                            }
                        }
                    }
                    Section("Series") {
                        let series = groupedSeries(catalog.books)
                        if series.isEmpty {
                            Text("Set a book’s Series in its metadata to see it here.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(series.keys.sorted(), id: \.self) { title in
                            NavigationLink(title) {
                                bookList(series[title] ?? [])
                                    .navigationTitle(title)
                            }
                        }
                    }
                }
                .navigationTitle("Series & Collections")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
        .sheet(item: $edit) { draft in
            CollectionEditor(
                library: library, id: draft.id, name: draft.name,
                members: draft.members, existing: !draft.name.isEmpty
            )
        }
        .sheet(isPresented: $showingPlayer) {
            PlayerView(library: library, playback: playback)
        }
    }

    private func groupedSeries(_ books: [Book]) -> [String: [Book]] {
        var groups: [String: [Book]] = [:]
        for book in books {
            guard let series = book.series?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !series.isEmpty else { continue }
            groups[series, default: []].append(book)
        }
        return groups
    }

    private func bookList(_ books: [Book]) -> some View {
        List(books) { book in
            Button(book.title) {
                playback.open(book)
                showingPlayer = true
            }
        }
        .overlay {
            if books.isEmpty {
                ContentUnavailableView("No books in this collection", systemImage: "books.vertical")
            }
        }
    }
}

private struct CollectionEditor: View {
    let library: LibraryStore
    let id: UUID
    @State var name: String
    @State var members: Set<UUID>
    let existing: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingRemoval = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Collection name", text: $name)
                Section("Books") {
                    ForEach(library.books) { book in
                        Toggle(book.title, isOn: Binding(
                            get: { members.contains(book.id) },
                            set: { selected in
                                if selected { members.insert(book.id) }
                                else { members.remove(book.id) }
                            }
                        ))
                    }
                }
                if existing {
                    Button("Remove Collection", role: .destructive) { confirmingRemoval = true }
                }
            }
            .navigationTitle(existing ? "Edit Collection" : "New Collection")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        update {
                            let ids = library.books.map(\.id).filter { members.contains($0) }
                            try library.saveCollection(id: id, name: name, bookIDs: ids)
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("Remove this collection?", isPresented: $confirmingRemoval) {
                Button("Remove Collection", role: .destructive) {
                    update { try library.removeCollection(id) }
                }
            } message: {
                Text("Your books and listening progress will stay in the library.")
            }
            .alert("Couldn’t update the collection", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func update(_ change: () throws -> Void) {
        do {
            try change()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
