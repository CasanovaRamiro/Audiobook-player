import AVFoundation
import AudiobookCore
import Foundation
import UniformTypeIdentifiers

enum AudioImport {
    private static let supportedFormats: [(fileExtension: String, contentType: UTType)] = [
        ("m4b", UTType(filenameExtension: "m4b", conformingTo: .audio) ?? .audio),
        ("mp3", .mp3),
    ]

    static let supportedContentTypes = supportedFormats.map { $0.contentType }

    static func duration(of url: URL) async throws -> TimeInterval? {
        let fileExtension = url.pathExtension.lowercased()
        guard supportedFormats.contains(where: { $0.fileExtension == fileExtension }) else {
            throw UnsupportedAudiobook()
        }
        let asset = AVURLAsset(url: url)
        let (isPlayable, isProtected, assetDuration) = try await asset.load(
            .isPlayable,
            .hasProtectedContent,
            .duration
        )
        guard isPlayable, !isProtected,
              let duration = PlaybackTime.knownDuration(assetDuration.seconds),
              try await !asset.loadTracks(withMediaType: .audio).isEmpty else {
            throw UnsupportedAudiobook()
        }
        return duration
    }

    static func embeddedChapters(at url: URL) async throws -> [Book.ChapterMarker] {
        let asset = AVURLAsset(url: url)
        let locales = (try? await asset.load(.availableChapterLocales)) ?? []
        if !locales.isEmpty {
            let languages = Locale.preferredLanguages + locales.map { $0.identifier(.bcp47) }
            let groups = (try? await asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: languages)) ?? []
            var markers: [Book.ChapterMarker] = []
            for (index, group) in groups.enumerated() {
                try Task.checkCancellation()
                let start = group.timeRange.start.seconds
                guard start.isFinite, start >= 0 else { continue }
                let item = AVMetadataItem.metadataItems(from: group.items, filteredByIdentifier: .commonIdentifierTitle).first
                let title = (try? await item?.load(.stringValue))?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                markers.append(.init(title: title.isEmpty ? "Chapter \(index + 1)" : title, start: start))
            }
            if !markers.isEmpty { return markers }
        }
        try Task.checkCancellation()
        return try NeroChapterList.read(from: url)
    }

    static func recordingDetails(at url: URL) async -> (narrator: String?, edition: String?) {
        let asset = AVURLAsset(url: url)
        let items = (try? await asset.load(.metadata)) ?? []
        var narrator: String?
        var edition: String?
        for item in items {
            var labels = (item.key as? String)?.lowercased()
                .split(whereSeparator: { "./:".contains($0) }).suffix(1).map(String.init) ?? []
            if item.identifier == .id3MetadataUserText,
               let attributes = try? await item.load(.extraAttributes) {
                labels.append(contentsOf: attributes.values.compactMap {
                    ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                })
            }
            guard labels.contains("narrator") || labels.contains("edition"),
                  let value = (try? await item.load(.stringValue))?
                    .trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { continue }
            if narrator == nil && labels.contains("narrator") { narrator = value }
            if edition == nil && labels.contains("edition") { edition = value }
            if narrator != nil && edition != nil { break }
        }
        return (narrator, edition)
    }

    static func chapterDuration(of url: URL) async throws -> TimeInterval? {
        try await chapterAudio(at: url).range.duration.seconds
    }

    static func chapterAudio(at url: URL) async throws -> (asset: AVURLAsset, track: AVAssetTrack, range: CMTimeRange) {
        guard url.pathExtension.lowercased() == "mp3" else { throw UnsupportedChapter() }
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let (isPlayable, isProtected, isComposable) = try await asset.load(
            .isPlayable,
            .hasProtectedContent,
            .isComposable
        )
        guard isPlayable, !isProtected, isComposable,
              let track = try await asset.loadTracks(withMediaType: .audio).first else {
            throw UnsupportedChapter()
        }
        let range = try await track.load(.timeRange)
        guard range.isValid, range.start.isNumeric,
              PlaybackTime.knownDuration(range.duration.seconds) != nil else {
            throw UnsupportedChapter()
        }
        return (asset, track, range)
    }

    private struct UnsupportedChapter: LocalizedError {
        var errorDescription: String? { "Choose MP3 chapters with playable, unprotected audio." }
    }

    private struct UnsupportedAudiobook: LocalizedError {
        var errorDescription: String? { "Choose an M4B or MP3 file with playable, unprotected audio." }
    }
}
