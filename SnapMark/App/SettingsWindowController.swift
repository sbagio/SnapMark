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
        static let tickSpacing: CGFloat = 4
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
        let row = { (name: String, keys: String) in
            (self.referenceLabel(name, color: .secondaryLabelColor) as NSView,
             self.referenceLabel(keys) as NSView)
        }
        captureKeys.font = Self.referenceFont
        return makeReference([
            ("SnapMark, from any app", [
                (referenceLabel("Capture", color: .secondaryLabelColor), captureKeys),
            ]),
            ("SnapMark, in the editor", [
                row("Copy", "⌘C"),
                row("Save", "⌘S"),
                row("Copy and save", "⌘↩"),
                row("Undo", "⌘Z"),
                row("Cancel", "Esc"),
            ]),
        ])
    }

    /// Keys are read from System Settings, so changed or switched-off shortcuts show as
    /// they are. Each row can be clicked, or ticked to add it to the menu.
    private func makeSystemReference() -> NSView {
        let settings = SystemScreenshotShortcut.storedSettings()
        let shown = Preferences.menuSystemShortcuts()
        let rows = SystemScreenshotShortcut.allCases.map { shortcut -> (NSView, NSView) in
            let id = NSUserInterfaceItemIdentifier(shortcut.rawValue)
            let tick = NSButton(
                checkboxWithTitle: "", target: self, action: #selector(showInMenuToggled(_:)))
            tick.identifier = id
            tick.controlSize = .small
            tick.state = shown.contains(shortcut) ? .on : .off
            tick.toolTip = "Show in the SnapMark menu"
            tick.setAccessibilityLabel("Show \u{201C}\(shortcut.title)\u{201D} in the SnapMark menu")

            let name = referenceButton(shortcut.title, color: .linkColor)
            let keys = referenceButton(shortcut.keys(in: settings, display: \.displayString) ?? "Off", color: .labelColor)
            for button in [name, keys] {
                button.identifier = id
                button.toolTip = "Click to use it now"
            }
            // The same action as the name, so it would only be read out twice.
            keys.setAccessibilityElement(false)
            let cell = NSStackView(views: [tick, name])
            // Without a title the checkbox has no useful baseline to align to.
            cell.alignment = .centerY
            cell.spacing = Metrics.tickSpacing
            return (cell, keys)
        }
        return makeReference([("Native macOS, from any app", rows)],
                             note: "Click to use. Tick to show in the menu.")
    }

    /// One grid for all sections, so their key columns line up.
    private func makeReference(
        _ sections: [(title: String, rows: [(NSView, NSView)])], note: String? = nil
    ) -> NSView {
        let grid = NSGridView()
        grid.yPlacement = .center
        var nameWidth: CGFloat = 0
        let addWideRow = { (view: NSView) -> NSGridRow in
            let row = grid.addRow(with: [view, NSGridCell.emptyContentView])
            row.mergeCells(in: NSRange(location: 0, length: 2))
            return row
        }
        for section in sections {
            let header = NSTextField(labelWithString: section.title)
            header.font = .boldSystemFont(ofSize: Self.referenceFont.pointSize)
            let headerRow = addWideRow(header)
            if grid.numberOfRows > 1 { headerRow.topPadding = Metrics.referenceSectionSpacing }
            for (name, keys) in section.rows {
                nameWidth = max(nameWidth, name.fittingSize.width)
                grid.addRow(with: [name, keys])
            }
        }
        if let note {
            _ = addWideRow(referenceLabel(note, color: .secondaryLabelColor))
        }
        // A header can be wider than its rows. Without a set width, either column could take
        // the slack, and the keys moved whenever the window was laid out again.
        grid.column(at: 0).width = nameWidth
        grid.rowSpacing = Metrics.referenceRowSpacing
        grid.columnSpacing = Metrics.sectionSpacing
        keepOwnSize(grid)
        return grid
    }

    private static let referenceFont = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)

    private func referenceLabel(_ text: String, color: NSColor = .labelColor) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = Self.referenceFont
        label.textColor = color
        return label
    }

    private func referenceButton(_ title: String, color: NSColor) -> NSButton {
        let button = button(title, #selector(systemShortcutClicked(_:)))
        button.isBordered = false
        button.alignment = .left
        button.attributedTitle = NSAttributedString(
            string: title, attributes: [.font: Self.referenceFont, .foregroundColor: color])
        return button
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

    // MARK: - macOS shortcuts

    @objc private func showInMenuToggled(_ sender: NSButton) {
        guard let shortcut = systemShortcut(of: sender) else { return }
        Preferences.setShowsInMenu(sender.state == .on, shortcut)
    }

    /// Settings steps out of the way, so it isn't in the picture, and comes back after.
    /// The macOS tools stay on screen until dismissed, so for those it stays open.
    @objc private func systemShortcutClicked(_ sender: NSButton) {
        guard let shortcut = systemShortcut(of: sender) else { return }
        guard shortcut != .tools else { return SystemScreenshot.take(shortcut) }
        window?.orderOut(nil)
        SystemScreenshot.take(shortcut) { [weak self] in self?.showWindow(nil) }
    }

    private func systemShortcut(of button: NSButton) -> SystemScreenshotShortcut? {
        button.identifier.flatMap { SystemScreenshotShortcut(rawValue: $0.rawValue) }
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
