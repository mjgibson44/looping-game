import SwiftUI

struct SkiView: View {
    let ctx: MiniGameContext
    @State private var model: SkiModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        if ctx.rules.infinite {
            _model = State(initialValue: SkiModel(endlessSeed: ctx.seed, tierAt: { ctx.tier(at: $0) },
                                                      overdriveAt: { InfiniteRamp.overdrive(at: $0) }))
        } else {
            var rng = ctx.makeRNG()
            let puzzle = SkiGenerator.generate(difficulty: ctx.difficulty, bonuses: ctx.rules.bonuses, rng: &rng)
            _model = State(initialValue: SkiModel(puzzle: puzzle))
        }
    }

    var body: some View {
        MiniGameScaffold(headline: "Ski through the gates") {
            VStack(spacing: 12) {
                gatePips
                Canvas { context, size in draw(in: &context, size: size) }
                    .aspectRatio(SkiTuning.width / SkiTuning.viewHeight, contentMode: .fit)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                SteerSlider(value: model.targetFraction, symbol: "figure.skiing.downhill") { model.steer(toFraction: $0) }
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.passedGates) { _, gates in
            Sound.play(.tick)
            if ctx.rules.infinite { ctx.progress(gates) }
        }
        .onChange(of: model.collectedDiamonds.count) { old, new in
            guard ctx.rules.bonuses else { return }
            for _ in old..<max(old, new) { ctx.bonus(SkiTuning.diamondSeconds) }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// One pip per gate: green once passed, red if missed. An endless course has no last gate, so it
    /// counts the gates passed instead.
    @ViewBuilder private var gatePips: some View {
        if model.isEndless {
            HStack(spacing: 6) {
                Capsule()
                    .fill(model.outcome == .lost ? Theme.failure : Theme.success)
                    .frame(width: 16, height: 8)
                Text("\(model.passedGates)")
                    .font(.system(.caption, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
            }
        } else {
            HStack(spacing: 6) {
                ForEach(0..<model.puzzle.gates.count, id: \.self) { index in
                    Capsule()
                        .fill(pipColor(index))
                        .frame(width: 16, height: 8)
                }
                Image(systemName: "flag.checkered")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(model.outcome == .won ? Theme.success : Theme.mutedInk)
            }
        }
    }

    private func pipColor(_ index: Int) -> Color {
        if index < model.nextGate { return Theme.success }
        if index == model.missedGate { return Theme.failure }
        return Theme.surfaceStrong
    }

    private func report(_ outcome: SkiModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if outcome == .lost { Haptics.thud() }
        Task {
            try? await Task.sleep(for: .milliseconds(outcome == .lost ? 450 : 150))
            if ctx.rules.scored { ctx.score(model.quality) }
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }

    // MARK: Drawing

    /// Snow: near-white in light mode, a dark blue-grey night slope in dark mode, so the gates, skier
    /// and obstacles (which brighten in dark mode) stand out as much as they do by day.
    private static let snow = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.19, green: 0.22, blue: 0.28, alpha: 1)
            : UIColor(red: 0.95, green: 0.97, blue: 1.0, alpha: 1)
    })
    /// Shading on the snow: mounds and ski tracks.
    private static let snowShade = Color(red: 0.55, green: 0.65, blue: 0.8).opacity(0.25)
    /// Pines: dark green on white snow, a lighter green on the night slope.
    private static let pine = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.32, green: 0.62, blue: 0.42, alpha: 1)
            : UIColor(red: 0.13, green: 0.45, blue: 0.27, alpha: 1)
    })
    /// Rocks: mid grey by day, a lighter grey at night.
    private static let rock = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.66, alpha: 1) : UIColor(white: 0.55, alpha: 1)
    })

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let tune = SkiTuning.self
        let s = size.width / CGFloat(tune.width)
        let distance = model.distance
        func screen(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: CGFloat(x) * s, y: CGFloat(tune.lookahead - (y - distance)) * s)
        }
        func isVisible(_ y: Double) -> Bool {
            y > distance - tune.skierFromBottom - 1.5 && y < distance + tune.lookahead + 1.5
        }
        func disc(_ c: CGPoint, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }

        // Snow, with soft mounds and the skier's tracks pressed into it.
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Self.snow))
        var mounds = Path()
        for bump in model.puzzle.bumps where isVisible(bump.y) {
            let c = screen(bump.x, bump.y)
            let w = CGFloat(bump.size) * s
            mounds.addEllipse(in: CGRect(x: c.x - w, y: c.y - w * 0.35, width: w * 2, height: w * 0.7))
        }
        context.fill(mounds, with: .color(Self.snowShade.opacity(0.6)))
        let trail = model.trail + [SkiPoint(x: model.x, y: distance)]
        if trail.count > 1 {
            var tracks = Path()
            for side in [-0.07, 0.07] {
                for (index, point) in trail.enumerated() {
                    let p = screen(point.x + side, point.y)
                    if index == 0 { tracks.move(to: p) } else { tracks.addLine(to: p) }
                }
            }
            context.stroke(tracks, with: .color(Self.snowShade), style: StrokeStyle(lineWidth: max(1, 0.035 * s), lineCap: .round))
        }

        // Finish line (an endless course has none).
        if !model.isEndless {
            let finishY = screen(0, model.puzzle.finishY).y
            var finish = Path()
            finish.move(to: CGPoint(x: 0, y: finishY))
            finish.addLine(to: CGPoint(x: size.width, y: finishY))
            context.stroke(finish, with: .color(Theme.success), style: StrokeStyle(lineWidth: max(1.5, 0.04 * s), dash: [8, 6]))
        }

        // Gates: two poles joined by a faint line. Passed gates fade; a missed gate turns red.
        for (index, gate) in model.puzzle.gates.enumerated() where isVisible(gate.y) {
            let missed = model.missedGate == index
            let color = missed ? Theme.failure : Theme.success
            let opacity = index < model.nextGate ? 0.35 : 1
            let left = screen(gate.leftPole, gate.y)
            let right = screen(gate.rightPole, gate.y)
            var line = Path()
            line.move(to: left)
            line.addLine(to: right)
            context.stroke(line, with: .color(color.opacity(0.6 * opacity)), lineWidth: max(1.5, 0.04 * s))
            let pole = 0.11 * s
            context.fill(disc(left, pole), with: .color(color.opacity(opacity)))
            context.fill(disc(right, pole), with: .color(color.opacity(opacity)))
            // Points duel: a dot at the centre of the gate to aim for.
            if ctx.rules.scored {
                context.fill(disc(screen(gate.x, gate.y), CGFloat(tune.aimDotRadius) * s),
                             with: .color(Theme.mutedInk.opacity(0.7 * opacity)))
            }
        }

        // Trees along the edges (scenery), then the obstacles, each inside its collision circle.
        for tree in model.puzzle.decor where isVisible(tree.y) {
            drawObstacle(tree, at: screen(tree.x, tree.y), s: s, hit: false, in: &context)
        }
        for (index, obstacle) in model.puzzle.obstacles.enumerated() where isVisible(obstacle.y) {
            drawObstacle(obstacle, at: screen(obstacle.x, obstacle.y), s: s, hit: model.hitObstacle == index, in: &context)
        }

        // Bonus diamonds, until picked up.
        for (index, diamond) in model.puzzle.diamonds.enumerated()
        where isVisible(diamond.y) && !model.collectedDiamonds.contains(index) {
            let c = screen(diamond.x, diamond.y)
            let w = CGFloat(SkiTuning.diamondRadius) * s, h = w * 1.35
            var shape = Path()
            shape.move(to: CGPoint(x: c.x, y: c.y - h))
            shape.addLine(to: CGPoint(x: c.x + w, y: c.y))
            shape.addLine(to: CGPoint(x: c.x, y: c.y + h))
            shape.addLine(to: CGPoint(x: c.x - w, y: c.y))
            shape.closeSubpath()
            context.fill(shape, with: .color(Theme.warning))
        }

        drawSkier(at: screen(model.x, distance), s: s, in: &context)
    }

    /// A tree is a pine seen from above: a star of branches round a darker centre. A rock is a flat lump.
    private func drawObstacle(_ obstacle: SkiObstacle, at c: CGPoint, s: CGFloat, hit: Bool, in context: inout GraphicsContext) {
        let r = CGFloat(obstacle.radius) * s
        switch obstacle.kind {
        case .tree:
            var star = Path()
            let points = 8
            for i in 0..<(points * 2) {
                let a = Double(i) / Double(points * 2) * 2 * .pi
                let length = i.isMultiple(of: 2) ? r : r * 0.62
                let p = CGPoint(x: c.x + CGFloat(cos(a)) * length, y: c.y + CGFloat(sin(a)) * length)
                if i == 0 { star.move(to: p) } else { star.addLine(to: p) }
            }
            star.closeSubpath()
            context.fill(star, with: .color(hit ? Theme.failure : Self.pine))
            context.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.3, y: c.y - r * 0.3, width: r * 0.6, height: r * 0.6)),
                         with: .color(.black.opacity(0.25)))
        case .rock:
            var lump = Path()
            for (i, factor) in obstacle.shape.enumerated() {
                let a = Double(i) / Double(obstacle.shape.count) * 2 * .pi
                let p = CGPoint(x: c.x + CGFloat(cos(a) * factor) * r, y: c.y + CGFloat(sin(a) * factor) * r)
                if i == 0 { lump.move(to: p) } else { lump.addLine(to: p) }
            }
            lump.closeSubpath()
            context.fill(lump, with: .color(hit ? Theme.failure : Self.rock))
        }
    }

    /// The skier from above, heading up the screen: two skis angled with the turn, poles out to the
    /// sides, a jacket and a helmeted head.
    private func drawSkier(at c: CGPoint, s: CGFloat, in context: inout GraphicsContext) {
        let lost = model.outcome == .lost
        let jacket = lost ? Theme.failure : Theme.accent
        let lean = max(-1, min(1, model.lean / SkiTuning.maxLateralSpeed))
        var k = context
        k.translateBy(x: c.x, y: c.y)
        k.rotate(by: .radians(lean * 0.6))

        let skiLength = 0.62 * s, skiWidth = 0.07 * s, skiGap = 0.1 * s
        var skis = Path()
        for side in [CGFloat(-1), 1] {
            let rect = CGRect(x: side * skiGap - skiWidth / 2, y: -skiLength * 0.6, width: skiWidth, height: skiLength)
            skis.addPath(Path(roundedRect: rect, cornerRadius: skiWidth / 2))
        }
        k.fill(skis, with: .color(Theme.ink))

        var poles = Path()
        for side in [CGFloat(-1), 1] {
            poles.move(to: CGPoint(x: side * 0.16 * s, y: -0.02 * s))
            poles.addLine(to: CGPoint(x: side * 0.3 * s, y: 0.26 * s))
        }
        k.stroke(poles, with: .color(Theme.ink.opacity(0.7)), style: StrokeStyle(lineWidth: max(1, 0.025 * s), lineCap: .round))

        let body = CGRect(x: -0.17 * s, y: -0.1 * s, width: 0.34 * s, height: 0.22 * s)
        k.fill(Path(roundedRect: body, cornerRadius: 0.1 * s), with: .color(jacket))
        let head = 0.085 * s
        k.fill(Path(ellipseIn: CGRect(x: -head, y: -0.06 * s - head, width: head * 2, height: head * 2)), with: .color(Theme.ink))
    }
}
