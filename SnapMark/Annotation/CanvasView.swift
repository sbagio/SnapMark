import AppKit
import CoreGraphics
import SnapMarkCore

@MainActor
final class CanvasView: NSView, NSTextFieldDelegate {

    private let baseImage: CGImage
    private let store: AnnotationStore

    /// Text-tool geometry. `fontSize`/`fieldSize` drive the live NSTextField;
    /// the commit maps the field's centered text to the renderer's baseline
    /// so committed text lands exactly where it was typed.
    private static let textFontSize: CGFloat = 16
    private static let textFieldSize = CGSize(width: 200, height: 30)
    /// Left content inset of a borderless NSTextField, in points.
    private static let textFieldInset: CGFloat = 2

    // In-progress drawing state
    private var inProgressStart: CGPoint?
    private var inProgressCurrent: CGPoint?
    private var inProgressStroke: AnnotationItem.PencilAnnotation?

    // Active text field for text tool
    private var activeTextField: NSTextField?
    /// Captured when the field is placed: the label commits in the color it was
    /// typed in, even if the toolbar color changes before it ends editing.
    private var activeTextColor: NSColor?

    var isEditingText: Bool { activeTextField != nil }

    /// The arrow just drawn stays editable: two handles on it bend the shaft.
    /// Editing ends when another shape is started or the tool changes.
    private enum BendHandle { case first, second }
    private static let handleRadius: CGFloat = 5
    private static let handleHitRadius: CGFloat = 10
    private static let handleStrokeWidth: CGFloat = 1.5
    private var editingArrowIndex: Int?
    private var draggingHandle: BendHandle?
    /// Shown in place of the stored arrow while a handle is dragged; committed on mouse-up
    /// so the whole drag is one undo step.
    private var bendPreview: AnnotationItem.ArrowAnnotation?

    init(frame: NSRect, store: AnnotationStore, baseImage: CGImage) {
        self.store = store
        self.baseImage = baseImage
        super.init(frame: frame)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Setup

    override var isFlipped: Bool { true }  // Y=0 at top, matches CGImage

    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        switch store.currentTool {
        case .arrow, .rectangle, .pencil, .highlight:
            addCursorRect(bounds, cursor: .crosshair)
        case .text:
            addCursorRect(bounds, cursor: .iBeam)
        }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // 1. Draw base screenshot.
        // Must use NSImage.draw(in:) — NOT ctx.draw(cgImage, in:).
        // In a flipped NSView (isFlipped=true), CGContextDrawImage inverts the
        // image (row-0 ends up at the bottom), producing a 180° rotation.
        // NSImage.draw is coordinate-system-aware and renders correctly in any view.
        let nsImage = NSImage(cgImage: baseImage, size: bounds.size)
        nsImage.draw(in: bounds)

        // 2. Draw committed annotations.
        // The CGContext CTM is Y-down (from isFlipped=true), matching stored coords.
        for (index, item) in store.annotations.enumerated() {
            if index == editingArrowIndex, let preview = bendPreview {
                AnnotationRenderer.drawArrow(preview, in: ctx)
            } else {
                AnnotationRenderer.draw(item, in: ctx)
            }
        }

        // 3. Draw in-progress stroke
        drawInProgress(in: ctx)

        // 4. Bend handles — on screen only; export renders the store, never these.
        if let arrow = bendPreview ?? editingArrow {
            drawHandle(at: arrow.bend1, in: ctx)
            drawHandle(at: arrow.bend2, in: ctx)
        }
    }

