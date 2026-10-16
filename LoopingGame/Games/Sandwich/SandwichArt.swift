import SwiftUI

/// Flat side-on drawings of each sandwich layer, shared by the stack and the ingredient grid.
/// Each layer is lit from above: a gradient body, a highlight and a few details.
enum SandwichArt {
    enum Layer: Equatable {
        case bottomBun, topBun
        case filling(SandwichIngredient)
    }

    static let bun = Color(red: 0.87, green: 0.65, blue: 0.36)
    private static let bunLight = Color(red: 0.95, green: 0.72, blue: 0.40)
    private static let bunShade = Color(red: 0.74, green: 0.5, blue: 0.25)
    private static let crumb = Color(red: 0.98, green: 0.88, blue: 0.66)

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

    /// A colour that suits each ingredient, for tinting its card.
    static func accent(_ ingredient: SandwichIngredient) -> Color {
        switch ingredient {
        case .lettuce: Color(red: 0.30, green: 0.70, blue: 0.25)
        case .tomato: Color(red: 0.92, green: 0.22, blue: 0.18)
        case .cheese: Color(red: 0.98, green: 0.76, blue: 0.10)
        case .patty: Color(red: 0.50, green: 0.29, blue: 0.16)
        case .bacon: Color(red: 0.80, green: 0.30, blue: 0.25)
        case .onion: Color(red: 0.62, green: 0.30, blue: 0.62)
        case .pickles: Color(red: 0.38, green: 0.56, blue: 0.18)
        case .egg: Color(red: 0.98, green: 0.62, blue: 0.08)
        case .ham: Color(red: 0.95, green: 0.50, blue: 0.58)
        case .avocado: Color(red: 0.45, green: 0.66, blue: 0.22)
        }
    }

    /// Draws a layer filling `rect` (its full width and height).
    static func draw(_ layer: Layer, in rect: CGRect, context: inout GraphicsContext) {
        switch layer {
        case .bottomBun:
            drawBottomBun(in: rect, context: &context)
        case .topBun:
            drawTopBun(in: rect, context: &context)
        case .filling(let ingredient):
            drawFilling(ingredient, in: rect, context: &context)
        }
    }

    // MARK: Helpers

    /// A top-to-bottom gradient across `rect`.
    private static func vertical(_ top: Color, _ bottom: Color, _ rect: CGRect) -> GraphicsContext.Shading {
        .linearGradient(Gradient(colors: [top, bottom]),
                        startPoint: CGPoint(x: rect.midX, y: rect.minY),
                        endPoint: CGPoint(x: rect.midX, y: rect.maxY))
    }

    private static func ellipse(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
    }

    /// A rounded rect whose corner radius never exceeds half its shorter side.
    private static func capsule(_ rect: CGRect, radius: CGFloat) -> Path {
        let r = max(0, min(radius, min(rect.width, rect.height) / 2))
        return Path(roundedRect: rect, cornerRadius: r)
    }

    // MARK: Buns

    private static func drawBottomBun(in rect: CGRect, context: inout GraphicsContext) {
        let w = rect.width, h = rect.height
        let shape = Path(roundedRect: rect, cornerRadii: .init(topLeading: h * 0.15, bottomLeading: h * 0.45,
                                                               bottomTrailing: h * 0.45, topTrailing: h * 0.15))
        context.fill(shape, with: vertical(bunLight, bunShade, rect))
        // The toasted cut face along the top.
        let face = CGRect(x: rect.minX + w * 0.02, y: rect.minY, width: w * 0.96, height: h * 0.24)
        context.fill(capsule(face, radius: h * 0.1), with: vertical(crumb, crumb.mix(with: bunShade, by: 0.35), face))
        // A soft sheen low on the crust.
        var sheen = context
        sheen.clip(to: shape)
        sheen.fill(ellipse(rect.minX + w * 0.32, rect.minY + h * 0.6, w * 0.18, h * 0.12),
                   with: .color(Color.white.opacity(0.18)))
    }

