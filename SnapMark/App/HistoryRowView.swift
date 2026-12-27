import AppKit
import SnapMarkCore

/// A recent-screenshot row in the menu, with an optional thumbnail: click the name to reopen it in the editor,
/// or one of the trailing icons to copy it or show it in Finder.
///
/// AppKit leaves highlighting and clicks to the view once a menu item has one, so
/// this mimics a standard row.
@MainActor
final class HistoryRowView: NSView {

    private enum Metrics {
        static let rowHeight: CGFloat = 24
        static let leadingInset: CGFloat = 16
        static let trailingInset: CGFloat = 12
        static let textToIcons: CGFloat = 16
        static let iconSpacing: CGFloat = 2
        static let highlightInset: CGFloat = 5
        static let highlightRadius: CGFloat = 7
        static let previewSize = NSSize(width: 44, height: 28)
        static let previewRowHeight: CGFloat = 36
        static let previewToText: CGFloat = 8
        // Matches the icon column of the standard items around the rows.
        static let iconWidth: CGFloat = 14
        static let iconPointSize: CGFloat = 11
        static let iconToText: CGFloat = 6
    }

    /// The longest side of a preview, in pixels on a Retina display.
    static let previewPixelSize = Int(max(Metrics.previewSize.width, Metrics.previewSize.height)) * 2

    /// Set once loaded; the space for it is reserved from the start.
    var preview: CGImage? {
        get { previewView?.image }
        set { previewView?.image = newValue }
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

    private let previewView: PreviewView?
    private let icon = NSImageView()
    private let label: NSTextField
    private let copyButton: MenuIconButton
    private let revealButton: MenuIconButton
    private let onOpen: @MainActor () -> Void
    private let onCopy: @MainActor () -> Void
    private let onReveal: @MainActor () -> Void

    init(
        title: String,
        showsPreview: Bool,
        onOpen: @escaping @MainActor () -> Void,
        onCopy: @escaping @MainActor () -> Void,
        onReveal: @escaping @MainActor () -> Void
    ) {
        previewView = showsPreview ? PreviewView() : nil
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
            heightAnchor.constraint(
                equalToConstant: showsPreview ? Metrics.previewRowHeight : Metrics.rowHeight),
            copyButton.leadingAnchor.constraint(
                greaterThanOrEqualTo: label.trailingAnchor, constant: Metrics.textToIcons),
            revealButton.leadingAnchor.constraint(
                equalTo: copyButton.trailingAnchor, constant: Metrics.iconSpacing),
            revealButton.trailingAnchor.constraint(
                equalTo: trailingAnchor, constant: -Metrics.trailingInset),
        ])
        icon.image = NSImage(systemSymbolName: "photo", accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: Metrics.iconPointSize, weight: .regular)
        let leading: NSView = previewView ?? icon
        leading.translatesAutoresizingMaskIntoConstraints = false
        addSubview(leading)
        NSLayoutConstraint.activate([
            leading.widthAnchor.constraint(
                equalToConstant: showsPreview ? Metrics.previewSize.width : Metrics.iconWidth),
            leading.centerYAnchor.constraint(equalTo: centerYAnchor),
            leading.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Metrics.leadingInset),
            label.leadingAnchor.constraint(
                equalTo: leading.trailingAnchor,
                constant: showsPreview ? Metrics.previewToText : Metrics.iconToText),
        ])
        previewView?.heightAnchor.constraint(
            equalToConstant: Metrics.previewSize.height).isActive = true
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
        icon.contentTintColor = label.textColor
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

/// A screenshot scaled to fit, with a hairline edge so a white capture stays visible
/// on a light menu.
@MainActor
private final class PreviewView: NSView {

    private static let cornerRadius: CGFloat = 3

    var image: CGImage? {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image, let context = NSGraphicsContext.current?.cgContext else { return }
        let size = CGSize(width: image.width, height: image.height)
        // Never enlarged: one image pixel covers at least one screen pixel.
        let scale = min(bounds.width / size.width, bounds.height / size.height,
                        1 / (window?.backingScaleFactor ?? 1))
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        let rect = CGRect(
            x: bounds.midX - fitted.width / 2, y: bounds.midY - fitted.height / 2,
            width: fitted.width, height: fitted.height)
        let edge = NSBezierPath(
            roundedRect: rect.insetBy(dx: 0.5, dy: 0.5),
            xRadius: Self.cornerRadius, yRadius: Self.cornerRadius)

        context.saveGState()
        edge.addClip()
        context.interpolationQuality = .high
        context.draw(image, in: rect)
        context.restoreGState()
        NSColor.separatorColor.setStroke()
        edge.stroke()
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
