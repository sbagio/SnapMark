import AppKit

/// Text style for the capture overlay's "X, Y" and "W × H" labels.
@MainActor
public enum OverlayLabel {
    private static let fontSize: CGFloat = 11

    /// Made once and kept for the life of the app. The overlay redraws on every
    /// mouse move, and on macOS 27 asking for a fresh monospaced system font each
    /// time sometimes returns nil while CoreText frees the previous one on a
    /// background queue. Swift treats that result as non-nil, so the nil reaches
    /// the attribute dictionary and CoreText aborts the app.
    private static let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .medium),
        .foregroundColor: NSColor.white,
    ]

    public static func text(_ string: String) -> NSAttributedString {
        NSAttributedString(string: string, attributes: attributes)
    }
}
