import AudiobookCore
import Foundation
import SwiftUI

struct StorageManagerView: View {
    let library: LibraryStore

    @Environment(\.dismiss) private var dismiss
    @State private var usage: StorageUsage?

    var body: some View {
        NavigationStack {
            Group {
                if case .unavailable = library.catalog {
                    ContentUnavailableView(
                        "Library unavailable",
                        systemImage: "exclamationmark.triangle",
                        description: Text("Storage can’t be checked until the catalog is available.")
                    )
                } else if let usage {
                    List {
                        Section {
                            LabeledContent("Local audio", value: formatted(usage.totalBytes))
                        } footer: {
                            Text("Disk space used by imported audio in this app. It excludes the original files in Files, backups, and other app data.")
                            if usage.books.contains(where: { $0.unavailableFiles > 0 }) {
                                Text("The total excludes audio that couldn’t be measured.")
                            }
                        }
                        Section("By book") {
                            if usage.books.isEmpty {
                                Text("No imported books.").foregroundStyle(.secondary)
                            }
                            ForEach(usage.books) { book in
                                LabeledContent {
                                    if book.unavailableFiles == 0 {
                                        Text(formatted(book.bytes))
                                    } else if book.bytes > 0 {
                                        Text("\(formatted(book.bytes)) measured")
                                    } else {
                                        Text("Unavailable")
                                    }
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text(book.title)
                                        if book.unavailableFiles > 0 {
                                            Text("Couldn’t read \(book.unavailableFiles) audio files")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .refreshable { await reload() }
                } else {
                    ProgressView("Checking local audio…")
                }
            }
            .navigationTitle("Storage Manager")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: library.books.map(\.id)) { await reload() }
        }
    }

    private func reload() async {
        let books = library.books.map {
            StorageUsage.BookFiles(id: $0.id, title: $0.title, urls: try? library.audioURLs(for: $0))
        }
        let measurement = Task.detached(priority: .utility) { StorageUsage.measure(books) }
        let result = await withTaskCancellationHandler {
            await measurement.value
        } onCancel: {
            measurement.cancel()
        }
        guard !Task.isCancelled else { return }
        usage = result
    }

    private func formatted(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file))
    }
}

private struct StorageUsage: Sendable {
    struct BookFiles: Sendable {
        let id: UUID
        let title: String
        let urls: [URL]?
    }

    struct BookUsage: Identifiable, Sendable {
        let id: UUID
        let title: String
        let bytes: Int64
        let unavailableFiles: Int
    }

    let books: [BookUsage]
    let totalBytes: Int64

    static func measure(_ input: [BookFiles]) -> Self? {
        var measurements: [URL: Int64] = [:]
        var unreadable: Set<URL> = []
        var books: [BookUsage] = []
        for book in input {
            guard !Task.isCancelled else { return nil }
            guard let urls = book.urls, !urls.isEmpty else {
                books.append(BookUsage(id: book.id, title: book.title, bytes: 0, unavailableFiles: 1))
                continue
            }
            var bytes: Int64 = 0
            var unavailableFiles = 0
            for url in Set(urls) {
                guard !Task.isCancelled else { return nil }
                if let existing = measurements[url] {
                    bytes += existing
                } else if !unreadable.contains(url), let size = allocatedBytes(at: url) {
                    measurements[url] = size
                    bytes += size
                } else {
                    unreadable.insert(url)
                    unavailableFiles += 1
                }
            }
            books.append(BookUsage(id: book.id, title: book.title, bytes: bytes, unavailableFiles: unavailableFiles))
        }
        return Self(
            books: books.sorted {
                if $0.bytes != $1.bytes { return $0.bytes > $1.bytes }
                return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            },
            totalBytes: measurements.values.reduce(0, +)
        )
    }

    private static func allocatedBytes(at url: URL) -> Int64? {
        guard let values = try? url.resourceValues(forKeys: [
            .isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey
        ]), values.isRegularFile == true, values.isSymbolicLink != true,
            let bytes = values.totalFileAllocatedSize ?? values.fileAllocatedSize,
            bytes >= 0 else { return nil }
        return Int64(bytes)
    }
}
