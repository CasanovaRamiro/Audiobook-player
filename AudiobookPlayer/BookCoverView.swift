import AVFoundation
import AudiobookCore
import ImageIO
import SwiftUI

struct BookCoverView: View {
    let audioURLs: [URL]
    let size: CGFloat
    @State private var artwork: BookArtwork?

    var body: some View {
        Group {
            if let artwork, artwork.audioURLs == audioURLs, let image = artwork.image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "book.closed")
                    .font(.system(size: size * 22 / 48, weight: .semibold))
                    .foregroundStyle(.tint)
            }
        }
        .frame(width: size, height: size)
        .background(.tint.opacity(0.12))
        .clipShape(.rect(cornerRadius: size / 4))
        .accessibilityHidden(true)
        .task(id: audioURLs) {
            guard !Task.isCancelled else { return }
            let cover = await BookArtworkCache.shared.artwork(for: audioURLs)
            guard !Task.isCancelled else { return }
            artwork = cover
        }
    }
}

extension BookCoverView {
    init(book: Book, library: LibraryStore, size: CGFloat) {
        self.init(audioURLs: (try? library.audioURLs(for: book)) ?? [], size: size)
    }
}

private struct BookArtwork: Sendable {
    let audioURLs: [URL]
    let image: CGImage?
}

private actor BookArtworkCache {
    static let shared = BookArtworkCache()

    private var recent: [BookArtwork] = []
    private var requests: [[URL]: Task<BookArtwork, Never>] = [:]

    func artwork(for audioURLs: [URL]) async -> BookArtwork {
        guard !audioURLs.isEmpty else {
            return BookArtwork(audioURLs: audioURLs, image: nil)
        }
        if let index = recent.firstIndex(where: { $0.audioURLs == audioURLs }) {
            let artwork = recent.remove(at: index)
            recent.append(artwork)
            return artwork
        }
        if let request = requests[audioURLs] {
            return await request.value
        }

        let request = Task(priority: .utility) {
            let image = await Self.loadImage(from: audioURLs)
            return BookArtwork(audioURLs: audioURLs, image: image)
        }
        requests[audioURLs] = request
        let artwork = await request.value
        requests[audioURLs] = nil

        if recent.count == 24 {
            recent.removeFirst()
        }
        recent.append(artwork)
        return artwork
    }

    private static func loadImage(from audioURLs: [URL]) async -> CGImage? {
        for url in audioURLs where url.isFileURL {
            let asset = AVURLAsset(url: url)
            guard let items = try? await asset.load(.metadata) else { continue }
            for item in items where item.commonKey == .commonKeyArtwork
                || item.identifier == .iTunesMetadataCoverArt
                || item.identifier == .id3MetadataAttachedPicture {
                if let data = try? await item.load(.dataValue), let image = thumbnail(from: data) {
                    return image
                }
            }
        }
        return nil
    }

    private static func thumbnail(from data: Data) -> CGImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }

        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 768,
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions)
    }
}