    private static func drawTopBun(in rect: CGRect, context: inout GraphicsContext) {
        let w = rect.width, h = rect.height
        var dome = Path()
        dome.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        dome.addCurve(to: CGPoint(x: rect.maxX, y: rect.maxY),
                      control1: CGPoint(x: rect.minX, y: rect.minY - h * 0.25),
                      control2: CGPoint(x: rect.maxX, y: rect.minY - h * 0.25))
        dome.closeSubpath()
        context.fill(dome, with: vertical(bunLight, bunShade, rect))

        var lit = context
        lit.clip(to: dome)
        // A crumb lip where the bun was cut, and a glossy highlight up and to the left.
        lit.fill(Path(CGRect(x: rect.minX, y: rect.maxY - h * 0.1, width: w, height: h * 0.1)),
                 with: .color(crumb.opacity(0.75)))
        let glossCenter = CGPoint(x: rect.minX + w * 0.36, y: rect.minY + h * 0.3)
        let glossRadius = w * 0.3
        lit.fill(ellipse(glossCenter.x, glossCenter.y, glossRadius, h * 0.32),
                 with: .radialGradient(Gradient(colors: [Color.white.opacity(0.4), Color.white.opacity(0)]),
                                       center: glossCenter, startRadius: 0, endRadius: glossRadius))

        // Sesame seeds, each tipped a little differently.
        let seeds: [(CGFloat, CGFloat, CGFloat)] = [
            (0.22, 0.62, -0.5), (0.33, 0.40, 0.3), (0.45, 0.26, -0.2), (0.58, 0.30, 0.4), (0.70, 0.45, -0.35),
            (0.80, 0.66, 0.5), (0.40, 0.60, 0.1), (0.55, 0.52, -0.45), (0.66, 0.72, 0.2),
        ]
        let seedWidth = h * 0.14, seedHeight = h * 0.075
        var seedPath = Path()
        for (fx, fy, angle) in seeds {
            let transform = CGAffineTransform(translationX: rect.minX + w * fx, y: rect.minY + h * fy).rotated(by: angle)
            seedPath.addPath(Path(ellipseIn: CGRect(x: -seedWidth / 2, y: -seedHeight / 2, width: seedWidth, height: seedHeight)),
                             transform: transform)
        }
        var seedShadow = context
        seedShadow.translateBy(x: 0, y: max(0.5, h * 0.025))
        seedShadow.fill(seedPath, with: .color(bunShade.opacity(0.6)))
        context.fill(seedPath, with: .color(Color(red: 1, green: 0.97, blue: 0.88)))
    }

    // MARK: Fillings

    private static func drawFilling(_ ingredient: SandwichIngredient, in rect: CGRect, context: inout GraphicsContext) {
        switch ingredient {
        case .lettuce: drawLettuce(in: rect, context: &context)
        case .tomato: drawTomato(in: rect, context: &context)
        case .cheese: drawCheese(in: rect, context: &context)
        case .patty: drawPatty(in: rect, context: &context)
        case .bacon: drawBacon(in: rect, context: &context)
        case .onion: drawOnion(in: rect, context: &context)
        case .pickles: drawPickles(in: rect, context: &context)
        case .egg: drawEgg(in: rect, context: &context)
        case .ham: drawHam(in: rect, context: &context)
        case .avocado: drawAvocado(in: rect, context: &context)
        }
    }

    /// A frilly green band: flat top, scalloped bottom, a little wider than the bread.
    private static func drawLettuce(in rect: CGRect, context: inout GraphicsContext) {
        let w = rect.width, h = rect.height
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
        let full = CGRect(x: left, y: rect.minY, width: right - left, height: h * 1.1)
        context.fill(leaf, with: vertical(Color(red: 0.62, green: 0.88, blue: 0.38), Color(red: 0.2, green: 0.58, blue: 0.16), full))
        // Pale veins running down into each frill.
        var veins = Path()
        for i in 0..<bumps {
            let x = left + (right - left) * (CGFloat(i) + 0.5) / CGFloat(bumps)
            veins.move(to: CGPoint(x: x - w * 0.01, y: rect.minY + h * 0.12))
            veins.addQuadCurve(to: CGPoint(x: x, y: rect.minY + h * 0.75),
                               control: CGPoint(x: x + w * 0.02, y: rect.minY + h * 0.4))
        }
        context.stroke(veins, with: .color(Color.white.opacity(0.35)), lineWidth: max(0.75, h * 0.06))
        context.stroke(leaf, with: .color(Color(red: 0.12, green: 0.42, blue: 0.1).opacity(0.5)), lineWidth: max(0.5, h * 0.04))
    }

