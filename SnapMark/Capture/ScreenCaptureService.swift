import ScreenCaptureKit
import CoreGraphics
import AppKit
import SnapMarkCore

/// The screen to capture, resolved on the main actor where NSScreen lives.
struct CaptureTarget: Sendable {
    let displayID: CGDirectDisplayID
    /// Logical size of the screen, in points.
    let size: CGSize
    let backingScale: CGFloat

    @MainActor
    init?(screen: NSScreen) {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
        displayID = CGDirectDisplayID(number.uint32Value)
        size = screen.frame.size
        backingScale = screen.backingScaleFactor
    }
}

/// Captures a single-frame screenshot of a whole display.
actor ScreenCaptureService {

    enum CaptureError: Error, LocalizedError {
        case noDisplay
        case permissionDenied

        var errorDescription: String? {
            switch self {
            case .noDisplay: return "No display found for the selected screen."
            case .permissionDenied: return "Screen recording permission denied."
            }
        }
    }

    func captureImage(of target: CaptureTarget) async throws -> CGImage {
        // 1. Get shareable content (also triggers permission prompt on first use)
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: true
            )
        } catch {
            Log.capture.error("SCShareableContent failed: \(error.localizedDescription, privacy: .public)")
            throw CaptureError.permissionDenied
        }

        // 2. Match the display by ID. Matching by frame compared SCDisplay.frame
        //    (CG coords, Y-down) with an AppKit rect (Y-up), which never matched a
        //    display stacked above or below the primary and silently captured the
        //    primary instead.
        guard let display = content.displays.first(where: { $0.displayID == target.displayID }) else {
            throw CaptureError.noDisplay
        }

        // 3. The whole display, at full backing resolution.
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(origin: .zero, size: target.size)
        config.width = Int(target.size.width * target.backingScale)
        config.height = Int(target.size.height * target.backingScale)
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.captureResolution = .best
        config.scalesToFit = false

        return try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: config
        )
    }
}
