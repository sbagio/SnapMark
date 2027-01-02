import AppKit
import CoreGraphics

/// Stateless drawing functions shared by CanvasView and ExportService.
/// All coordinates are in a Y-down (flipped) coordinate space matching CGImage layout.
public enum AnnotationRenderer {

    public static func draw(_ item: AnnotationItem, in ctx: CGContext) {
        ctx.saveGState()
        switch item {
        case .arrow(let a):
            drawArrow(a, in: ctx)
        case .rectangle(let r):
            drawRect(r.rect, color: r.color, strokeWidth: r.strokeWidth, in: ctx)
        case .pencil(let p):
            drawPencil(p, in: ctx)
        case .text(let t):
            drawText(t.content, at: t.origin, color: t.color, fontSize: t.fontSize, in: ctx)
        case .highlight(let h):
            drawHighlight(h.rect, color: h.color, in: ctx)
        }
        ctx.restoreGState()
    }

    // MARK: - Arrow

    public static func drawArrow(_ arrow: AnnotationItem.ArrowAnnotation, in ctx: CGContext) {
        guard let g = ArrowGeometry(arrow) else { return }
        ctx.setStrokeColor(arrow.color.cgColor)
        ctx.setFillColor(arrow.color.cgColor)
        ctx.setLineWidth(arrow.strokeWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        if g.hasShaft {
            ctx.move(to: g.shaftStart)
            ctx.addCurve(to: g.shaftEnd, control1: g.shaftControl1, control2: g.shaftControl2)
            ctx.strokePath()
        }

        ctx.move(to: g.tip)
        ctx.addLine(to: g.wing1)
        ctx.addLine(to: g.wing2)
        ctx.closePath()
        ctx.fillPath()
    }

    // MARK: - Highlight

    public static func drawHighlight(_ rect: CGRect, color: NSColor, in ctx: CGContext) {
        ctx.setFillColor(color.withAlphaComponent(0.38).cgColor)
        ctx.fill(rect)
    }

    // MARK: - Rectangle

    public static func drawRect(
        _ rect: CGRect,
        color: NSColor,
        strokeWidth: CGFloat,
        in ctx: CGContext
    ) {
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(strokeWidth)
        ctx.stroke(rect)
    }

    // MARK: - Pencil

    public static func drawPencil(_ stroke: AnnotationItem.PencilAnnotation, in ctx: CGContext) {
        let points = stroke.points
        guard let first = points.first, let last = points.last else { return }
        ctx.setStrokeColor(stroke.color.cgColor)
        ctx.setLineWidth(stroke.strokeWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        // Mouse positions are far apart in a quick stroke, and joining them directly shows
        // corners. Curving between the midpoints, with the positions as control points,
        // gives a smooth line that stays close to where the mouse went.
        ctx.move(to: first)
        for (point, next) in zip(points.dropFirst(), points.dropFirst(2)) {
            let middle = CGPoint(x: (point.x + next.x) / 2, y: (point.y + next.y) / 2)
            ctx.addQuadCurve(to: middle, control: point)
        }
        // For a single click this is a line to itself, which the round cap makes a dot.
        ctx.addLine(to: last)
        ctx.strokePath()
    }

    // MARK: - Text

    public static func drawText(
        _ content: String,
        at origin: CGPoint,
        color: NSColor,
        fontSize: CGFloat,
        in ctx: CGContext
    ) {
        guard !content.isEmpty else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: color,
            .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
        ]
        let str = NSAttributedString(string: content, attributes: attrs)
        let line = CTLineCreateWithAttributedString(str)

        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.translateBy(x: origin.x, y: origin.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}