    private static func drawTomato(in rect: CGRect, context: inout GraphicsContext) {
        let w = rect.width, h = rect.height
        let gap = w * 0.03
        let slice = (w - gap * 2) / 3
        for i in 0..<3 {
            let r = CGRect(x: rect.minX + CGFloat(i) * (slice + gap), y: rect.minY, width: slice, height: h)
            context.fill(capsule(r, radius: h * 0.45),
                         with: vertical(Color(red: 1, green: 0.36, blue: 0.28), Color(red: 0.76, green: 0.1, blue: 0.1), r))
            let flesh = r.insetBy(dx: slice * 0.16, dy: h * 0.24)
            context.fill(capsule(flesh, radius: h * 0.22), with: .color(Color(red: 1, green: 0.55, blue: 0.48)))
            // Seeds in the jelly.
            for fx: CGFloat in [0.32, 0.68] {
                let seed = ellipse(flesh.minX + flesh.width * fx, flesh.midY, max(0.8, flesh.width * 0.07), max(0.6, flesh.height * 0.18))
                context.fill(seed, with: .color(Color(red: 1, green: 0.9, blue: 0.6)))
            }
            context.fill(ellipse(r.minX + slice * 0.3, r.minY + h * 0.22, slice * 0.14, h * 0.08),
                         with: .color(Color.white.opacity(0.45)))
        }
    }

    private static func drawCheese(in rect: CGRect, context: inout GraphicsContext) {
        let w = rect.width, h = rect.height
        let slab = CGRect(x: rect.minX - w * 0.02, y: rect.minY, width: w * 1.04, height: h * 0.6)
        let shading = vertical(Color(red: 1, green: 0.88, blue: 0.32), Color(red: 0.97, green: 0.7, blue: 0.1), rect)
        context.fill(Path(slab), with: shading)
        // Two soft drips, filled on their own so they never cancel out against the slab.
        var drips = Path()
        for fx: CGFloat in [0.1, 0.62] {
            drips.move(to: CGPoint(x: rect.minX + w * fx, y: slab.maxY - 0.5))
            drips.addLine(to: CGPoint(x: rect.minX + w * (fx + 0.14), y: slab.maxY - 0.5))
            drips.addQuadCurve(to: CGPoint(x: rect.minX + w * fx, y: slab.maxY - 0.5),
                               control: CGPoint(x: rect.minX + w * (fx + 0.07), y: rect.maxY + h * 0.25))
            drips.closeSubpath()
        }
        context.fill(drips, with: shading)
        // Holes and a bright top edge.
        let holes: [(CGFloat, CGFloat, CGFloat)] = [(0.3, 0.32, 0.05), (0.48, 0.22, 0.03), (0.82, 0.35, 0.045)]
        for (fx, fy, size) in holes {
            context.fill(ellipse(rect.minX + w * fx, rect.minY + h * fy, w * size, h * 0.12),
                         with: .color(Color(red: 0.9, green: 0.62, blue: 0.08).opacity(0.7)))
        }
        context.fill(Path(CGRect(x: slab.minX, y: slab.minY, width: slab.width, height: max(0.75, h * 0.08))),
                     with: .color(Color.white.opacity(0.45)))
    }

    private static func drawPatty(in rect: CGRect, context: inout GraphicsContext) {
        let w = rect.width, h = rect.height
        let shape = capsule(rect, radius: h * 0.35)
        context.fill(shape, with: vertical(Color(red: 0.56, green: 0.34, blue: 0.2), Color(red: 0.32, green: 0.17, blue: 0.09), rect))
        // A seared crust catching the light along the top.
        let crust = CGRect(x: rect.minX + w * 0.04, y: rect.minY + h * 0.06, width: w * 0.92, height: h * 0.16)
        context.fill(capsule(crust, radius: crust.height / 2), with: .color(Color.white.opacity(0.14)))
        // Speckles, at fixed spots.
        var specks = Path()
        let spots: [(CGFloat, CGFloat)] = [(0.12, 0.55), (0.3, 0.72), (0.48, 0.42), (0.66, 0.75), (0.86, 0.5), (0.56, 0.62)]
        let speck = max(0.6, h * 0.05)
        for (fx, fy) in spots {
            specks.addEllipse(in: CGRect(x: rect.minX + w * fx - speck, y: rect.minY + h * fy - speck,
                                         width: speck * 2, height: speck * 2))
        }
        context.fill(specks, with: .color(Color(red: 0.2, green: 0.1, blue: 0.05).opacity(0.6)))
        var marks = Path()
        for fx: CGFloat in [0.2, 0.4, 0.6, 0.8] {
            marks.move(to: CGPoint(x: rect.minX + w * fx - h * 0.2, y: rect.minY + h * 0.3))
            marks.addLine(to: CGPoint(x: rect.minX + w * fx + h * 0.2, y: rect.minY + h * 0.7))
        }
        context.stroke(marks, with: .color(Color.black.opacity(0.4)), style: StrokeStyle(lineWidth: max(1.5, h * 0.12), lineCap: .round))
    }

