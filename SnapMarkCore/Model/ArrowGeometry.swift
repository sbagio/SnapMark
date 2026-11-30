import CoreGraphics

/// Where an arrow's shaft and head go. Pure geometry, so the renderer stays a thin
/// drawing layer and the shape rules are testable without a graphics context.
///
/// The shaft is one cubic Bézier through tail, bend1, bend2 and head. It stops one
/// head-length short of the tip so a thick round cap never pokes past the point.
public struct ArrowGeometry {
    public let shaftStart: CGPoint
    public let shaftControl1: CGPoint
    public let shaftControl2: CGPoint
    public let shaftEnd: CGPoint
    /// False when the arrow is shorter than its own head: only the head is drawn.
    public let hasShaft: Bool
    public let tip: CGPoint
    public let wing1: CGPoint
    public let wing2: CGPoint

    public static let wingAngle: CGFloat = .pi * 25.0 / 180.0
    private static let minWingLength: CGFloat = 14
    private static let wingLengthPerStroke: CGFloat = 5
    private static let degenerateLength: CGFloat = 0.001
    /// Coarse samples walking back from the tip, then bisection steps to refine.
    private static let searchSamples = 64
    private static let bisectionSteps = 24

    public static func wingLength(strokeWidth: CGFloat) -> CGFloat {
        max(minWingLength, strokeWidth * wingLengthPerStroke)
    }

    public init?(_ arrow: AnnotationItem.ArrowAnnotation) {
        let (c1, c2) = Self.bezierControls(
            tail: arrow.tail, bend1: arrow.bend1, bend2: arrow.bend2, head: arrow.head)
        let wingLength = Self.wingLength(strokeWidth: arrow.strokeWidth)
        let setback = wingLength * cos(Self.wingAngle)
        let curve = { (t: CGFloat) in Self.pointOnCubic(arrow.tail, c1, c2, arrow.head, t: t) }

        // Where the shaft meets the head. Distance from the tip is not monotonic
        // along a strongly bent curve, so walk back from the tip and take the
        // first crossing rather than solving for a single t.
        var baseT: CGFloat = 0
        var found = false
        var previousT: CGFloat = 1
        for i in stride(from: Self.searchSamples - 1, through: 0, by: -1) {
            let t = CGFloat(i) / CGFloat(Self.searchSamples)
            if Self.distance(curve(t), arrow.head) >= setback {
                var lo = t, hi = previousT  // lo is outside the head, hi inside
                for _ in 0..<Self.bisectionSteps {
                    let mid = (lo + hi) / 2
                    if Self.distance(curve(mid), arrow.head) >= setback { lo = mid } else { hi = mid }
                }
                baseT = lo
                found = true
                break
            }
            previousT = t
        }

        let base = found ? curve(baseT) : arrow.tail
        let dx = arrow.head.x - base.x
        let dy = arrow.head.y - base.y
        guard hypot(dx, dy) > Self.degenerateLength else { return nil }
        let angle = atan2(dy, dx)

        (shaftStart, shaftControl1, shaftControl2, shaftEnd) =
            Self.leadingSegment(arrow.tail, c1, c2, arrow.head, upTo: baseT)
        hasShaft = found
        tip = arrow.head
        wing1 = CGPoint(x: arrow.head.x - wingLength * cos(angle - Self.wingAngle),
                        y: arrow.head.y - wingLength * sin(angle - Self.wingAngle))
        wing2 = CGPoint(x: arrow.head.x - wingLength * cos(angle + Self.wingAngle),
                        y: arrow.head.y - wingLength * sin(angle + Self.wingAngle))
    }

    /// Bézier control points that make the curve pass through bend1 at t=⅓ and
    /// bend2 at t=⅔. Solves B(⅓)=bend1, B(⅔)=bend2 for P1 and P2.
    public static func bezierControls(
        tail p0: CGPoint, bend1 q1: CGPoint, bend2 q2: CGPoint, head p3: CGPoint
    ) -> (CGPoint, CGPoint) {
        // 27·B(⅓) = 8·P0 + 12·P1 + 6·P2 + P3 and 27·B(⅔) = P0 + 6·P1 + 12·P2 + 8·P3.
        let ax = 27 * q1.x - 8 * p0.x - p3.x, ay = 27 * q1.y - 8 * p0.y - p3.y
        let bx = 27 * q2.x - p0.x - 8 * p3.x, by = 27 * q2.y - p0.y - 8 * p3.y
        return (CGPoint(x: (2 * ax - bx) / 18, y: (2 * ay - by) / 18),
                CGPoint(x: (2 * bx - ax) / 18, y: (2 * by - ay) / 18))
    }

    public static func pointOnCubic(
        _ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, t: CGFloat
    ) -> CGPoint {
        let u = 1 - t
        let a = u * u * u, b = 3 * u * u * t, c = 3 * u * t * t, d = t * t * t
        return CGPoint(x: a * p0.x + b * p1.x + c * p2.x + d * p3.x,
                       y: a * p0.y + b * p1.y + c * p2.y + d * p3.y)
    }

    /// The part of the cubic from p0 to B(t), as its own cubic (de Casteljau).
    private static func leadingSegment(
        _ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, upTo t: CGFloat
    ) -> (CGPoint, CGPoint, CGPoint, CGPoint) {
        let p01 = lerp(p0, p1, t), p12 = lerp(p1, p2, t), p23 = lerp(p2, p3, t)
        let p012 = lerp(p01, p12, t), p123 = lerp(p12, p23, t)
        return (p0, p01, p012, lerp(p012, p123, t))
    }

    private static func lerp(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(b.x - a.x, b.y - a.y)
    }
}
