import AudiobookCore
import Foundation
import Testing

struct NeroChapterListTests {
    @Test(arguments: [false, true])
    func readsChapterTimesAndTitlesBehindAnAudioBox(truncated: Bool) throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }

        let title = Data("Prólogo".utf8)
        var list = Data([1, 0, 0, 0, 0, 0, 0, 0, 2])
        list += entry(start: 0, title: title)
        list += entry(start: 1_257_500_000, title: Data("Part One".utf8))
        if truncated { list.removeLast() }
        let movie = box("moov", box("udta", box("chpl", list)))
        try (box("mdat", Data([1, 2, 3])) + movie).write(to: file)

        let markers = try NeroChapterList.read(from: file)
        if truncated {
            #expect(markers.isEmpty)
        } else {
            #expect(markers.map(\.title) == ["Prólogo", "Part One"])
            #expect(markers.map(\.start) == [0, 125.75])
        }
    }

    private func box(_ type: String, _ payload: Data) -> Data {
        encode(UInt32(8 + payload.count)) + Data(type.utf8) + payload
    }

    private func entry(start: UInt64, title: Data) -> Data {
        encode(start) + Data([UInt8(title.count)]) + title
    }

    private func encode<T: FixedWidthInteger>(_ value: T) -> Data {
        withUnsafeBytes(of: value.bigEndian) { Data($0) }
    }
}