    private static func drawBacon(in rect: CGRect, context: inout GraphicsContext) {
        let w = rect.width, h = rect.height
        for row in 0..<2 {
            var strip = Path()
            let y = rect.minY + h * (row == 0 ? 0.28 : 0.72)
            strip.move(to: CGPoint(x: rect.minX, y: y))
            let waves = 4
            for i in 0..<waves {
                let x0 = rect.minX + w * CGFloat(i) / CGFloat(waves)
                let x1 = rect.minX + w * CGFloat(i + 1) / CGFloat(waves)
                let bend: CGFloat = (i + row) % 2 == 0 ? -1 : 1
                strip.addQuadCurve(to: CGPoint(x: x1, y: y), control: CGPoint(x: (x0 + x1) / 2, y: y + bend * h * 0.35))
            }
            context.stroke(strip, with: .color(Color(red: 0.55, green: 0.15, blue: 0.12)),
                           style: StrokeStyle(lineWidth: h * 0.42, lineCap: .round))
            context.stroke(strip, with: .color(Color(red: 0.8, green: 0.3, blue: 0.24)),
                           style: StrokeStyle(lineWidth: h * 0.32, lineCap: .round))
            // The streak of fat through the middle.
            context.stroke(strip, with: .color(Color(red: 1, green: 0.8, blue: 0.72)),
                           style: StrokeStyle(lineWidth: max(0.75, h * 0.08), lineCap: .round))
        }
    }

    private static func drawOnion(in rect: CGRect, context: inout GraphicsContext) {
        let w = rect.width, h = rect.height
        let count = 3
        let ring = w / CGFloat(count)
        let line = max(2, h * 0.22)
        for i in 0..<count {
            let r = CGRect(x: rect.minX + CGFloat(i) * ring, y: rect.minY, width: ring, height: h).insetBy(dx: 2, dy: h * 0.08)
            let outer = Path(ellipseIn: r)
            context.fill(outer, with: .color(Color(red: 0.96, green: 0.9, blue: 0.97).opacity(0.35)))
            context.stroke(outer, with: .color(Color(red: 0.58, green: 0.22, blue: 0.58)), lineWidth: line)
            context.stroke(outer, with: .color(Color(red: 0.86, green: 0.62, blue: 0.88)), lineWidth: line * 0.35)
            let inner = r.insetBy(dx: ring * 0.18, dy: h * 0.18)
            if inner.width > 1, inner.height > 1 {
                context.stroke(Path(ellipseIn: inner), with: .color(Color(red: 0.75, green: 0.48, blue: 0.78).opacity(0.8)),
                               lineWidth: max(1, line * 0.45))
            }
        }
    }

    private static func drawPickles(in rect: CGRect, context: inout GraphicsContext) {
        let w = rect.width, h = rect.height
        let count = 4
        let slot = w / CGFloat(count)
        for i in 0..<count {
            let r = CGRect(x: rect.minX + CGFloat(i) * slot, y: rect.minY, width: slot, height: h).insetBy(dx: slot * 0.06, dy: 0)
            let skin = Path(ellipseIn: r)
            context.fill(skin, with: vertical(Color(red: 0.36, green: 0.58, blue: 0.17), Color(red: 0.2, green: 0.38, blue: 0.1), r))
            let flesh = r.insetBy(dx: slot * 0.16, dy: h * 0.2)
            context.fill(Path(ellipseIn: flesh), with: .color(Color(red: 0.66, green: 0.8, blue: 0.36)))
            // A ring of seeds round the middle.
            var seeds = Path()
            let seed = max(0.6, h * 0.05)
            for k in 0..<5 {
                let a = Double(k) / 5 * 2 * Double.pi
                let x = flesh.midX + CGFloat(cos(a)) * flesh.width * 0.25
                let y = flesh.midY + CGFloat(sin(a)) * flesh.height * 0.25
                seeds.addEllipse(in: CGRect(x: x - seed, y: y - seed, width: seed * 2, height: seed * 2))
            }
            context.fill(seeds, with: .color(Color(red: 0.92, green: 0.95, blue: 0.75)))
            context.stroke(skin, with: .color(Color(red: 0.14, green: 0.28, blue: 0.07).opacity(0.6)), lineWidth: max(0.5, h * 0.05))
        }
    }

