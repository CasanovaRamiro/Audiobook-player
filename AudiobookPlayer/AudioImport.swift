import AVFoundation
import AudiobookCore
import Foundation

enum AudioImport {
    static func duration(of url: URL) async throws -> TimeInterval? {
        guard url.pathExtension.lowercased() == "m4b" else { throw UnsupportedAudiobook() }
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
        var errorDescription: String? { "Choose an M4B with playable, unprotected audio." }
    }
}
