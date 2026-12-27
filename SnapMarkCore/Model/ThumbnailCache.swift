import CoreGraphics
import Foundation
import ImageIO

/// Small versions of history files for the menu. Full-size captures take long enough
/// to decode that doing it as the menu opens would delay it, so loading happens off
/// the main actor and results are kept. History files never change once written.
@MainActor
public final class ThumbnailCache {

    private let maxPixelSize: Int
    private var images: [URL: CGImage] = [:]

    public init(maxPixelSize: Int) {
        self.maxPixelSize = maxPixelSize
    }

    public func cached(_ url: URL) -> CGImage? {
        images[url]
    }

    /// Nil when the file is missing or unreadable.
    public func load(_ url: URL) async -> CGImage? {
        if let image = images[url] { return image }
        let limit = maxPixelSize
        let image = await Task.detached(priority: .userInitiated) {
            Self.makeThumbnail(of: url, maxPixelSize: limit)
        }.value
        guard let image else {
            Log.storage.error("Could not make a thumbnail of \(url.path, privacy: .public)")
            return nil
        }
        images[url] = image
        return image
    }

    public func prune(keeping urls: [URL]) {
        let kept = Set(urls)
        images = images.filter { kept.contains($0.key) }
    }

    nonisolated private static func makeThumbnail(of url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
