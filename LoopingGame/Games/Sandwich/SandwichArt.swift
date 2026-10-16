import SwiftUI

/// Flat side-on drawings of each sandwich layer, shared by the stack and the ingredient grid.
/// Each layer is one simple shape (or a row of the same shape) in its own flat colour, so the
/// fillings are easy to tell apart.
enum SandwichArt {
    enum Layer: Equatable {
        case bottomBun, topBun
        case filling(SandwichIngredient)
    }

    /// A light brown, made opaque by laying it over the surface so overlapping layers never show through.
    private static func fillBun(_ path: Path, context: inout GraphicsContext) {
        context.fill(path, with: .color(Theme.surface))
        context.fill(path, with: .color(Color.brown.opacity(0.55)))
    }

    /// Layer thickness relative to a bottom bun.
    static func thickness(_ layer: Layer) -> CGFloat {
        switch layer {
        case .bottomBun: 1
        case .topBun: 1.6
        case .filling(let ingredient):
            switch ingredient {
            case .lettuce: 0.75
            case .tomato: 0.8
            case .cheese: 0.6
            case .patty: 1.15
            case .bacon: 0.65
            case .onion: 0.55
            case .pickles: 0.65
            case .egg: 0.85
            case .ham: 0.55
            case .avocado: 0.75
            }
        }
    }

    /// The flat colour of each filling.
    private static func color(_ ingredient: SandwichIngredient) -> Color {
        switch ingredient {
        case .lettuce: .green
        case .tomato: .red
        case .cheese: .yellow
        case .patty: .brown
        case .bacon: .orange
        case .onion: .purple
        case .pickles: .mint
        case .egg: .white
        case .ham: .pink
        case .avocado: Color.yellow.mix(with: .green, by: 0.5)
        }
    }

    /// Draws a layer filling `rect` (its full width and height).
    static func draw(_ layer: Layer, in rect: CGRect, context: inout GraphicsContext) {
        let h = rect.height
        switch layer {
        case .bottomBun:
            fillBun(Path(roundedRect: rect, cornerRadii: .init(topLeading: h * 0.15, bottomLeading: h * 0.45,
                                                                bottomTrailing: h * 0.45, topTrailing: h * 0.15)),
                    context: &context)
        case .topBun:
            var dome = Path()
            dome.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            dome.addCurve(to: CGPoint(x: rect.maxX, y: rect.maxY),
                          control1: CGPoint(x: rect.minX, y: rect.minY - h * 0.25),
                          control2: CGPoint(x: rect.maxX, y: rect.minY - h * 0.25))
            dome.closeSubpath()
            fillBun(dome, context: &context)
        case .filling(let ingredient):
            context.fill(shape(ingredient, in: rect), with: .color(color(ingredient)))
            if ingredient == .egg {
                // The yolk, the egg's one detail.
                let yolk = CGRect(x: rect.midX - h * 0.5, y: rect.minY + h * 0.15, width: h, height: h * 0.7)
                context.fill(Path(ellipseIn: yolk), with: .color(.orange))
            }
        }
    }

    /// A row of `count` equal shapes across `rect`.
    private static func row(_ count: Int, in rect: CGRect, gap: CGFloat, _ make: (CGRect) -> Path) -> Path {
        var path = Path()
        let slot = (rect.width - gap * CGFloat(count - 1)) / CGFloat(count)
        for i in 0..<count {
            path.addPath(make(CGRect(x: rect.minX + CGFloat(i) * (slot + gap), y: rect.minY, width: slot, height: rect.height)))
        }
        return path
    }

    private static func shape(_ ingredient: SandwichIngredient, in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        switch ingredient {
        case .lettuce:
            // A frilly band: flat top, scalloped bottom, a little wider than the bread.
            var leaf = Path()
            let left = rect.minX - w * 0.03, right = rect.maxX + w * 0.03
            leaf.move(to: CGPoint(x: left, y: rect.minY))
            leaf.addLine(to: CGPoint(x: right, y: rect.minY))
            let bumps = 7
            for i in (0..<bumps).reversed() {
                let x0 = left + (right - left) * CGFloat(i + 1) / CGFloat(bumps)
                let x1 = left + (right - left) * CGFloat(i) / CGFloat(bumps)
                leaf.addLine(to: CGPoint(x: x0, y: rect.minY + h * 0.55))
                leaf.addQuadCurve(to: CGPoint(x: x1, y: rect.minY + h * 0.55),
                                  control: CGPoint(x: (x0 + x1) / 2, y: rect.maxY + h * 0.2))
            }
            leaf.closeSubpath()
            return leaf
        case .tomato:
            return row(3, in: rect, gap: w * 0.03) { Path(roundedRect: $0, cornerRadius: h * 0.45) }
        case .cheese:
            // A slab with two drips, as one outline.
            let slab = CGRect(x: rect.minX - w * 0.02, y: rect.minY, width: w * 1.04, height: h * 0.6)
            var path = Path()
            path.move(to: CGPoint(x: slab.minX, y: slab.minY))
            path.addLine(to: CGPoint(x: slab.maxX, y: slab.minY))
            path.addLine(to: CGPoint(x: slab.maxX, y: slab.maxY))
            for fx in [0.62, 0.1] {
                path.addLine(to: CGPoint(x: rect.minX + w * (fx + 0.14), y: slab.maxY))
                path.addLine(to: CGPoint(x: rect.minX + w * (fx + 0.07), y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX + w * fx, y: slab.maxY))
            }
            path.addLine(to: CGPoint(x: slab.minX, y: slab.maxY))
            path.closeSubpath()
            return path
        case .patty:
            return Path(roundedRect: rect, cornerRadius: h * 0.35)
        case .bacon:
            // Two wavy strips.
            var strips = Path()
            for row in 0..<2 {
                var strip = Path()
                let y = rect.minY + h * (row == 0 ? 0.28 : 0.72)
                strip.move(to: CGPoint(x: rect.minX, y: y))
                let waves = 4
                for i in 0..<waves {
                    let x0 = rect.minX + w * CGFloat(i) / CGFloat(waves)
                    let x1 = rect.minX + w * CGFloat(i + 1) / CGFloat(waves)
                    strip.addQuadCurve(to: CGPoint(x: x1, y: y),
                                       control: CGPoint(x: (x0 + x1) / 2, y: y + (i % 2 == 0 ? -1 : 1) * h * 0.35))
                }
                strips.addPath(strip.strokedPath(StrokeStyle(lineWidth: h * 0.3, lineCap: .round)))
            }
            return strips
        case .onion:
            // Three rings.
            let line = max(2, h * 0.22)
            return row(3, in: rect, gap: 0) {
                Path(ellipseIn: $0.insetBy(dx: 2, dy: h * 0.08)).strokedPath(StrokeStyle(lineWidth: line))
            }
        case .pickles:
            return row(4, in: rect, gap: w * 0.03) { Path(ellipseIn: $0) }
        case .egg:
            return Path(roundedRect: CGRect(x: rect.minX + w * 0.05, y: rect.minY, width: w * 0.9, height: h), cornerRadius: h * 0.5)
        case .ham:
            return Path(roundedRect: CGRect(x: rect.minX - w * 0.02, y: rect.minY, width: w * 1.04, height: h), cornerRadius: h * 0.4)
        case .avocado:
            return row(3, in: rect, gap: w * 0.03) { Path(roundedRect: $0, cornerRadius: h * 0.5) }
        }
    }
}