    private func drawHandle(at point: CGPoint, in ctx: CGContext) {
        let r = Self.handleRadius
        let rect = CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)
        ctx.saveGState()
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.setStrokeColor(NSColor.darkGray.cgColor)
        ctx.setLineWidth(Self.handleStrokeWidth)
        ctx.fillEllipse(in: rect)
        ctx.strokeEllipse(in: rect)
        ctx.restoreGState()
    }

    private func drawInProgress(in ctx: CGContext) {
        if let stroke = inProgressStroke {
            AnnotationRenderer.draw(.pencil(stroke), in: ctx)
            return
        }
        guard let start = inProgressStart, let current = inProgressCurrent else { return }

        ctx.saveGState()
        let color = store.currentColor
        let width = store.strokeWidth

        switch store.currentTool {
        case .arrow:
            AnnotationRenderer.drawArrow(
                AnnotationItem.ArrowAnnotation(tail: start, head: current, color: color, strokeWidth: width),
                in: ctx
            )
        case .rectangle:
            let rect = normalizedRect(from: start, to: current)
            AnnotationRenderer.drawRect(rect, color: color, strokeWidth: width, in: ctx)
        case .highlight:
            let rect = normalizedRect(from: start, to: current)
            AnnotationRenderer.drawHighlight(rect, color: color, in: ctx)
        case .pencil, .text:
            break  // The pencil is drawn above; text is an NSTextField subview
        }
        ctx.restoreGState()
    }

    // MARK: - Mouse Events

    override func mouseDown(with event: NSEvent) {
        // Commit any pending text field first
        if activeTextField != nil {
            window?.makeFirstResponder(self)
        }

        let point = convert(event.locationInWindow, from: nil)

        if let arrow = editingArrow, let handle = handle(at: point, on: arrow) {
            draggingHandle = handle
            bendPreview = arrow
            return
        }
        endArrowEditing()

        switch store.currentTool {
        case .arrow, .rectangle, .highlight:
            inProgressStart = point
            inProgressCurrent = point
        case .pencil:
            inProgressStroke = AnnotationItem.PencilAnnotation(
                start: point, color: store.currentColor, strokeWidth: store.strokeWidth)
            needsDisplay = true
        case .text:
            placeTextField(at: point)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let handle = draggingHandle, var preview = bendPreview {
            switch handle {
            case .first:  preview.bend1 = point
            case .second: preview.bend2 = point
            }
            bendPreview = preview
            needsDisplay = true
            return
        }
        if inProgressStroke != nil {
            inProgressStroke?.extend(to: point)
            needsDisplay = true
            return
        }
        guard store.currentTool != .text else { return }
        inProgressCurrent = point
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if draggingHandle != nil {
            if let index = editingArrowIndex, let preview = bendPreview,
               case .arrow(let stored) = store.annotations[safe: index],
               stored.bend1 != preview.bend1 || stored.bend2 != preview.bend2 {
                store.replace(at: index, with: .arrow(preview))
            }
            draggingHandle = nil
            bendPreview = nil
            needsDisplay = true
            return
        }

        if let stroke = inProgressStroke {
            inProgressStroke = nil
            store.add(.pencil(stroke))
            return
        }

        guard
            store.currentTool != .text,
            let start = inProgressStart,
            let current = inProgressCurrent
        else { return }

        defer {
            inProgressStart = nil
            inProgressCurrent = nil
            needsDisplay = true
        }

        let minDist: CGFloat = 3
        switch store.currentTool {
        case .arrow:
            let dx = current.x - start.x
            let dy = current.y - start.y
            guard sqrt(dx*dx + dy*dy) > minDist else { return }
            store.add(.arrow(AnnotationItem.ArrowAnnotation(
                tail: start, head: current,
                color: store.currentColor,
                strokeWidth: store.strokeWidth
            )))
            editingArrowIndex = store.annotations.count - 1

        case .rectangle:
            let rect = normalizedRect(from: start, to: current)
            guard rect.width > minDist && rect.height > minDist else { return }
            store.add(.rectangle(AnnotationItem.RectAnnotation(
                rect: rect,
                color: store.currentColor,
                strokeWidth: store.strokeWidth
            )))

        case .highlight:
            let rect = normalizedRect(from: start, to: current)
            guard rect.width > minDist && rect.height > minDist else { return }
            store.add(.highlight(AnnotationItem.HighlightAnnotation(
                rect: rect,
                color: store.currentColor
            )))

        case .pencil, .text:
            break
        }
    }

    // MARK: - Text Tool

    private func placeTextField(at point: CGPoint) {
        let field = NSTextField(frame: NSRect(origin: point, size: Self.textFieldSize))
        field.isBezeled = false
        field.drawsBackground = true
        field.backgroundColor = NSColor.black.withAlphaComponent(0.35)
        let color = store.currentColor
        field.textColor = color
        field.font = .systemFont(ofSize: Self.textFontSize, weight: .semibold)
        field.placeholderAttributedString = NSAttributedString(
            string: "Type label…",
            attributes: [
                .foregroundColor: NSColor.white.withAlphaComponent(0.6),
                .font: NSFont.systemFont(ofSize: Self.textFontSize, weight: .semibold),
            ]
        )
        field.delegate = self
        addSubview(field)
        window?.makeFirstResponder(field)
        activeTextField = field
        activeTextColor = color
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = activeTextField else { return }
        let content = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)

        if !content.isEmpty {
            store.add(.text(AnnotationItem.TextAnnotation(
                origin: textBaselineOrigin(for: field),
                content: content,
                color: activeTextColor ?? store.currentColor,
                fontSize: Self.textFontSize
            )))
        }
        removeTextField(field)
    }

    /// Ends editing the way a click elsewhere does, so the label is committed.
    func commitTextEditing() {
        guard activeTextField != nil else { return }
        window?.makeFirstResponder(self)
    }

    /// Drops the label being typed without committing it.
    func cancelTextEditing() {
        guard let field = activeTextField else { return }
        // Detach first: resigning first responder would otherwise end editing
        // through the delegate and commit the text we are discarding.
        field.delegate = nil
        removeTextField(field)
    }

    private func removeTextField(_ field: NSTextField) {
        activeTextField = nil
        activeTextColor = nil
        field.removeFromSuperview()
        needsDisplay = true
        window?.makeFirstResponder(self)
    }

    /// The renderer draws text with its baseline at the stored origin, but an
    /// NSTextField vertically centers text within its frame and insets it from
    /// the left. Map the field's on-screen text position to that baseline
    /// origin so the committed render matches what the user saw while typing.
    private func textBaselineOrigin(for field: NSTextField) -> CGPoint {
        let font = field.font ?? .systemFont(ofSize: Self.textFontSize, weight: .semibold)
        let lineHeight = font.ascender - font.descender   // descender is negative
        let baselineFromTop = (field.frame.height - lineHeight) / 2 + font.ascender
        return CGPoint(
            x: field.frame.origin.x + Self.textFieldInset,
            y: field.frame.origin.y + baselineFromTop
        )
    }

    // MARK: - Arrow Bending

    /// The arrow whose handles are showing. Re-validated on every read because undo
    /// and clear change the store underneath the canvas.
    private var editingArrow: AnnotationItem.ArrowAnnotation? {
        guard let index = editingArrowIndex,
              case .arrow(let arrow) = store.annotations[safe: index] else { return nil }
        return arrow
    }

    private func handle(at point: CGPoint, on arrow: AnnotationItem.ArrowAnnotation) -> BendHandle? {
        let d1 = hypot(point.x - arrow.bend1.x, point.y - arrow.bend1.y)
        let d2 = hypot(point.x - arrow.bend2.x, point.y - arrow.bend2.y)
        guard min(d1, d2) <= Self.handleHitRadius else { return nil }
        return d1 <= d2 ? .first : .second
    }

    func endArrowEditing() {
        guard editingArrowIndex != nil else { return }
        editingArrowIndex = nil
        draggingHandle = nil
        bendPreview = nil
        needsDisplay = true
    }

    // MARK: - Helpers

    private func normalizedRect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(
            x: min(a.x, b.x),
            y: min(a.y, b.y),
            width: abs(b.x - a.x),
            height: abs(b.y - a.y)
        )
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
