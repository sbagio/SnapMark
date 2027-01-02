import CoreGraphics
import AppKit

public enum AnnotationItem {
    case arrow(ArrowAnnotation)
    case rectangle(RectAnnotation)
    case pencil(PencilAnnotation)
    case text(TextAnnotation)
    case highlight(HighlightAnnotation)

    public struct ArrowAnnotation {
        public var tail: CGPoint
        public var head: CGPoint
        /// Points the shaft passes through at ⅓ and ⅔ of the way from tail to head.
        /// They are the drag handles, so they lie ON the curve rather than being
        /// Bézier control points the curve only bends toward.
        public var bend1: CGPoint
        public var bend2: CGPoint
        public var color: NSColor
        public var strokeWidth: CGFloat

        /// A straight arrow: the bends sit on the line between tail and head.
        public init(tail: CGPoint, head: CGPoint, color: NSColor, strokeWidth: CGFloat) {
            self.tail = tail; self.head = head; self.color = color; self.strokeWidth = strokeWidth
            self.bend1 = Self.pointAlong(tail, head, fraction: 1.0 / 3.0)
            self.bend2 = Self.pointAlong(tail, head, fraction: 2.0 / 3.0)
        }

        /// Below this many points off the straight line a bend is treated as straight.
        private static let curvedTolerance: CGFloat = 0.5

        public var isCurved: Bool {
            let straight1 = Self.pointAlong(tail, head, fraction: 1.0 / 3.0)
            let straight2 = Self.pointAlong(tail, head, fraction: 2.0 / 3.0)
            return hypot(bend1.x - straight1.x, bend1.y - straight1.y) > Self.curvedTolerance
                || hypot(bend2.x - straight2.x, bend2.y - straight2.y) > Self.curvedTolerance
        }

        private static func pointAlong(_ a: CGPoint, _ b: CGPoint, fraction: CGFloat) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * fraction, y: a.y + (b.y - a.y) * fraction)
        }
    }

    public struct RectAnnotation {
        public var rect: CGRect
        public var color: NSColor
        public var strokeWidth: CGFloat
        public init(rect: CGRect, color: NSColor, strokeWidth: CGFloat) {
            self.rect = rect; self.color = color; self.strokeWidth = strokeWidth
        }
    }

    /// A freehand line through every position the mouse passed while drawing.
    public struct PencilAnnotation {
        public private(set) var points: [CGPoint]
        public var color: NSColor
        public var strokeWidth: CGFloat

        public init(start: CGPoint, color: NSColor, strokeWidth: CGFloat) {
            self.points = [start]; self.color = color; self.strokeWidth = strokeWidth
        }

        public mutating func extend(to point: CGPoint) {
            guard point != points.last else { return }
            points.append(point)
        }
    }

    public struct TextAnnotation {
        public var origin: CGPoint
        public var content: String
        public var color: NSColor
        public var fontSize: CGFloat
        public init(origin: CGPoint, content: String, color: NSColor, fontSize: CGFloat) {
            self.origin = origin; self.content = content; self.color = color; self.fontSize = fontSize
        }
    }

    public struct HighlightAnnotation {
        public var rect: CGRect
        public var color: NSColor
        public init(rect: CGRect, color: NSColor) {
            self.rect = rect; self.color = color
        }
    }
}
