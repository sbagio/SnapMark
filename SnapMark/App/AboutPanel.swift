import AppKit

/// The standard macOS About panel, closed by clicking anywhere else.
@MainActor
final class AboutPanel: NSObject {

    private weak var panel: NSWindow?
    private var clickMonitor: Any?

    func show() {
        // An accessory app isn't active, so the panel could open behind other windows.
        NSApp.activate()
        let alreadyVisible = NSApp.windows.filter(\.isVisible)
        NSApp.orderFrontStandardAboutPanel(options: options)

        // AppKit doesn't hand back its panel, so take the window that just appeared.
        // None did if it was already open, and then it is already being watched.
        if let opened = NSApp.windows.first(where: { $0.isVisible && !alreadyVisible.contains($0) }) {
            watch(opened)
        }
        // macOS can refuse the activation above, which leaves the panel behind.
        panel?.orderFrontRegardless()
    }

    // MARK: - Closing

    private func watch(_ opened: NSWindow) {
        stopWatching()
        panel = opened
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(closePanel),
                           name: NSWindow.didResignKeyNotification, object: opened)
        center.addObserver(self, selector: #selector(stopWatching),
                           name: NSWindow.willCloseNotification, object: opened)
        // If the activation was refused the panel never was key, so it can't resign.
        // This sees clicks in other apps, and needs no permission for mouse events.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.closePanel() }
        }
    }

    @objc private func closePanel() {
        panel?.close()
    }

    @objc private func stopWatching() {
        NotificationCenter.default.removeObserver(self)
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        panel = nil
    }

    // MARK: - Content

    /// Adds a link to the repo, and the version's date, which scripts/build-app.sh
    /// stamps into Info.plist. Without a date the panel shows its usual "Version 1.2.3 (4)".
    private var options: [NSApplication.AboutPanelOptionKey: Any] {
        var options: [NSApplication.AboutPanelOptionKey: Any] = [.credits: Self.repositoryLink]
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
           let date = Bundle.main.object(forInfoDictionaryKey: "SnapMarkVersionDate") as? Date {
            let stamp = DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .short)
            options[.applicationVersion] = "\(version) (\(build)) \u{2013} \(stamp)"
            // Empty drops the panel's own "(build)", which would follow the date.
            options[.version] = ""
        }
        return options
    }

    private static var repositoryLink: NSAttributedString {
        let address = "github.com/sbagio/SnapMark"
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        return NSAttributedString(string: address, attributes: [
            .link: "https://\(address)",
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .paragraphStyle: centered,
        ])
    }
}
