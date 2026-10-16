import SwiftUI

/// Flat side-on drawings of each sandwich layer, shared by the stack and the ingredient grid.
enum SandwichArt {
    enum Layer: Equatable {
        case bottomBun, topBun
        case filling(SandwichIngredient)
    }

    static let bun = Color(red: 0.87, green: 0.65, blue: 0.36)
    private static let bunShade = Color(red: 0.74, green: 0.5, blue: 0.25)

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

    /// Draws a layer filling `rect` (its full width and height).
    static func draw(_ layer: Layer, in rect: CGRect, context: inout GraphicsContext) {
        let w = rect.width, h = rect.height
        switch layer {
        case .bottomBun:
            context.fill(Path(roundedRect: rect, cornerRadii: .init(topLeading: h * 0.15, bottomLeading: h * 0.45,
                                                                     bottomTrailing: h * 0.45, topTrailing: h * 0.15)),
                         with: .color(bun))
            context.fill(Path(CGRect(x: rect.minX + w * 0.04, y: rect.minY, width: w * 0.92, height: h * 0.18)),
                         with: .color(bunShade.opacity(0.5)))
        case .topBun:
            var dome = Path()
            dome.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            dome.addCurve(to: CGPoint(x: rect.maxX, y: rect.maxY),
                          control1: CGPoint(x: rect.minX, y: rect.minY - h * 0.25),
                          control2: CGPoint(x: rect.maxX, y: rect.minY - h * 0.25))
            dome.closeSubpath()
            context.fill(dome, with: .color(bun))
            // Sesame seeds.
            for (fx, fy) in [(0.3, 0.45), (0.5, 0.3), (0.7, 0.45), (0.4, 0.62), (0.6, 0.62)] {
                let seed = CGRect(x: rect.minX + w * fx - h * 0.07, y: rect.minY + h * fy - h * 0.04,
                                  width: h * 0.14, height: h * 0.08)
                context.fill(Path(ellipseIn: seed), with: .color(.white.opacity(0.85)))
            }
        case .filling(let ingredient):
            drawFilling(ingredient, in: rect, context: &context)
        }
    }

    private static func drawFilling(_ ingredient: SandwichIngredient, in rect: CGRect, context: inout GraphicsContext) {
        let w = rect.width, h = rect.height
        switch ingredient {
        case .lettuce:
            // A frilly green band: flat top, scalloped bottom, a little wider than the bread.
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
            context.fill(leaf, with: .color(.green))
        case .tomato:
            let gap = w * 0.03
            let slice = (w - gap * 2) / 3
            for i in 0..<3 {
                let r = CGRect(x: rect.minX + CGFloat(i) * (slice + gap), y: rect.minY, width: slice, height: h)
                context.fill(Path(roundedRect: r, cornerRadius: h * 0.45), with: .color(.red))
                context.fill(Path(roundedRect: r.insetBy(dx: slice * 0.2, dy: h * 0.3), cornerRadius: h * 0.2),
                             with: .color(Color(red: 1, green: 0.55, blue: 0.5)))
            }
        case .cheese:
            let slab = CGRect(x: rect.minX - w * 0.02, y: rect.minY, width: w * 1.04, height: h * 0.6)
            context.fill(Path(slab), with: .color(.yellow))
            for fx in [0.1, 0.62] {
                var drip = Path()
                drip.move(to: CGPoint(x: rect.minX + w * fx, y: slab.maxY))
                drip.addLine(to: CGPoint(x: rect.minX + w * (fx + 0.14), y: slab.maxY))
                drip.addLine(to: CGPoint(x: rect.minX + w * (fx + 0.07), y: rect.maxY))
                drip.closeSubpath()
                context.fill(drip, with: .color(.yellow))
            }
        case .patty:
            context.fill(Path(roundedRect: rect, cornerRadius: h * 0.35), with: .color(Color(red: 0.45, green: 0.26, blue: 0.15)))
            for fx in [0.2, 0.4, 0.6, 0.8] {
                var mark = Path()
                mark.move(to: CGPoint(x: rect.minX + w * fx - h * 0.2, y: rect.minY + h * 0.3))
                mark.addLine(to: CGPoint(x: rect.minX + w * fx + h * 0.2, y: rect.minY + h * 0.7))
                context.stroke(mark, with: .color(.black.opacity(0.35)), style: StrokeStyle(lineWidth: max(1.5, h * 0.12), lineCap: .round))
            }
        case .bacon:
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
                context.stroke(strip, with: .color(Color(red: 0.72, green: 0.25, blue: 0.2)),
                               style: StrokeStyle(lineWidth: h * 0.38, lineCap: .round))
            }
        case .onion:
            let count = 3
            let ring = w / CGFloat(count)
            for i in 0..<count {
                let r = CGRect(x: rect.minX + CGFloat(i) * ring, y: rect.minY, width: ring, height: h).insetBy(dx: 2, dy: h * 0.08)
                context.stroke(Path(ellipseIn: r), with: .color(.purple), lineWidth: max(2, h * 0.22))
            }
        case .pickles:
            let count = 4
            let slot = w / CGFloat(count)
            for i in 0..<count {
                let r = CGRect(x: rect.minX + CGFloat(i) * slot, y: rect.minY, width: slot, height: h).insetBy(dx: slot * 0.06, dy: 0)
                context.fill(Path(ellipseIn: r), with: .color(Color(red: 0.3, green: 0.5, blue: 0.15)))
                context.fill(Path(ellipseIn: r.insetBy(dx: slot * 0.18, dy: h * 0.22)),
                             with: .color(Color(red: 0.6, green: 0.75, blue: 0.3)))
            }
        case .egg:
            let white = CGRect(x: rect.minX + w * 0.05, y: rect.minY, width: w * 0.9, height: h)
            context.fill(Path(roundedRect: white, cornerRadius: h * 0.5), with: .color(.white))
            context.stroke(Path(roundedRect: white, cornerRadius: h * 0.5), with: .color(.black.opacity(0.12)), lineWidth: 1)
            let yolk = CGRect(x: rect.midX - h * 0.75, y: rect.minY + h * 0.08, width: h * 1.5, height: h * 0.84)
            context.fill(Path(ellipseIn: yolk), with: .color(.orange))
        case .ham:
            let slab = CGRect(x: rect.minX - w * 0.02, y: rect.minY, width: w * 1.04, height: h)
            context.fill(Path(roundedRect: slab, cornerRadius: h * 0.4), with: .color(.pink))
            context.fill(Path(CGRect(x: slab.minX + w * 0.06, y: rect.midY - h * 0.08, width: w * 0.92, height: h * 0.16)),
                         with: .color(.white.opacity(0.55)))
        case .avocado:
            let count = 3
            let slot = w / CGFloat(count)
            for i in 0..<count {
                let r = CGRect(x: rect.minX + CGFloat(i) * slot, y: rect.minY, width: slot, height: h).insetBy(dx: slot * 0.04, dy: 0)
                context.fill(Path(roundedRect: r, cornerRadius: h * 0.5), with: .color(Color(red: 0.25, green: 0.45, blue: 0.15)))
                context.fill(Path(roundedRect: r.insetBy(dx: slot * 0.08, dy: h * 0.15), cornerRadius: h * 0.4),
                             with: .color(Color(red: 0.75, green: 0.85, blue: 0.4)))
            }
        }
    }
}
