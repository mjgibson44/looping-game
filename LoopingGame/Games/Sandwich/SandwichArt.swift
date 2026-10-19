import SwiftUI

/// Flat side-on drawings of each sandwich layer, shared by the stack and the ingredient grid.
/// Every filling has its own silhouette and its own colour, plus one or two flat details that say
/// what it is (a tomato's seed chambers, an avocado's pit, the holes in the cheese), so each one
/// reads as that food at a glance.
enum SandwichArt {
    enum Layer: Equatable {
        case bottomBun, topBun
        case filling(SandwichIngredient)
    }

    /// A light, opaque tan in both light and dark mode, so the dark brown patty always stands out from it.
    private static func fillBun(_ path: Path, context: inout GraphicsContext) {
        context.fill(path, with: .color(Palette.bun))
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
            case .cheese: 0.7
            case .patty: 1.15
            case .bacon: 0.65
            case .onion: 0.6
            case .pickles: 0.75
            case .egg: 0.85
            case .ham: 0.75
            case .avocado: 0.9
            }
        }
    }

    // MARK: - Palette

    /// Flat colours, each filling its own hue and brightness. Ham is a pale pink and tomato a
    /// strong red; lettuce is bright green, pickles dark green and avocado a pale yellow-green.
    private enum Palette {
        static let bun = Color.brown.mix(with: .white, by: 0.4)
        static let lettuce = Color.green
        static let lettuceVein = Color.green.mix(with: .white, by: 0.5)
        static let tomato = Color.red
        static let tomatoSeeds = Color.red.mix(with: .white, by: 0.5)
        static let cheese = Color.yellow
        static let cheeseHoles = Color.yellow.mix(with: .orange, by: 0.55)
        static let patty = Color.brown.mix(with: .black, by: 0.4)
        static let pattySear = Color.brown.mix(with: .black, by: 0.75)
        static let bacon = Color.orange
        static let onion = Color.purple
        static let onionInner = Color.purple.mix(with: .white, by: 0.75)
        static let pickle = Color.green.mix(with: .black, by: 0.38)
        static let pickleSeeds = Color.green.mix(with: .white, by: 0.55)
        static let egg = Color.white
        static let yolk = Color.orange
        static let ham = Color.pink.mix(with: .white, by: 0.4)
        static let hamFat = Color.pink.mix(with: .white, by: 0.8)
        static let avocado = Color.yellow.mix(with: .green, by: 0.35).mix(with: .white, by: 0.25)
        static let avocadoRind = Color.green.mix(with: .black, by: 0.45)
        static let avocadoPit = Color.brown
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
            drawFilling(ingredient, in: rect, context: &context)
        }
    }

    // MARK: - Fillings

    private static func drawFilling(_ ingredient: SandwichIngredient, in rect: CGRect, context: inout GraphicsContext) {
        let w = rect.width, h = rect.height
        func fill(_ path: Path, _ color: Color) { context.fill(path, with: .color(color)) }
        switch ingredient {
        case .lettuce:
            // A frilly leaf, a little wider than the bread, with a pale vein along it.
            fill(lettuceLeaf(in: rect), Palette.lettuce)
            var vein = Path()
            vein.move(to: CGPoint(x: rect.minX + w * 0.06, y: rect.minY + h * 0.32))
            vein.addLine(to: CGPoint(x: rect.maxX - w * 0.06, y: rect.minY + h * 0.32))
            context.stroke(vein, with: .color(Palette.lettuceVein), style: StrokeStyle(lineWidth: max(1.5, h * 0.12), lineCap: .round))

        case .tomato:
            // One wide red slice with a row of pale seed chambers.
            fill(Path(roundedRect: rect, cornerRadius: h * 0.5), Palette.tomato)
            fill(row(4, in: rect.insetBy(dx: w * 0.1, dy: h * 0.27), gap: w * 0.06) { Path(ellipseIn: $0) },
                 Palette.tomatoSeeds)

        case .cheese:
            // A slab with two drips, and holes.
            let slab = CGRect(x: rect.minX - w * 0.02, y: rect.minY, width: w * 1.04, height: h * 0.62)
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
            fill(path, Palette.cheese)
            var holes = Path()
            for (fx, fy, size) in [(0.3, 0.3, 0.42), (0.47, 0.33, 0.3), (0.86, 0.29, 0.38)] {
                let d = h * size
                holes.addEllipse(in: CGRect(x: rect.minX + w * fx - d * 0.7, y: rect.minY + h * fy - d / 2, width: d * 1.4, height: d))
            }
            fill(holes, Palette.cheeseHoles)

        case .patty:
            // A thick, lumpy-topped patty with a few dark sear marks.
            var patty = Path(roundedRect: CGRect(x: rect.minX, y: rect.minY + h * 0.15, width: w, height: h * 0.85),
                             cornerRadius: h * 0.35)
            for fx in [0.2, 0.5, 0.8] {
                patty.addEllipse(in: CGRect(x: rect.minX + w * (fx - 0.16), y: rect.minY, width: w * 0.32, height: h * 0.45))
            }
            fill(patty, Palette.patty)
            fill(row(3, in: CGRect(x: rect.minX + w * 0.16, y: rect.minY + h * 0.5, width: w * 0.68, height: h * 0.14),
                     gap: w * 0.1) { Path(roundedRect: $0, cornerRadius: $0.height / 2) },
                 Palette.pattySear)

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
            fill(strips, Palette.bacon)

        case .onion:
            // Overlapping rings: purple skin with a pale inner ring.
            let line = max(2, h * 0.2)
            let rings = CGRect(x: rect.minX + w * 0.04, y: rect.minY, width: w * 0.92, height: h)
            let ring = { (r: CGRect) in r.insetBy(dx: line / 2, dy: line / 2) }
            context.stroke(row(3, in: rings, gap: -w * 0.04) { Path(ellipseIn: ring($0)) },
                           with: .color(Palette.onion), lineWidth: line)
            context.stroke(row(3, in: rings, gap: -w * 0.04) { Path(ellipseIn: ring($0).insetBy(dx: line, dy: line)) },
                           with: .color(Palette.onionInner), lineWidth: max(1.5, line * 0.45))

        case .pickles:
            // Crinkle-cut chips: dark green with a bumpy edge and a pale ring of seeds.
            var bodies = Path()
            var seeds = Path()
            for slot in slots(fitting: h * 1.6, in: rect, range: 2...5, gap: w * 0.03) {
                bodies.addPath(crinkle(in: slot, bumps: 14, depth: 0.12))
                let c = CGPoint(x: slot.midX, y: slot.midY)
                let d = min(slot.width, slot.height) * 0.16
                for k in 0..<5 {
                    let a = Double(k) / 5 * 2 * .pi
                    let p = CGPoint(x: c.x + cos(a) * slot.width * 0.22, y: c.y + sin(a) * slot.height * 0.22)
                    seeds.addEllipse(in: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d))
                }
            }
            fill(bodies, Palette.pickle)
            fill(seeds, Palette.pickleSeeds)

        case .egg:
            fill(Path(roundedRect: CGRect(x: rect.minX + w * 0.05, y: rect.minY, width: w * 0.9, height: h), cornerRadius: h * 0.5),
                 Palette.egg)
            // The yolk, the egg's one detail.
            let yolk = CGRect(x: rect.midX - h * 0.5, y: rect.minY + h * 0.15, width: h, height: h * 0.7)
            fill(Path(ellipseIn: yolk), Palette.yolk)

        case .ham:
            // A draped pink slice with a pale rim of fat.
            let slice = CGRect(x: rect.minX - w * 0.02, y: rect.minY, width: w * 1.04, height: h)
            fill(drape(in: slice), Palette.hamFat)
            fill(drape(in: slice.insetBy(dx: h * 0.22, dy: h * 0.2)), Palette.ham)

        case .avocado:
            // Halves lying side by side: a dark rind, pale flesh and a brown pit.
            let halves = slots(fitting: h * 2.3, in: rect, range: 2...4, gap: w * 0.04)
            for (index, wide) in halves.enumerated() {
                // No longer than about twice its height, so it keeps an avocado's proportions.
                let length = min(wide.width, h * 2.2)
                let slot = CGRect(x: wide.midX - length / 2, y: wide.minY, width: length, height: wide.height)
                // Alternate the narrow end so neighbours pair up, round ends together.
                let pointsLeft = index % 2 == 0
                fill(pear(in: slot, pointsLeft: pointsLeft), Palette.avocadoRind)
                let rind = max(1.5, h * 0.1)
                fill(pear(in: slot.insetBy(dx: rind, dy: rind), pointsLeft: pointsLeft), Palette.avocado)
                let d = slot.height * 0.46
                let cx = pointsLeft ? slot.maxX - slot.height * 0.5 : slot.minX + slot.height * 0.5
                fill(Path(ellipseIn: CGRect(x: cx - d / 2, y: slot.midY - d / 2, width: d, height: d)), Palette.avocadoPit)
            }
        }
    }

    // MARK: - Shapes

    /// `count` equal slots across `rect`.
    private static func slots(_ count: Int, in rect: CGRect, gap: CGFloat) -> [CGRect] {
        let slot = (rect.width - gap * CGFloat(count - 1)) / CGFloat(count)
        return (0..<count).map { CGRect(x: rect.minX + CGFloat($0) * (slot + gap), y: rect.minY, width: slot, height: rect.height) }
    }

    /// As many slots of about `length` as fit across `rect`, within `range`.
    private static func slots(fitting length: CGFloat, in rect: CGRect, range: ClosedRange<Int>, gap: CGFloat) -> [CGRect] {
        let count = min(max(Int(rect.width / max(length, 1)), range.lowerBound), range.upperBound)
        return slots(count, in: rect, gap: gap)
    }

    /// A row of `count` equal shapes across `rect`.
    private static func row(_ count: Int, in rect: CGRect, gap: CGFloat, _ make: (CGRect) -> Path) -> Path {
        var path = Path()
        for slot in slots(count, in: rect, gap: gap) { path.addPath(make(slot)) }
        return path
    }

    /// A frilly band: flat top, scalloped bottom, a little wider than the bread.
    private static func lettuceLeaf(in rect: CGRect) -> Path {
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
        return leaf
    }

    /// An ellipse whose edge ripples `bumps` times, like a crinkle-cut slice.
    private static func crinkle(in rect: CGRect, bumps: Int, depth: CGFloat) -> Path {
        var path = Path()
        let samples = bumps * 6
        for i in 0...samples {
            let a = Double(i) / Double(samples) * 2 * .pi
            let r = 1 - depth * (0.5 + 0.5 * CGFloat(cos(Double(bumps) * a)))
            let p = CGPoint(x: rect.midX + CGFloat(cos(a)) * rect.width / 2 * r,
                            y: rect.midY + CGFloat(sin(a)) * rect.height / 2 * r)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }

    /// A slice of ham hanging in gentle folds: rounded top corners, a wavy lower edge.
    private static func drape(in rect: CGRect) -> Path {
        let h = rect.height
        let r = h * 0.4
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY - h * 0.15))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - h * 0.15))
        let folds = 3
        for i in (0..<folds).reversed() {
            let x0 = rect.minX + rect.width * CGFloat(i) / CGFloat(folds)
            let x1 = rect.minX + rect.width * CGFloat(i + 1) / CGFloat(folds)
            path.addQuadCurve(to: CGPoint(x: x0, y: rect.maxY - h * 0.15),
                              control: CGPoint(x: (x0 + x1) / 2, y: rect.maxY + h * 0.15))
        }
        path.closeSubpath()
        return path
    }

    /// An avocado half lying on its side: a round end and a narrower end.
    private static func pear(in rect: CGRect, pointsLeft: Bool) -> Path {
        let h = rect.height
        let big = h
        let small = h * 0.62
        let bigRect = pointsLeft
            ? CGRect(x: rect.maxX - big, y: rect.minY, width: big, height: big)
            : CGRect(x: rect.minX, y: rect.minY, width: big, height: big)
        let smallRect = pointsLeft
            ? CGRect(x: rect.minX, y: rect.midY - small / 2, width: small, height: small)
            : CGRect(x: rect.maxX - small, y: rect.midY - small / 2, width: small, height: small)
        var path = Path()
        path.addEllipse(in: bigRect)
        path.addEllipse(in: smallRect)
        // Join the two ends with straight sides, always wound the same way as the ellipses so the
        // overlaps fill instead of cancelling out.
        let leftEnd = pointsLeft ? smallRect : bigRect
        let rightEnd = pointsLeft ? bigRect : smallRect
        var waist = Path()
        waist.move(to: CGPoint(x: leftEnd.midX, y: leftEnd.minY))
        waist.addLine(to: CGPoint(x: rightEnd.midX, y: rightEnd.minY))
        waist.addLine(to: CGPoint(x: rightEnd.midX, y: rightEnd.maxY))
        waist.addLine(to: CGPoint(x: leftEnd.midX, y: leftEnd.maxY))
        waist.closeSubpath()
        path.addPath(waist)
        return path
    }
}
