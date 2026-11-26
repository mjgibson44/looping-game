import SwiftUI

/// Outlines for each kind, built inside the unit circle so a shape never leaves its item's
/// bounding circle (which is what the generator keeps apart).
enum FlashCountShapes {
    static func path(_ kind: FlashCountKind, center: CGPoint, radius: CGFloat, rotation: Double) -> Path {
        // Scale, then rotate, then move into place.
        let transform = CGAffineTransform(translationX: center.x, y: center.y)
            .rotated(by: CGFloat(rotation))
            .scaledBy(x: radius, y: radius)
        return unitPath(kind).applying(transform)
    }

    /// The shape centred on the origin, inside the unit circle (y down).
    static func unitPath(_ kind: FlashCountKind) -> Path {
        switch kind {
        case .star:
            let points = (0..<10).map { k -> CGPoint in
                let angle = -Double.pi / 2 + Double(k) * Double.pi / 5
                let r = k.isMultiple(of: 2) ? 1.0 : 0.46
                return CGPoint(x: r * cos(angle), y: r * sin(angle))
            }
            return roundedPolygon(points, cornerRadius: 0.07)
        case .circle:
            return Path(ellipseIn: CGRect(x: -0.92, y: -0.92, width: 1.84, height: 1.84))
        case .square:
            return Path(roundedRect: CGRect(x: -0.66, y: -0.66, width: 1.32, height: 1.32), cornerRadius: 0.2)
        case .triangle:
            let points = (0..<3).map { k -> CGPoint in
                let angle = -Double.pi / 2 + Double(k) * 2 * Double.pi / 3
                return CGPoint(x: cos(angle), y: sin(angle))
            }
            return roundedPolygon(points, cornerRadius: 0.16)
        case .diamond:
            let points = [CGPoint(x: 0, y: -1), CGPoint(x: 0.7, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: -0.7, y: 0)]
            return roundedPolygon(points, cornerRadius: 0.1)
        case .heart:
            var path = Path()
            let tip = CGPoint(x: 0, y: 0.785)
            path.move(to: tip)
            path.addCurve(to: CGPoint(x: -0.912, y: -0.3),
                          control1: CGPoint(x: -0.432, y: 0.42), control2: CGPoint(x: -0.912, y: 0.132))
            path.addCurve(to: CGPoint(x: 0, y: -0.492),
                          control1: CGPoint(x: -0.912, y: -0.78), control2: CGPoint(x: -0.192, y: -0.924))
            path.addCurve(to: CGPoint(x: 0.912, y: -0.3),
                          control1: CGPoint(x: 0.192, y: -0.924), control2: CGPoint(x: 0.912, y: -0.78))
            path.addCurve(to: tip,
                          control1: CGPoint(x: 0.912, y: 0.132), control2: CGPoint(x: 0.432, y: 0.42))
            path.closeSubpath()
            return path
        }
    }

    /// A closed polygon with every corner rounded off (which only ever pulls it inward).
    private static func roundedPolygon(_ points: [CGPoint], cornerRadius: CGFloat) -> Path {
        var path = Path()
        guard let first = points.first, let last = points.last else { return path }
        path.move(to: CGPoint(x: (last.x + first.x) / 2, y: (last.y + first.y) / 2))
        for index in points.indices {
            let next = points[(index + 1) % points.count]
            path.addArc(tangent1End: points[index], tangent2End: next, radius: cornerRadius)
        }
        path.closeSubpath()
        return path
    }
}

enum FlashCountPalette {
    /// One flat colour per colour index (`FlashCountPuzzle.colorCount` of them): ink (black by day,
    /// white at night) for distractors and the brand vermillion for targets, far apart in brightness
    /// in both modes.
    static let colors: [Color] = [Theme.ink, Theme.accent]

    static func color(_ index: Int) -> Color {
        let n = colors.count
        return colors[((index % n) + n) % n]
    }
}

extension FlashCountKind {
    /// The SF Symbol that draws this shape in the headline.
    var symbol: String {
        switch self {
        case .star: "star.fill"
        case .circle: "circle.fill"
        case .square: "square.fill"
        case .triangle: "triangle.fill"
        case .heart: "heart.fill"
        case .diamond: "diamond.fill"
        }
    }
}
