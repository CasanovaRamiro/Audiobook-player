import AVFoundation
import AudiobookCore
import ImageIO
import SwiftUI

struct BookCoverView: View {
    let audioURLs: [URL]
    let size: CGFloat
    let allowsPreview: Bool
    @State private var artwork: BookArtwork?
    @State private var isShowingPreview = false

    private var loadedImage: CGImage? {
        guard let artwork, artwork.audioURLs == audioURLs else { return nil }
        return artwork.image
    }

    var body: some View {
        let image = loadedImage
        Group {
            if allowsPreview, let image {
                Button {
                    isShowingPreview = true
                } label: {
                    thumbnail(image)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(7)
                                .background(.black.opacity(0.6), in: Circle())
                                .padding(8)
                                .accessibilityHidden(true)
                        }
                        .contentShape(.rect(cornerRadius: size / 4))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("View full-screen book cover")
                .fullScreenCover(isPresented: $isShowingPreview) {
                    coverPreview(image)
                }
            } else {
                thumbnail(image)
                    .accessibilityHidden(true)
            }
        }
        .task(id: audioURLs) {
            guard !Task.isCancelled else { return }
            let cover = await BookArtworkCache.shared.artwork(for: audioURLs)
            guard !Task.isCancelled else { return }
            artwork = cover
        }
    }

    private func thumbnail(_ image: CGImage?) -> some View {
        Group {
            if let image {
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
    }

    private func coverPreview(_ image: CGImage) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Button {
                isShowingPreview = false
            } label: {
                Label("Close", systemImage: "xmark")
                    .font(.headline)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .padding(.horizontal, 12)

            Image(image, scale: 1, label: Text("Book cover"))
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background {
            Color.black.ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) {
            isShowingPreview = false
        }
    }
}

extension BookCoverView {
    init(book: Book, library: LibraryStore, size: CGFloat, allowsPreview: Bool = false) {
        self.init(audioURLs: (try? library.audioURLs(for: book)) ?? [], size: size, allowsPreview: allowsPreview)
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
