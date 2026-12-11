import Foundation

@main
struct CatalogBenchmark {
    @MainActor
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let books = (0..<100).map { index in
            let id = UUID(uuidString: String(format: "00000000-0000-4000-8000-%012x", index))!
            return Book(
                id: id,
                title: "Synthetic Audiobook \(index)",
                audioFilePath: "Audio/\(id.uuidString).m4b",
                duration: 3_600,
                position: 125,
                lastPlayed: Date(timeIntervalSinceReferenceDate: 1)
            )
        }

        let target = books[49]
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let catalog = directory.appendingPathComponent("library.json")
        let fixture = try encoder.encode(books)
        try fixture.write(to: catalog)
        let store = LibraryStore(directory: directory)
        let clock = ContinuousClock()

        var samples: [Double] = []
        for step in 1...35 {
            let title = "Renamed \(step)"
            let start = clock.now
            #if RENAME
            _ = try store.renameBook(for: target.id, to: title)
            #else
            try store.saveProgress(for: target.id, position: Double(step), duration: 3_600)
            #endif
            let elapsed = start.duration(to: clock.now)

            let saved = try decoder.decode([Book].self, from: Data(contentsOf: catalog))
            var expected = target
            #if RENAME
            expected.title = title
            #else
            expected.position = Double(step)
            expected.lastPlayed = store.books[49].lastPlayed
            precondition(expected.lastPlayed != target.lastPlayed)
            #endif
            var expectedBooks = books
            expectedBooks[49] = expected
            precondition(saved == expectedBooks && store.books == expectedBooks)
            if step > 5 {
                let components = elapsed.components
                samples.append(Double(components.seconds) * 1_000 + Double(components.attoseconds) / 1e15)
            }
        }
        let sorted = samples.sorted()
        let median = (sorted[14] + sorted[15]) / 2
        print("fixture_books=\(books.count) fixture_bytes=\(fixture.count) declared_audio_seconds=3600 audio_files=0 checked_writes=35 errors=0")
        print(String(format: "median_ms=%.4f range_ms=%.4f..%.4f", median, sorted.first!, sorted.last!))
        print("samples_ms=" + samples.map { String(format: "%.4f", $0) }.joined(separator: ","))
    }
}
