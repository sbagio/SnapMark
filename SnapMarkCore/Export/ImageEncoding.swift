import AppKit

public extension NSImage {
    /// PNG-encodes the image, or returns nil if it has no bitmap representation.
    /// Shared by HistoryStore and ExportService so the encode path lives once.
    func pngData() -> Data? {
        guard
            let tiff   = tiffRepresentation,
            let bitmap = NSBitmapImageRep(data: tiff)
        else { return nil }
        return bitmap.representation(using: .png, properties: [:])
    }
}

/// Builds the timestamped `SnapMark-…​.png` filename used for both saved
/// screenshots and history items.
public enum ScreenshotFilename {
    private static let prefix = "SnapMark-"
    private static let fileExtension = "png"

    public static func timestamped(date: Date = Date()) -> String {
        "\(prefix)\(stamp(date)).\(fileExtension)"
    }

    /// A URL in `directory` that no file occupies yet. The stamp has one-second
    /// resolution, so two saves in the same second get `-2`, `-3`, … rather than
    /// the second one replacing the first.
    public static func uniqueURL(in directory: URL, date: Date = Date()) -> URL {
        let base = "\(prefix)\(stamp(date))"
        var candidate = directory.appendingPathComponent("\(base).\(fileExtension)")
        var suffix = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(base)-\(suffix).\(fileExtension)")
            suffix += 1
        }
        return candidate
    }

    private static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter.string(from: date)
    }
}
