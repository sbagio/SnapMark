import AppKit
import SnapMarkCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem!
    private let hotkeyManager = HotkeyManager()
    private let captureService = ScreenCaptureService()
    private var overlayController: OverlayWindowController?
    private var isCapturing = false
    private var annotationControllers: [AnnotationWindowController] = []
    private var settingsController: SettingsWindowController?
    private let aboutPanel = AboutPanel()
    private let thumbnails = ThumbnailCache(maxPixelSize: HistoryRowView.previewPixelSize)
    private var menu: NSMenu!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setupMenuBar()

        hotkeyManager.onFire = { [weak self] in
            self?.startCapture()
        }
        hotkeyManager.start()
    }

    // MARK: - Permission

    /// Modal alert shown ONLY when a capture genuinely fails on permission —
    /// never as a preflight. Preflight flags (CGPreflightScreenCaptureAccess)
    /// read stale after every re-sign and falsely nag when rights are fine, so
    /// we attempt the capture and react to the actual result instead.
    private func presentPermissionAlert() {
        // An accessory app isn't active, so an alert can open behind other
        // windows. Briefly activate so it's visible, then restore.
        NSApp.activate()

        let alert = NSAlert()
        alert.messageText = "Screen Recording Permission Needed"
        alert.informativeText = """
        SnapMark needs Screen Recording permission to capture screenshots.

        1. Click "Open System Settings" below.
        2. Enable SnapMark under Screen Recording.
        3. Quit and reopen SnapMark — the permission only takes effect after a restart.
        """
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Later")

        if alert.runModal() == .alertFirstButtonReturn {
            ScreenRecordingPermission.openSystemSettings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkeyManager.stop()
    }

    // MARK: - Menu Bar

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "camera.viewfinder",
                accessibilityDescription: "SnapMark"
            )
            button.image?.isTemplate = true
        }

        menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        // Populated fresh each open via menuNeedsUpdate
    }

    // MARK: - Capture Flow

    @objc func startCapture() {
        // The freeze capture is async. A second hotkey press while it is in flight
        // would start another and present a second overlay over the first, which
        // nothing then owns or dismisses.
        guard !isCapturing else {
            Log.capture.info("Hotkey ignored: a capture is already in flight")
            return
        }
        overlayController?.dismiss()
        overlayController = nil

        // No permission preflight: we just attempt the capture below. Preflight
        // flags go stale after every re-sign and falsely nag when rights are
        // fine. If the capture actually throws, THEN we show the alert.

        let mouseLocation = NSEvent.mouseLocation
        // `NSScreen.screens` can be empty (all displays asleep/locked) — the very
        // case the fallback chain exists to survive — so never force-index it.
        guard let cursorScreen = NSScreen.screens.first(where: {
            $0.frame.contains(mouseLocation)
        }) ?? NSScreen.main ?? NSScreen.screens.first else {
            Log.capture.error("No active display available for capture")
            return
        }
        guard let target = CaptureTarget(screen: cursorScreen) else {
            Log.capture.error("Screen has no display ID: \(cursorScreen.localizedName, privacy: .public)")
            return
        }

        isCapturing = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isCapturing = false }
            // Freeze the screen BEFORE presenting any overlay, so the bitmap
            // captures the state at hotkey time (open dropdowns included).
            let frozenImage: CGImage
            do {
                frozenImage = try await self.captureService.captureImage(of: target)
            } catch {
                Log.capture.error("Freeze capture failed: \(error.localizedDescription, privacy: .public)")
                self.presentPermissionAlert()
                return
            }

            let controller = OverlayWindowController(
                frozenImage: frozenImage,
                captureScreen: cursorScreen
            )
            self.overlayController = controller

            controller.onCaptureComplete = { [weak self] cgImage, screenRect in
                guard let self else { return }
                self.overlayController = nil
                self.openInEditor(cgImage: cgImage, screenRect: screenRect)
                self.updateActivationPolicy()
            }
            controller.onCancel = { [weak self] in
                guard let self else { return }
                self.overlayController = nil
                self.updateActivationPolicy()
            }

            // Promote before presenting and stay promoted through the handoff to the
            // editor; see updateActivationPolicy.
            self.updateActivationPolicy()
            controller.present()
        }
    }

    @objc private func takeSystemScreenshot(_ sender: NSMenuItem) {
        guard let shortcut = sender.representedObject as? SystemScreenshotShortcut else { return }
        SystemScreenshot.take(shortcut)
    }

    // MARK: - Open in Editor

    private func openInEditor(cgImage: CGImage, screenRect: CGRect) {
        let annotationController = AnnotationWindowController(
            image: cgImage,
            screenRect: screenRect
        )
        annotationControllers.append(annotationController)
        annotationController.onClose = { [weak self, weak annotationController] in
            guard let self else { return }
            self.annotationControllers.removeAll { $0 === annotationController }
            self.updateActivationPolicy()
        }
        annotationController.showWindow(nil)
    }

    // MARK: - Activation Policy

    /// SnapMark is a menu-bar app, so it sits at `.accessory` at rest. It must be
    /// `.regular` whenever it owns an on-screen window: macOS 27 refuses an
    /// activation request from an `.accessory` app, which left the editor visible
    /// but never key — ⌘C went to whatever app was still frontmost instead.
    ///
    /// Policy is owned here, in one place, because the bug was caused by demoting
    /// in the gap between the overlay closing and the editor opening.
    private func updateActivationPolicy() {
        let ownsWindows = overlayController != nil || !annotationControllers.isEmpty
            || settingsController != nil
        let desired: NSApplication.ActivationPolicy = ownsWindows ? .regular : .accessory
        guard NSApp.activationPolicy() != desired else { return }
        NSApp.setActivationPolicy(desired)
    }

    // MARK: - Settings

    @objc private func showSettings() {
        let controller = settingsController ?? SettingsWindowController(hotkeys: hotkeyManager)
        settingsController = controller
        controller.onClose = { [weak self] in
            self?.settingsController = nil
            self?.updateActivationPolicy()
        }
        updateActivationPolicy()
        controller.showWindow(nil)
    }

    // MARK: - About

    /// The version sits in the title so it can be read without opening the panel.
    private var aboutTitle: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        // A bare `swift run` binary has no Info.plist, so no version.
        return ["About SnapMark", version.map { "v\($0)" }].compactMap { $0 }.joined(separator: " ")
    }

    @objc private func showAbout() {
        aboutPanel.show()
    }

    // MARK: - Open History Item

    @objc private func openHistoryItem(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        openHistoryItem(at: url)
    }

    private func openHistoryItem(at url: URL) {
        guard
            let data    = try? Data(contentsOf: url),
            let nsImage = NSImage(data: data),
            let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else {
            Log.storage.error("Could not open history item at \(url.path, privacy: .public)")
            presentHistoryItemAlert("Couldn't Open Screenshot", url: url)
            return
        }

        // Use NSImage.size (logical points) not cgImage.width/height (pixels)
        // so the editor window is correctly sized on Retina displays.
        let size = nsImage.size
        openInEditor(cgImage: cgImage, screenRect: CGRect(origin: .zero, size: size))
    }

    private func copyHistoryItem(at url: URL) {
        do {
            try ExportService.copyToClipboard(pngAt: url)
        } catch {
            Log.storage.error("Could not copy history item: \(error.localizedDescription, privacy: .public)")
            presentHistoryItemAlert("Couldn't Copy Screenshot", url: url)
        }
    }

    private func revealHistoryItem(at url: URL) {
        // Finder silently does nothing when asked to select a missing file.
        guard FileManager.default.fileExists(atPath: url.path) else {
            Log.storage.error("Could not reveal history item at \(url.path, privacy: .public)")
            presentHistoryItemAlert("Couldn't Show Screenshot", url: url)
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func presentHistoryItemAlert(_ message: String, url: URL) {
        // An accessory app isn't active, so the alert could open behind other windows.
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = "The file may have been moved or deleted:\n\(url.lastPathComponent)"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

// MARK: - NSMenuDelegate

extension AppDelegate: NSMenuDelegate {
    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        for case let row as HistoryRowView in menu.items.map(\.view) {
            row.isHighlighted = row.enclosingMenuItem === item
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        // Capture
        let captureItem = NSMenuItem(
            title: "Capture  \(Preferences.captureHotkey().displayString)",
            action: #selector(startCapture),
            keyEquivalent: ""
        )
        captureItem.target = self
        setIcon("camera.viewfinder", on: captureItem)
        menu.addItem(captureItem)

        addSystemShortcuts(to: menu)

        // History items — inline, no submenu
        let history = HistoryStore.shared.loadItems()
        let showsPreviews = Preferences.showsMenuPreviews()
        thumbnails.prune(keeping: showsPreviews ? history.map(\.url) : [])
        if !history.isEmpty {
            menu.addItem(.separator())
            for item in history {
                let name = item.url.lastPathComponent
                let ext  = item.url.pathExtension
                let stem = item.url.deletingPathExtension().lastPathComponent
                let maxLen = 30   // fits "SnapMark-2026-04-10-184621.png"
                let title: String
                if name.count <= maxLen {
                    title = name
                } else {
                    let extPart  = ext.isEmpty ? "" : ".\(ext)"
                    let stemMax  = maxLen - extPart.count - 1   // 1 for "…"
                    title = String(stem.prefix(stemMax)) + "…" + extPart
                }
                let menuItem = NSMenuItem(title: title, action: #selector(openHistoryItem(_:)), keyEquivalent: "")
                menuItem.target = self
                menuItem.representedObject = item.url
                let url = item.url
                let row = HistoryRowView(
                    title: title,
                    showsPreview: showsPreviews,
                    onOpen: { [weak self] in self?.openHistoryItem(at: url) },
                    onCopy: { [weak self] in self?.copyHistoryItem(at: url) },
                    onReveal: { [weak self] in self?.revealHistoryItem(at: url) }
                )
                menuItem.view = row
                if showsPreviews {
                    row.preview = thumbnails.cached(url)
                    if row.preview == nil {
                        Task { [weak row, thumbnails] in row?.preview = await thumbnails.load(url) }
                    }
                }
                menu.addItem(menuItem)
            }
        }

        menu.addItem(.separator())

        let aboutItem = NSMenuItem(title: aboutTitle, action: #selector(showAbout), keyEquivalent: "")
        aboutItem.target = self
        setIcon("info.circle", on: aboutItem)
        menu.addItem(aboutItem)
        let settingsItem = NSMenuItem(
            title: "Settings\u{2026}", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        setIcon("gearshape", on: settingsItem)
        menu.addItem(settingsItem)
        let quitItem = NSMenuItem(
            title: "Quit SnapMark",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        setIcon("power", on: quitItem)
        menu.addItem(quitItem)
    }

    /// The macOS screenshot actions ticked in Settings.
    private func addSystemShortcuts(to menu: NSMenu) {
        let shortcuts = Preferences.menuSystemShortcuts()
        guard !shortcuts.isEmpty else { return }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "Native macOS"))
        let settings = SystemScreenshotShortcut.storedSettings()
        for shortcut in shortcuts {
            // Still useful with its shortcut switched off, just without keys to show.
            let title = [shortcut.title, shortcut.keys(in: settings, display: \.displayString)].compactMap { $0 }
            let item = NSMenuItem(
                title: title.joined(separator: "  "),
                action: #selector(takeSystemScreenshot(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = shortcut
            setIcon(shortcut.symbolName, on: item)
            menu.addItem(item)
        }
    }

    private func setIcon(_ symbol: String, on item: NSMenuItem) {
        // Decorative: the item's title already says what it does.
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        // macOS 27 hides menu icons unless asked not to. The compiler check keeps the
        // app building with older SDKs, which don't have the property.
        #if compiler(>=6.4)
        if #available(macOS 27, *) { item.preferredImageVisibility = .visible }
        #endif
    }
}
