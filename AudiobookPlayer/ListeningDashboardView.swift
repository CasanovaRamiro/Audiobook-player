import AudiobookCore
import Foundation
import SwiftUI

struct ListeningDashboardView: View {
    let library: LibraryStore

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if case .unavailable = library.catalog {
                    ContentUnavailableView(
                        "Library unavailable",
                        systemImage: "exclamationmark.triangle",
                        description: Text("Listening activity will appear when the catalog is available.")
                    )
                } else {
                    dashboard(library.books)
                }
            }
            .navigationTitle("Listening Dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func dashboard(_ books: [Book]) -> some View {
        let byStatus = Dictionary(grouping: books, by: \.listeningStatus)
        let recent = books.compactMap { book in
            book.lastPlayed.map { RecentBook(book: book, lastPlayed: $0) }
        }.sorted { left, right in
            if left.lastPlayed != right.lastPlayed { return left.lastPlayed > right.lastPlayed }
            return left.book.title.localizedStandardCompare(right.book.title) == .orderedAscending
        }

        return List {
            Section {
                LabeledContent("Total books", value: books.count.formatted())
                LabeledContent("Not started", value: (byStatus[.notStarted]?.count ?? 0).formatted())
                LabeledContent("In progress", value: (byStatus[.inProgress]?.count ?? 0).formatted())
                LabeledContent("Finished", value: (byStatus[.finished]?.count ?? 0).formatted())
            } header: {
                Text("Library progress")
            } footer: {
                Text("Finished includes books you marked as finished.")
            }

            Section("Recently listened") {
                if recent.isEmpty {
                    Text("No saved listening activity yet.").foregroundStyle(.secondary)
                }
                ForEach(recent.prefix(5)) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.book.title)
                        Text(entry.lastPlayed, format: .dateTime.day().month().year().hour().minute())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private struct RecentBook: Identifiable {
        let book: Book
        let lastPlayed: Date
        var id: UUID { book.id }
    }
}
