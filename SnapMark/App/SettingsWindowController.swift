import AppKit
import SnapMarkCore

/// The Settings window. Changes apply at once; the menu reads them each time it opens.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {

    private enum Metrics {
        static let margin: CGFloat = 20
        static let rowSpacing: CGFloat = 12
        static let columnSpacing: CGFloat = 8
        static let recorderWidth: CGFloat = 130
        static let folderWidth: CGFloat = 200
        static let contentWidth: CGFloat = 520
        static let sectionSpacing: CGFloat = 16
        static let referenceRowSpacing: CGFloat = 5
        static let referenceSectionSpacing: CGFloat = 8
        static let referenceColumnSpacing: CGFloat = 40
    }

    var onClose: (() -> Void)?

    private let hotkeys: HotkeyManager
    private let recorder = ShortcutRecorderButton(hotkey: Preferences.captureHotkey())
    /// How to record a shortcut, or why the last one was refused.
    private let shortcutNote = NSTextField(labelWithString: "")
    private let captureKeys = NSTextField(labelWithString: "")
    private let folderLabel = NSTextField(labelWithString: "")
    private lazy var resetShortcut = button("Reset", #selector(resetShortcutClicked))
    private lazy var resetFolder = button("Reset", #selector(resetFolderClicked))

    init(hotkeys: HotkeyManager) {
        self.hotkeys = hotkeys
        // A panel closes on Esc, which matters here: a menu-bar app has no ⌘W.
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        panel.title = "SnapMark Settings"
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        super.init(window: panel)
        panel.delegate = self
        panel.contentView = makeContent()
        panel.setContentSize(NSSize(
            width: Metrics.contentWidth, height: panel.contentView?.fittingSize.height ?? 0))
        panel.center()
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func showWindow(_ sender: Any?) {
        NSApp.activate()
        window?.makeKeyAndOrderFront(sender)
    }

    // MARK: - Layout

    private func makeContent() -> NSView {
        recorder.onBegin = { [weak self] in
            self?.showShortcutHint()
            self?.hotkeys.suspend()
        }
        recorder.onEnd = { [weak self] hotkey in self?.recordingEnded(with: hotkey) }
        recorder.widthAnchor.constraint(equalToConstant: Metrics.recorderWidth).isActive = true
        shortcutNote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        showShortcutHint()

        folderLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.widthAnchor.constraint(
            lessThanOrEqualToConstant: Metrics.folderWidth).isActive = true

        let previews = NSButton(
            checkboxWithTitle: "Show screenshot previews",
            target: self,
            action: #selector(previewsToggled(_:))
        )
        previews.state = Preferences.showsMenuPreviews() ? .on : .off

        let grid = NSGridView(views: [
            [rowLabel("Capture shortcut:"), row([recorder, resetShortcut])],
            [NSGridCell.emptyContentView, shortcutNote],
            [rowLabel("Save folder:"),
             row([folderLabel, button("Choose\u{2026}", #selector(chooseFolderClicked)), resetFolder])],
            [rowLabel("Menu:"), previews],
        ])
        grid.rowSpacing = Metrics.rowSpacing
        grid.columnSpacing = Metrics.columnSpacing
        grid.rowAlignment = .firstBaseline
        grid.column(at: 0).xPlacement = .trailing
        keepOwnSize(grid)
        grid.row(at: 1).topPadding = -Metrics.columnSpacing

        let separator = NSBox()
        separator.boxType = .separator
        let references = NSStackView(views: [makeSnapMarkReference(), makeSystemReference()])
        references.alignment = .top
        references.spacing = Metrics.referenceColumnSpacing

        let content = NSStackView(views: [grid, separator, references])
        content.orientation = .vertical
        content.spacing = Metrics.sectionSpacing
        content.edgeInsets = NSEdgeInsets(
            top: Metrics.margin, left: Metrics.margin, bottom: Metrics.margin, right: Metrics.margin)
        return content
    }

    private func makeSnapMarkReference() -> NSView {
        let keys = { NSTextField(labelWithString: $0) }
        return makeReference([
            ("SnapMark, from any app", [("Capture", captureKeys)]),
            ("SnapMark, in the editor", [
                ("Copy", keys("⌘C")),
                ("Save", keys("⌘S")),
                ("Copy and save", keys("⌘↩")),
                ("Undo", keys("⌘Z")),
                ("Cancel", keys("Esc")),
            ]),
        ])
    }

    /// Read from System Settings, so changed or switched-off shortcuts show as they are.
    private func makeSystemReference() -> NSView {
        let settings = SystemScreenshotShortcut.storedSettings()
        var rows = SystemScreenshotShortcut.allCases.map { shortcut in
            (shortcut.title, shortcut.current(in: settings)?.displayString ?? "Off")
        }
        if let area = SystemScreenshotShortcut.saveArea.current(in: settings),
           let index = rows.firstIndex(where: { $0.0 == SystemScreenshotShortcut.saveArea.title }) {
            rows.insert(("Save a window", "\(area.displayString), then Space"), at: index + 1)
        }
        return makeReference([
            ("macOS, from any app", rows.map { ($0.0, NSTextField(labelWithString: $0.1)) }),
        ])
    }

    /// One grid for all sections, so their key columns line up.
    private func makeReference(_ sections: [(title: String, rows: [(String, NSTextField)])]) -> NSView {
        let size = NSFont.smallSystemFontSize
        let grid = NSGridView()
        var nameWidth: CGFloat = 0
        for section in sections {
            let header = NSTextField(labelWithString: section.title)
            header.font = .boldSystemFont(ofSize: size)
            let headerRow = grid.addRow(with: [header, NSGridCell.emptyContentView])
            headerRow.mergeCells(in: NSRange(location: 0, length: 2))
            if grid.numberOfRows > 1 { headerRow.topPadding = Metrics.referenceSectionSpacing }
            for (name, keys) in section.rows {
                let label = NSTextField(labelWithString: name)
                label.font = .systemFont(ofSize: size)
                label.textColor = .secondaryLabelColor
                nameWidth = max(nameWidth, label.intrinsicContentSize.width)
                keys.font = .systemFont(ofSize: size)
                grid.addRow(with: [label, keys])
            }
        }
        // A header can be wider than its rows. Without a set width, either column could take
        // the slack, and the keys moved whenever the window was laid out again.
        grid.column(at: 0).width = nameWidth
        grid.rowSpacing = Metrics.referenceRowSpacing
        grid.columnSpacing = Metrics.sectionSpacing
        keepOwnSize(grid)
        return grid
    }

    /// Stops the surrounding stack from stretching a grid's rows and columns to fill the
    /// space. Below the labels' own resistance, so it never truncates them.
    private func keepOwnSize(_ grid: NSGridView) {
        grid.setContentHuggingPriority(.windowSizeStayPut, for: .horizontal)
        grid.setContentHuggingPriority(.windowSizeStayPut, for: .vertical)
    }

    private func rowLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.alignment = .right
        return label
    }

    private func row(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.alignment = .firstBaseline
        stack.spacing = Metrics.columnSpacing
        return stack
    }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        NSButton(title: title, target: self, action: action)
    }

    private func refresh() {
        recorder.hotkey = Preferences.captureHotkey()
        captureKeys.stringValue = recorder.hotkey.displayString
        resetShortcut.isHidden = recorder.hotkey == .standard
        let path = Preferences.saveFolder().path
        folderLabel.stringValue = (path as NSString).abbreviatingWithTildeInPath
        folderLabel.toolTip = path
        resetFolder.isHidden = !Preferences.hasCustomSaveFolder()
    }

    // MARK: - Shortcut

    private func showShortcutHint() {
        shortcutNote.textColor = .secondaryLabelColor
        shortcutNote.stringValue = "Click the shortcut, then press a new one."
    }

    private func recordingEnded(with hotkey: Hotkey?) {
        if let hotkey { apply(hotkey) }
        // Covers a cancelled or refused recording; does nothing after a change.
        hotkeys.resume()
    }

    private func apply(_ hotkey: Hotkey) {
        do {
            try hotkeys.change(to: hotkey)
            showShortcutHint()
        } catch {
            shortcutNote.textColor = .systemRed
            shortcutNote.stringValue = "\(hotkey.displayString): \(error.localizedDescription)"
        }
        refresh()
    }

    @objc private func resetShortcutClicked() {
        recorder.cancelRecording()
        apply(.standard)
    }

    // MARK: - Save folder

    @objc private func chooseFolderClicked() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = Preferences.saveFolder()
        panel.message = "Choose where SnapMark saves screenshots."
        panel.prompt = "Choose"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Preferences.setSaveFolder(url)
            Log.storage.info("Save folder set to \(url.path, privacy: .public)")
            self?.refresh()
        }
    }

    @objc private func resetFolderClicked() {
        Preferences.resetSaveFolder()
        Log.storage.info("Save folder reset to \(Preferences.saveFolder().path, privacy: .public)")
        refresh()
    }

    // MARK: - Previews

    @objc private func previewsToggled(_ sender: NSButton) {
        Preferences.setShowsMenuPreviews(sender.state == .on)
    }

    // MARK: - NSWindowDelegate

    /// Leaving mid-recording must not leave the capture shortcut switched off.
    func windowDidResignKey(_ notification: Notification) {
        recorder.cancelRecording()
    }

    func windowWillClose(_ notification: Notification) {
        recorder.cancelRecording()
        onClose?()
    }
}