    private static func drawEgg(in rect: CGRect, context: inout GraphicsContext) {
        let w = rect.width, h = rect.height
        let white = CGRect(x: rect.minX + w * 0.05, y: rect.minY, width: w * 0.9, height: h)
        let whiteShape = capsule(white, radius: h * 0.5)
        context.fill(whiteShape, with: vertical(Color.white, Color(red: 0.92, green: 0.92, blue: 0.88), white))
        context.stroke(whiteShape, with: .color(Color.black.opacity(0.12)), lineWidth: 1)
        let yolk = CGRect(x: rect.midX - h * 0.75, y: rect.minY + h * 0.08, width: h * 1.5, height: h * 0.84)
        context.fill(Path(ellipseIn: yolk), with: .radialGradient(
            Gradient(colors: [Color(red: 1, green: 0.82, blue: 0.28), Color(red: 0.97, green: 0.55, blue: 0.05)]),
            center: CGPoint(x: yolk.midX - yolk.width * 0.15, y: yolk.midY - yolk.height * 0.2),
            startRadius: 0, endRadius: yolk.width * 0.6))
        context.fill(ellipse(yolk.minX + yolk.width * 0.33, yolk.minY + yolk.height * 0.3, yolk.width * 0.12, yolk.height * 0.1),
                     with: .color(Color.white.opacity(0.6)))
    }

    private static func drawHam(in rect: CGRect, context: inout GraphicsContext) {
        let w = rect.width, h = rect.height
        let slab = CGRect(x: rect.minX - w * 0.02, y: rect.minY, width: w * 1.04, height: h)
        let shape = capsule(slab, radius: h * 0.4)
        context.fill(shape, with: vertical(Color(red: 1, green: 0.7, blue: 0.74), Color(red: 0.9, green: 0.48, blue: 0.55), slab))
        // Marbling: a streak of fat and a fainter one.
        context.fill(Path(CGRect(x: slab.minX + w * 0.06, y: rect.midY - h * 0.08, width: w * 0.92, height: h * 0.16)),
                     with: .color(Color.white.opacity(0.55)))
        var vein = Path()
        vein.move(to: CGPoint(x: slab.minX + w * 0.2, y: rect.minY + h * 0.28))
        vein.addQuadCurve(to: CGPoint(x: slab.minX + w * 0.5, y: rect.minY + h * 0.3),
                          control: CGPoint(x: slab.minX + w * 0.35, y: rect.minY + h * 0.18))
        context.stroke(vein, with: .color(Color.white.opacity(0.35)), lineWidth: max(0.5, h * 0.06))
        context.stroke(shape, with: .color(Color(red: 0.78, green: 0.36, blue: 0.42).opacity(0.7)), lineWidth: max(0.5, h * 0.06))
    }

    private static func drawAvocado(in rect: CGRect, context: inout GraphicsContext) {
        let w = rect.width, h = rect.height
        let count = 3
        let slot = w / CGFloat(count)
        for i in 0..<count {
            let r = CGRect(x: rect.minX + CGFloat(i) * slot, y: rect.minY, width: slot, height: h).insetBy(dx: slot * 0.04, dy: 0)
            context.fill(capsule(r, radius: h * 0.5), with: .color(Color(red: 0.2, green: 0.36, blue: 0.12)))
            let flesh = r.insetBy(dx: slot * 0.08, dy: h * 0.15)
            context.fill(capsule(flesh, radius: h * 0.4),
                         with: vertical(Color(red: 0.88, green: 0.94, blue: 0.55), Color(red: 0.55, green: 0.76, blue: 0.28), flesh))
            context.fill(ellipse(flesh.minX + flesh.width * 0.3, flesh.minY + flesh.height * 0.3, flesh.width * 0.14, flesh.height * 0.14),
                         with: .color(Color.white.opacity(0.35)))
        }
    }
}
