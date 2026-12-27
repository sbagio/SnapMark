import AppKit
import SnapMarkCore

/// Takes macOS's own screenshots, as its shortcuts do. Running the system's tools needs
/// only the Screen Recording permission SnapMark already has; sending the key presses
/// would need control of the whole Mac.
@MainActor
enum SystemScreenshot {

    private static let captureTool = URL(fileURLWithPath: "/usr/sbin/screencapture")
    private static let toolsApp = URL(
        fileURLWithPath: "/System/Applications/Utilities/Screenshot.app")
    /// Long enough for the menu or window that was clicked to fade out of the picture.
    private static let fadeOut: Duration = .milliseconds(300)

    /// `onFinish` runs once the screenshot was taken or cancelled.
    static func take(
        _ shortcut: SystemScreenshotShortcut, onFinish: @escaping @MainActor () -> Void = {}
    ) {
        Task {
            defer { onFinish() }
            do {
                guard let arguments = shortcut.captureArguments else {
                    try await NSWorkspace.shared.openApplication(
                        at: toolsApp, configuration: NSWorkspace.OpenConfiguration())
                    return
                }
                try await Task.sleep(for: fadeOut)
                let status = try await run(arguments)
                // Also non-zero when the user cancels, so it is not worth an alert.
                Log.capture.info("screencapture \(shortcut.rawValue, privacy: .public) exited with \(status)")
            } catch {
                Log.capture.error("macOS screenshot failed: \(error.localizedDescription, privacy: .public)")
                NSApp.activate()
                NSAlert(error: error).runModal()
            }
        }
    }

    private static func run(_ arguments: [String]) async throws -> Int32 {
        let process = Process()
        process.executableURL = captureTool
        process.arguments = arguments
        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                // It never started, so the handler above won't run.
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }
}
