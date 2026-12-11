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

    private struct UnsupportedAudiobook: LocalizedError {
        var errorDescription: String? { "Choose an M4B or MP3 file with playable, unprotected audio." }
    }
}
