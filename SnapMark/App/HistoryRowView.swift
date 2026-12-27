import AppKit
import SnapMarkCore

/// A recent-screenshot row in the menu: click the name to reopen it in the editor,
/// or one of the trailing icons to copy it or show it in Finder.
///
/// AppKit leaves highlighting and clicks to the view once a menu item has one, so
/// this mimics a standard row.
@MainActor
final class HistoryRowView: NSView {

    private enum Metrics {
        static let rowHeight: CGFloat = 24
        static let textInset: CGFloat = 16
        static let trailingInset: CGFloat = 12
        static let textToIcons: CGFloat = 16
        static let iconSpacing: CGFloat = 2
        static let highlightInset: CGFloat = 5
        static let highlightRadius: CGFloat = 7
    }

    var isHighlighted = false {
        didSet {
            guard isHighlighted != oldValue else { return }
            updateColors()
            needsDisplay = true
            // Keys reach a row only as first responder; see keyDown.
            if isHighlighted { window?.makeFirstResponder(self) }
        }
    }

    private let label: NSTextField
    private let copyButton: MenuIconButton
    private let revealButton: MenuIconButton
    private let onOpen: @MainActor () -> Void
    private let onCopy: @MainActor () -> Void
    private let onReveal: @MainActor () -> Void

    init(
        title: String,
        onOpen: @escaping @MainActor () -> Void,
        onCopy: @escaping @MainActor () -> Void,
        onReveal: @escaping @MainActor () -> Void
    ) {
        label = NSTextField(labelWithString: title)
        copyButton = MenuIconButton(symbol: "doc.on.doc", label: "Copy")
        revealButton = MenuIconButton(symbol: "folder", label: "Show in Finder")
        self.onOpen = onOpen
        self.onCopy = onCopy
        self.onReveal = onReveal
        super.init(frame: .zero)

        label.font = .menuFont(ofSize: 0)
        copyButton.target = self
        copyButton.action = #selector(copyClicked)
        revealButton.target = self
        revealButton.action = #selector(revealClicked)

        for view in [label, copyButton, revealButton] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Metrics.rowHeight),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Metrics.textInset),
            copyButton.leadingAnchor.constraint(
                greaterThanOrEqualTo: label.trailingAnchor, constant: Metrics.textToIcons),
            revealButton.leadingAnchor.constraint(
                equalTo: copyButton.trailingAnchor, constant: Metrics.iconSpacing),
            revealButton.trailingAnchor.constraint(
                equalTo: trailingAnchor, constant: -Metrics.trailingInset),
        ])
        // The menu sizes itself from the frame, then stretches rows to its width.
        frame.size = fittingSize
        autoresizingMask = .width
        updateColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - Appearance

    override func draw(_ dirtyRect: NSRect) {
        guard isHighlighted else { return }
        NSColor.selectedContentBackgroundColor.setFill()
        NSBezierPath(
            roundedRect: bounds.insetBy(dx: Metrics.highlightInset, dy: 0),
            xRadius: Metrics.highlightRadius,
            yRadius: Metrics.highlightRadius
        ).fill()
    }

    private func updateColors() {
        label.textColor = isHighlighted ? .selectedMenuItemTextColor : .labelColor
        for button in [copyButton, revealButton] {
            button.contentTintColor = isHighlighted ? .selectedMenuItemTextColor : .secondaryLabelColor
        }
    }

    // MARK: - Actions

    /// The row takes every mouse event and picks the action by position on mouse-up,
    /// so press-drag-release works as it does on standard items. The buttons are still
    /// real controls, which is what VoiceOver presses.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    /// Waits for the release itself, as NSButton does: the menu's own event loop does
    /// not reliably hand the matching mouse-up back to the view.
    override func mouseDown(with event: NSEvent) {
        if let release = window?.nextEvent(matching: .leftMouseUp) { mouseUp(with: release) }
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if copyButton.frame.contains(point) {
            closeMenu(then: onCopy)
        } else if revealButton.frame.contains(point) {
            closeMenu(then: onReveal)
        } else if bounds.contains(point) {
            closeMenu(then: onOpen)
        }
    }

    /// Only while highlighted: a row that is always focusable takes focus as the menu
    /// opens, and the first arrow press then starts from it instead of the top.
    override var acceptsFirstResponder: Bool { isHighlighted }

    /// AppKit does not run a menu item's action on Return once the item has a view.
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case EditorKeys.returnKey, EditorKeys.keypadEnter: closeMenu(then: onOpen)
        default: super.keyDown(with: event)
        }
    }

    @objc private func copyClicked() {
        closeMenu(then: onCopy)
    }

    @objc private func revealClicked() {
        closeMenu(then: onReveal)
    }

    /// Menu tracking runs its own event loop. Default mode resumes only once that
    /// has ended, so an alert or window never opens underneath a live menu.
    private func closeMenu(then action: @escaping @MainActor () -> Void) {
        enclosingMenuItem?.menu?.cancelTracking()
        RunLoop.main.perform(inModes: [.default]) {
            MainActor.assumeIsolated { action() }
        }
    }
}

/// A borderless SF Symbol button that shows a backing while the pointer is over it,
/// so it reads as a separate target from the row around it.
@MainActor
private final class MenuIconButton: NSButton {

    private static let size = NSSize(width: 24, height: 20)
    private static let hoverRadius: CGFloat = 5
    private static let hoverAlpha: CGFloat = 0.25

    private var isHovered = false {
        didSet { needsDisplay = true }
    }

    init(symbol: String, label: String) {
        super.init(frame: .zero)
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        imagePosition = .imageOnly
        isBordered = false
        toolTip = label
        setAccessibilityLabel(label)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var intrinsicContentSize: NSSize { Self.size }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            NSColor.white.withAlphaComponent(Self.hoverAlpha).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: Self.hoverRadius, yRadius: Self.hoverRadius).fill()
        }
        super.draw(dirtyRect)
    }
}
