import SwiftUI

struct TargetPracticeView: View {
    let ctx: MiniGameContext
    @State private var model: TargetPracticeModel
    @State private var reported = false
    @Environment(\.colorScheme) private var colorScheme
    /// Cosmetic scenery from its own RNG, so it never touches the puzzle's random sequence.
    private let scenery: TargetPracticeScenery

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = TargetPracticeGenerator.generate(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: TargetPracticeModel(puzzle: puzzle))
        scenery = TargetPracticeScenery(seed: ctx.seed)
    }

    var body: some View {
        MiniGameScaffold(headline: "Hit the target") {
            VStack(spacing: 14) {
                Canvas { context, size in draw(in: &context, size: size) }
                    .aspectRatio(TargetPracticeTuning.fieldWidth / TargetPracticeTuning.fieldHeight, contentMode: .fit)
                    .background(RoundedRectangle(cornerRadius: Theme.cornerRadius).fill(Theme.surface))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
                    )
                HStack(spacing: 12) {
                    shotsRemaining
                    powerMeter
                }
                Spacer(minLength: 0)
                PressButton(
                    title: buttonTitle,
                    systemImage: buttonImage,
                    isEnabled: canTap,
                    onPress: { model.tap() }
                )
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
        .onChange(of: model.shots.count) { _, _ in
            if model.shots.last?.hit == true { Haptics.success() } else { Haptics.thud() }
        }
    }

    private var canTap: Bool {
        model.outcome == .playing && (model.phase == .aiming || model.phase == .powering)
    }

    private var buttonTitle: String {
        switch model.phase {
        case .aiming: "Aim"
        case .powering: "Power"
        case .flying, .settling: "…"
        }
    }

    private var buttonImage: String? {
        switch model.phase {
        case .aiming: "scope"
        case .powering: "bolt.fill"
        case .flying, .settling: nil
        }
    }

    private var shotsRemaining: some View {
        HStack(spacing: 4) {
            ForEach(0..<model.puzzle.shots, id: \.self) { index in
                Image(systemName: "arrow.up.right")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(index < model.shotsRemaining ? Theme.ink : Theme.mutedInk.opacity(0.3))
            }
        }
        .accessibilityLabel("\(model.shotsRemaining) shots left")
    }

    private var powerMeter: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.surfaceStrong)
                    .overlay(Capsule().stroke(Theme.mutedInk.opacity(0.2), lineWidth: 1))
                Capsule()
                    .fill(
                        LinearGradient(colors: [Theme.success, Color.yellow, Theme.warning, Theme.failure],
                                       startPoint: .leading, endPoint: .trailing)
                    )
                    .frame(width: proxy.size.width)
                    .mask(alignment: .leading) {
                        Capsule().frame(width: proxy.size.width * model.displayPower)
                    }
            }
        }
        .frame(height: 14)
        .opacity(model.phase == .powering ? 1 : 0.5)
    }

    private func report(_ outcome: TargetPracticeModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        ctx.finish(outcome == .won ? .success : .failure)
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let tune = TargetPracticeTuning.self
        let palette = TargetPracticePalette(scheme: colorScheme)
        let s = size.width / CGFloat(tune.fieldWidth)
        func screen(_ p: TargetPracticePoint) -> CGPoint {
            CGPoint(x: CGFloat(p.x) * s, y: size.height - CGFloat(p.y) * s)
        }
        func screen(_ x: Double, _ y: Double) -> CGPoint { screen(TargetPracticePoint(x: x, y: y)) }

        drawSky(&context, size: size, s: s, palette: palette, screen: screen)
        drawHills(&context, size: size, s: s, palette: palette)
        drawGrass(&context, size: size, s: s, palette: palette)

        // Target on a wooden stand.
        let puzzle = model.puzzle
        drawStand(&context, x: puzzle.targetX, centerY: model.targetY, s: s, palette: palette, screen: screen)
        let center = screen(puzzle.targetX, model.targetY)
        drawTarget(&context, center: center, radius: CGFloat(puzzle.targetRadius) * s)

        if let barrier = puzzle.barrier {
            let topLeft = screen(barrier.x, barrier.top)
            let rect = CGRect(x: topLeft.x, y: topLeft.y,
                              width: CGFloat(barrier.width) * s, height: CGFloat(barrier.top - barrier.bottom) * s)
            drawBarrier(&context, rect: rect, groundY: size.height, s: s, palette: palette)
        }

        // The shot that just landed: only its arrow, and only until the next aim starts.
        if model.phase == .settling, let shot = model.shots.last {
            drawFlightArrow(along: shot.trace, in: &context, screen: screen, s: s)
        }

        // Arrow in flight, with its trail.
        if let shot = model.current {
            drawTrace(shot.trace, in: &context, screen: screen, palette: palette)
            drawFlightArrow(along: shot.trace, in: &context, screen: screen, s: s)
        }

        // Aim line, then the bow with an arrow nocked.
        let bow = screen(tune.bowX, tune.bowY)
        let angle = model.displayAngle * .pi / 180
        let readying = model.phase == .aiming || model.phase == .powering
        if readying {
            let length = CGFloat(model.phase == .powering ? 1.2 + 1.2 * model.displayPower : 1.8) * s
            var aim = Path()
            aim.move(to: bow)
            aim.addLine(to: CGPoint(x: bow.x + CGFloat(cos(angle)) * length, y: bow.y - CGFloat(sin(angle)) * length))
            context.stroke(aim, with: .color(model.phase == .powering ? Theme.warning : Theme.accent),
                           style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [6, 6]))
        }
        drawBow(&context, at: bow, angle: angle, s: s, nocked: readying && model.shotsRemaining > 0)
    }

    // MARK: Scenery

    private func drawSky(_ context: inout GraphicsContext, size: CGSize, s: CGFloat, palette: TargetPracticePalette,
                         screen: (Double, Double) -> CGPoint) {
        let full = Path(CGRect(origin: .zero, size: size))
        context.fill(full, with: .linearGradient(
            Gradient(colors: [palette.skyTop, palette.skyBottom]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)
        ))

        if palette.isDark {
            var stars = Path()
            for star in scenery.stars {
                let p = CGPoint(x: CGFloat(star.x) * size.width, y: CGFloat(star.y) * size.height * 0.6)
                let r = CGFloat(star.size)
                stars.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            }
            context.fill(stars, with: .color(Color.white.opacity(0.7)))
        }

        // Sun by day, a crescent moon by night.
        let sun = screen(1.4, 6.0)
        let glow = 1.3 * s
        context.fill(Path(ellipseIn: CGRect(x: sun.x - glow, y: sun.y - glow, width: glow * 2, height: glow * 2)),
                     with: .radialGradient(Gradient(colors: [palette.sunGlow, palette.sunGlow.opacity(0)]),
                                           center: sun, startRadius: 0, endRadius: glow))
        let r = 0.36 * s
        let disc = Path(ellipseIn: CGRect(x: sun.x - r, y: sun.y - r, width: r * 2, height: r * 2))
        context.fill(disc, with: .color(palette.sun))
        if palette.isDark {
            var shade = context
            shade.clip(to: disc)
            shade.fill(Path(ellipseIn: CGRect(x: sun.x - r * 0.55, y: sun.y - r * 1.15, width: r * 2, height: r * 2)),
                       with: .color(palette.skyTop.opacity(0.85)))
        }

        // Clouds drift on the game clock and wrap round.
        let span = TargetPracticeTuning.fieldWidth + 3
        for cloud in scenery.clouds {
            let travelled = (cloud.x + model.time * cloud.speed).truncatingRemainder(dividingBy: span)
            let c = screen(travelled - 1.5, cloud.y)
            drawCloud(&context, at: c, width: CGFloat(cloud.width) * s, color: palette.cloud)
        }
    }

    private func drawCloud(_ context: inout GraphicsContext, at c: CGPoint, width w: CGFloat, color: Color) {
        var puff = Path()
        puff.addEllipse(in: CGRect(x: c.x - w * 0.5, y: c.y - w * 0.12, width: w, height: w * 0.28))
        puff.addEllipse(in: CGRect(x: c.x - w * 0.32, y: c.y - w * 0.28, width: w * 0.38, height: w * 0.34))
        puff.addEllipse(in: CGRect(x: c.x - w * 0.06, y: c.y - w * 0.36, width: w * 0.42, height: w * 0.42))
        context.fill(puff, with: .linearGradient(
            Gradient(colors: [color, color.opacity(0.7)]),
            startPoint: CGPoint(x: c.x, y: c.y - w * 0.36), endPoint: CGPoint(x: c.x, y: c.y + w * 0.16)
        ))
    }

    /// Two layers of rolling hills along the bottom.
    private func drawHills(_ context: inout GraphicsContext, size: CGSize, s: CGFloat, palette: TargetPracticePalette) {
        let layers: [(base: Double, amplitude: Double, color: Color, phase: Double)] = [
            (1.25, 0.4, palette.farHill, scenery.hillPhases.0),
            (0.6, 0.25, palette.nearHill, scenery.hillPhases.1),
        ]
        for layer in layers {
            var hill = Path()
            hill.move(to: CGPoint(x: 0, y: size.height))
            var x = 0.0
            while x <= TargetPracticeTuning.fieldWidth + 0.25 {
                let wave1 = sin(x * 0.7 + layer.phase)
                let wave2 = sin(x * 1.6 + layer.phase * 2.3)
                let h = layer.base + layer.amplitude * (0.65 * wave1 + 0.35 * wave2)
                hill.addLine(to: CGPoint(x: CGFloat(x) * s, y: size.height - CGFloat(h) * s))
                x += 0.25
            }
            hill.addLine(to: CGPoint(x: size.width, y: size.height))
            hill.closeSubpath()
            context.fill(hill, with: .linearGradient(
                Gradient(colors: [layer.color, layer.color.deepened()]),
                startPoint: CGPoint(x: 0, y: size.height - CGFloat(layer.base + layer.amplitude) * s),
                endPoint: CGPoint(x: 0, y: size.height)
            ))
        }
    }

    /// A grass strip along the ground with a few tufts.
    private func drawGrass(_ context: inout GraphicsContext, size: CGSize, s: CGFloat, palette: TargetPracticePalette) {
        let depth = 0.16 * s
        let rect = CGRect(x: 0, y: size.height - depth, width: size.width, height: depth)
        context.fill(Path(rect), with: .linearGradient(
            Gradient(colors: [palette.grass, palette.grass.deepened()]),
            startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)
        ))
        var tufts = Path()
        for tuft in scenery.tufts {
            let x = CGFloat(tuft) * size.width
            let base = rect.minY + 1
            tufts.move(to: CGPoint(x: x - 3, y: base))
            tufts.addLine(to: CGPoint(x: x - 4, y: base - 5))
            tufts.move(to: CGPoint(x: x, y: base))
            tufts.addLine(to: CGPoint(x: x, y: base - 7))
            tufts.move(to: CGPoint(x: x + 3, y: base))
            tufts.addLine(to: CGPoint(x: x + 4.5, y: base - 5))
        }
        context.stroke(tufts, with: .color(palette.grass), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
    }

    /// A post from the ground to the target centre, with two splayed legs.
    private func drawStand(_ context: inout GraphicsContext, x: Double, centerY: Double, s: CGFloat,
                           palette: TargetPracticePalette, screen: (Double, Double) -> CGPoint) {
        let foot = screen(x, 0)
        let top = screen(x, centerY)
        let postWidth = max(3, 0.1 * s)
        var legs = Path()
        let legTop = screen(x, min(centerY, 0.9))
        legs.move(to: legTop)
        legs.addLine(to: CGPoint(x: foot.x - 0.38 * s, y: foot.y))
        legs.move(to: legTop)
        legs.addLine(to: CGPoint(x: foot.x + 0.38 * s, y: foot.y))
        context.stroke(legs, with: .color(palette.woodDark), style: StrokeStyle(lineWidth: postWidth * 0.8, lineCap: .round))
        let post = CGRect(x: top.x - postWidth / 2, y: top.y, width: postWidth, height: foot.y - top.y)
        context.fill(Path(post), with: .linearGradient(
            Gradient(colors: [palette.woodLight, palette.woodDark]),
            startPoint: CGPoint(x: post.minX, y: 0), endPoint: CGPoint(x: post.maxX, y: 0)
        ))
    }

    /// Classic archery face: white, black, blue, red and gold rings, all within the hit radius.
    private func drawTarget(_ context: inout GraphicsContext, center: CGPoint, radius: CGFloat) {
        let rings: [(CGFloat, Color)] = [
            (1, Color(white: 0.97)),
            (0.8, Color(white: 0.15)),
            (0.6, Color(red: 0.2, green: 0.55, blue: 0.95)),
            (0.4, Color(red: 0.9, green: 0.2, blue: 0.22)),
            (0.2, Color(red: 1, green: 0.82, blue: 0.2)),
        ]
        for (fraction, color) in rings {
            let r = radius * fraction
            context.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)),
                         with: .color(color))
        }
        // Soft shading for a little depth, and a crisp rim.
        let face = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        context.fill(face, with: .radialGradient(
            Gradient(colors: [Color.white.opacity(0.18), Color.black.opacity(0.12)]),
            center: CGPoint(x: center.x - radius * 0.3, y: center.y - radius * 0.35),
            startRadius: 0, endRadius: radius * 1.3
        ))
        context.stroke(face, with: .color(Color.black.opacity(0.45)), lineWidth: 1)
    }

    /// A floating stone pillar with mortar lines and a mossy cap.
    private func drawBarrier(_ context: inout GraphicsContext, rect: CGRect, groundY: CGFloat, s: CGFloat,
                             palette: TargetPracticePalette) {
        let corner = min(4, rect.width / 2)
        let shape = Path(roundedRect: rect, cornerRadius: corner)
        // A shadow on the ground beneath it.
        let shadowWidth = rect.width * 2.2
        let shadowY = groundY - 0.08 * s
        let shadowRect = CGRect(x: rect.midX - shadowWidth / 2, y: shadowY - 2.5, width: shadowWidth, height: 5)
        context.fill(Path(ellipseIn: shadowRect), with: .color(Color.black.opacity(0.18)))

        context.fill(shape, with: .linearGradient(
            Gradient(colors: [palette.stoneLight, palette.stoneDark]),
            startPoint: CGPoint(x: rect.minX, y: rect.midY), endPoint: CGPoint(x: rect.maxX, y: rect.midY)
        ))
        var mortar = Path()
        let course = max(6, 0.22 * s)
        var y = rect.minY + course
        var row = 0
        while y < rect.maxY - 1 {
            mortar.move(to: CGPoint(x: rect.minX, y: y))
            mortar.addLine(to: CGPoint(x: rect.maxX, y: y))
            let jointX = rect.minX + rect.width * (row.isMultiple(of: 2) ? 0.35 : 0.65)
            mortar.move(to: CGPoint(x: jointX, y: y))
            mortar.addLine(to: CGPoint(x: jointX, y: min(y + course, rect.maxY)))
            y += course
            row += 1
        }
        var inside = context
        inside.clip(to: shape)
        inside.stroke(mortar, with: .color(Color.black.opacity(0.25)), lineWidth: 1)
        let cap = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: min(rect.height, max(3, 0.08 * s)))
        inside.fill(Path(cap), with: .color(palette.moss))
        context.stroke(shape, with: .color(Color.black.opacity(0.35)), lineWidth: 1)
    }

    // MARK: Arrows and bow

    /// A soft trail behind the arrow, fading toward the bow.
    private func drawTrace(_ trace: [TargetPracticePoint], in context: inout GraphicsContext,
                           screen: (TargetPracticePoint) -> CGPoint, palette: TargetPracticePalette) {
        guard trace.count > 1, let first = trace.first, let last = trace.last else { return }
        var path = Path()
        path.move(to: screen(first))
        for point in trace.dropFirst() { path.addLine(to: screen(point)) }
        context.stroke(path, with: .linearGradient(
            Gradient(colors: [palette.trail.opacity(0.1), palette.trail.opacity(0.75)]),
            startPoint: screen(first), endPoint: screen(last)
        ), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 4]))
    }

    private func drawFlightArrow(along trace: [TargetPracticePoint], in context: inout GraphicsContext,
                                 screen: (TargetPracticePoint) -> CGPoint, s: CGFloat) {
        guard let tip = trace.last else { return }
        let previous = trace.count > 1 ? trace[trace.count - 2] : TargetPracticePoint(x: tip.x - 1, y: tip.y)
        let heading = atan2(tip.y - previous.y, tip.x - previous.x)
        let length = 0.8
        let tail = TargetPracticePoint(x: tip.x - cos(heading) * length, y: tip.y - sin(heading) * length)
        drawArrow(&context, tip: screen(tip), tail: screen(tail), s: s)
    }

    /// A wooden shaft, a steel head and red fletching, in whatever frame `context` is in.
    private func drawArrow(_ context: inout GraphicsContext, tip: CGPoint, tail: CGPoint, s: CGFloat) {
        let dx = tip.x - tail.x
        let dy = tip.y - tail.y
        let length = max(CGFloat(hypot(Double(dx), Double(dy))), 0.001)
        let d = CGPoint(x: dx / length, y: dy / length)
        let n = CGPoint(x: -d.y, y: d.x)
        func at(_ along: CGFloat, _ side: CGFloat) -> CGPoint {
            CGPoint(x: tail.x + d.x * along * s + n.x * side * s, y: tail.y + d.y * along * s + n.y * side * s)
        }
        let headLength: CGFloat = 0.2

        var shaft = Path()
        shaft.move(to: tail)
        shaft.addLine(to: at(0.8 - headLength * 0.6, 0))
        context.stroke(shaft, with: .color(Color(red: 0.62, green: 0.42, blue: 0.24)),
                       style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

        var head = Path()
        head.move(to: tip)
        head.addLine(to: at(0.8 - headLength, 0.075))
        head.addLine(to: at(0.8 - headLength * 0.75, 0))
        head.addLine(to: at(0.8 - headLength, -0.075))
        head.closeSubpath()
        context.fill(head, with: .linearGradient(
            Gradient(colors: [Color(white: 0.88), Color(white: 0.45)]),
            startPoint: at(0.8 - headLength, 0.075), endPoint: at(0.8 - headLength, -0.075)
        ))

        for side: CGFloat in [-1, 1] {
            var vane = Path()
            vane.move(to: at(0.3, 0))
            vane.addLine(to: at(0.06, 0.1 * side))
            vane.addLine(to: at(-0.02, 0.1 * side))
            vane.addLine(to: at(0.04, 0))
            vane.closeSubpath()
            context.fill(vane, with: .color(side < 0 ? Theme.failure : Theme.failure.mix(with: .white, by: 0.35)))
        }
    }

    /// A recurve bow in its own frame (+x is the aim direction), with the string drawn back by the
    /// power meter and an arrow nocked while aiming.
    private func drawBow(_ context: inout GraphicsContext, at bow: CGPoint, angle: Double, s: CGFloat, nocked: Bool) {
        var k = context
        k.translateBy(x: bow.x, y: bow.y)
        k.rotate(by: .radians(-angle))
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }

        let pull = CGFloat(model.phase == .powering ? model.displayPower : 0)
        let topTip = p(0.14, -0.53)
        let bottomTip = p(0.14, 0.53)
        let nock = p(0.14 - 0.38 * pull, 0)

        var string = Path()
        string.move(to: topTip)
        string.addLine(to: nock)
        string.addLine(to: bottomTip)
        k.stroke(string, with: .color(Color(white: 0.92).opacity(0.9)), lineWidth: 1)

        if nocked {
            drawArrow(&k, tip: CGPoint(x: nock.x + 0.8 * s, y: nock.y), tail: nock, s: s)
        }

        var limbs = Path()
        limbs.move(to: p(0.22, -0.62))
        limbs.addQuadCurve(to: topTip, control: p(0.13, -0.6))
        limbs.addQuadCurve(to: p(0.55, 0), control: p(0.55, -0.45))
        limbs.addQuadCurve(to: bottomTip, control: p(0.55, 0.45))
        limbs.addQuadCurve(to: p(0.22, 0.62), control: p(0.13, 0.6))
        let wood = Color(red: 0.55, green: 0.32, blue: 0.15)
        k.stroke(limbs, with: .color(wood.deepened()), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
        k.stroke(limbs, with: .color(wood.mix(with: .white, by: 0.25)),
                 style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        let grip = CGRect(x: 0.47 * s, y: -0.11 * s, width: 0.14 * s, height: 0.22 * s)
        k.fill(Path(roundedRect: grip, cornerRadius: 0.05 * s), with: .color(Color(red: 0.25, green: 0.15, blue: 0.1)))
        k.fill(Path(ellipseIn: CGRect(x: 0.5 * s, y: -0.03 * s, width: 0.06 * s, height: 0.06 * s)),
               with: .color(Theme.accent))
    }
}

// MARK: - Scenery and palette

/// Seeded positions for the cosmetic scenery.
private struct TargetPracticeScenery {
    struct Cloud {
        let x: Double
        let y: Double
        let width: Double
        /// World units per second.
        let speed: Double
    }

    struct Star {
        /// 0...1 across the field.
        let x: Double
        /// 0...1 of the upper sky.
        let y: Double
        let size: Double
    }

    let clouds: [Cloud]
    let stars: [Star]
    /// 0...1 across the field.
    let tufts: [Double]
    let hillPhases: (Double, Double)

    init(seed: UInt64) {
        var rng = SeededRNG(seed: seed ^ 0x7A26_E7C1_0D5C_E4E5)
        var clouds: [Cloud] = []
        for k in 0..<3 {
            clouds.append(Cloud(x: Double(k) * 4.3 + rng.unit() * 2,
                                y: 4.7 + rng.unit() * 1.6,
                                width: 1.4 + rng.unit() * 0.9,
                                speed: 0.12 + rng.unit() * 0.12))
        }
        self.clouds = clouds
        stars = (0..<24).map { _ in Star(x: rng.unit(), y: rng.unit(), size: 0.5 + rng.unit() * 0.8) }
        tufts = (0..<9).map { k in (Double(k) + 0.2 + 0.6 * rng.unit()) / 9 }
        hillPhases = (rng.unit() * 2 * .pi, rng.unit() * 2 * .pi)
    }
}

private struct TargetPracticePalette {
    let isDark: Bool
    let skyTop: Color
    let skyBottom: Color
    let sun: Color
    let sunGlow: Color
    let cloud: Color
    let farHill: Color
    let nearHill: Color
    let grass: Color
    let woodLight: Color
    let woodDark: Color
    let stoneLight: Color
    let stoneDark: Color
    let moss: Color
    let trail: Color

    init(scheme: ColorScheme) {
        isDark = scheme == .dark
        woodLight = Color(red: 0.66, green: 0.47, blue: 0.3)
        woodDark = Color(red: 0.42, green: 0.28, blue: 0.17)
        if isDark {
            skyTop = Color(red: 0.06, green: 0.08, blue: 0.2)
            skyBottom = Color(red: 0.22, green: 0.22, blue: 0.4)
            sun = Color(red: 0.95, green: 0.94, blue: 0.85)
            sunGlow = Color(red: 0.8, green: 0.85, blue: 1).opacity(0.25)
            cloud = Color(red: 0.55, green: 0.58, blue: 0.75).opacity(0.35)
            farHill = Color(red: 0.16, green: 0.22, blue: 0.32)
            nearHill = Color(red: 0.13, green: 0.26, blue: 0.24)
            grass = Color(red: 0.2, green: 0.42, blue: 0.26)
            stoneLight = Color(red: 0.58, green: 0.6, blue: 0.66)
            stoneDark = Color(red: 0.36, green: 0.38, blue: 0.44)
            moss = Color(red: 0.3, green: 0.58, blue: 0.34)
            trail = Color.white
        } else {
            skyTop = Color(red: 0.42, green: 0.7, blue: 0.98)
            skyBottom = Color(red: 0.86, green: 0.94, blue: 1)
            sun = Color(red: 1, green: 0.9, blue: 0.45)
            sunGlow = Color(red: 1, green: 0.85, blue: 0.4).opacity(0.5)
            cloud = Color.white.opacity(0.92)
            farHill = Color(red: 0.6, green: 0.78, blue: 0.66)
            nearHill = Color(red: 0.42, green: 0.7, blue: 0.42)
            grass = Color(red: 0.3, green: 0.62, blue: 0.3)
            stoneLight = Color(red: 0.7, green: 0.71, blue: 0.75)
            stoneDark = Color(red: 0.47, green: 0.48, blue: 0.53)
            moss = Color(red: 0.36, green: 0.66, blue: 0.32)
            trail = Color(red: 0.16, green: 0.24, blue: 0.4)
        }
    }
}
