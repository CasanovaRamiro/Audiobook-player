import Foundation

public enum NeroChapterList {
    public static func read(from url: URL) throws -> [Book.ChapterMarker] {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let end = try file.seekToEnd()

        guard let movie = try payload(of: "moov", in: 0..<end, file: file),
              let userData = try payload(of: "udta", in: movie, file: file),
              let chapters = try payload(of: "chpl", in: userData, file: file) else {
            return []
        }

        // Chapter count and UTF-8 title length are each one byte.
        let maximumLength = 9 + 255 * (8 + 1 + 255)
        try file.seek(toOffset: chapters.lowerBound)
        let bytes = try file.read(upToCount: Int(min(UInt64(maximumLength), chapters.upperBound - chapters.lowerBound)))
        return decode(bytes ?? Data())
    }

    private static func payload(of type: String, in parent: Range<UInt64>, file: FileHandle) throws -> Range<UInt64>? {
        var offset = parent.lowerBound
        while parent.upperBound - offset >= 8 {
            try Task.checkCancellation()
            try file.seek(toOffset: offset)
            guard let header = try file.read(upToCount: 8), header.count == 8 else { return nil }
            var size = integer(in: header.prefix(4))
            var headerSize: UInt64 = 8
            if size == 1 {
                guard parent.upperBound - offset >= 16,
                      let extended = try file.read(upToCount: 8), extended.count == 8 else { return nil }
                size = integer(in: extended)
                headerSize = 16
            } else if size == 0 {
                size = parent.upperBound - offset
            }
            guard size >= headerSize, size <= parent.upperBound - offset else { return nil }
            if header.suffix(4).elementsEqual(type.utf8) {
                return (offset + headerSize)..<(offset + size)
            }
            offset += size
        }
        return nil
    }

    private static func decode(_ bytes: Data) -> [Book.ChapterMarker] {
        guard bytes.count >= 5, bytes[0] <= 1 else { return [] }
        let countIndex = bytes[0] == 0 ? 4 : 8
        guard bytes.count > countIndex else { return [] }

        var markers: [Book.ChapterMarker] = []
        var index = countIndex + 1
        for number in 1..<(Int(bytes[countIndex]) + 1) {
            guard bytes.count - index >= 9 else { return [] }
            let start = Double(integer(in: bytes[index..<(index + 8)])) / 10_000_000
            let length = Int(bytes[index + 8])
            index += 9
            guard bytes.count - index >= length else { return [] }
            let title = String(decoding: bytes[index..<(index + length)], as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            markers.append(.init(title: title.isEmpty ? "Chapter \(number)" : title, start: start))
            index += length
        }
        return markers
    }

    private static func integer(in bytes: Data) -> UInt64 {
        bytes.reduce(0) { ($0 << 8) | UInt64($1) }
    }
}
