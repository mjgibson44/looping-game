import SwiftUI

struct SkiView: View {
    let ctx: MiniGameContext
    @State private var model: SkiModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = SkiGenerator.generate(difficulty: ctx.difficulty, bonuses: ctx.rules.bonuses, rng: &rng)
        _model = State(initialValue: SkiModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Ski through the gates") {
            VStack(spacing: 12) {
                gatePips
                // The canvas fills the screen out to the sides; the course keeps its proportions in the
                // middle of it.
                Canvas { context, size in draw(in: &context, size: size) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .miniGameEdgeToEdge()
                    .clipped()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                SteerSlider(value: model.targetFraction, symbol: "figure.skiing.downhill") { model.steer(toFraction: $0) }
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.passedGates) { _, _ in Sound.play(.tick) }
        .onChange(of: model.collectedDiamonds.count) { old, new in
            guard ctx.rules.bonuses else { return }
            for _ in old..<max(old, new) { ctx.bonus(SkiTuning.diamondSeconds) }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// One pip per gate: ink once passed, red if missed.
    private var gatePips: some View {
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

    /// Snow is the screen's own paper, with no card behind the course; trees and rocks are ink, like
    /// every other hazard.
    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let tune = SkiTuning.self
        // The course is `width × viewHeight` units, as large as fits inside the side gaps, centred.
        let s = min((size.width - 2 * MiniGameLayout.sideInset) / CGFloat(tune.width),
                    size.height / CGFloat(tune.viewHeight))
        let left = (size.width - CGFloat(tune.width) * s) / 2
        let top = (size.height - CGFloat(tune.viewHeight) * s) / 2
        let distance = model.distance
        func screen(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: left + CGFloat(x) * s, y: top + CGFloat(tune.lookahead - (y - distance)) * s)
        }
        func isVisible(_ y: Double) -> Bool {
            y > distance - tune.skierFromBottom - 1.5 && y < distance + tune.lookahead + 1.5
        }
        func disc(_ c: CGPoint, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }

        // Finish line.
        let finishY = screen(0, model.puzzle.finishY).y
        var finish = Path()
        finish.move(to: CGPoint(x: 0, y: finishY))
        finish.addLine(to: CGPoint(x: size.width, y: finishY))
        context.stroke(finish, with: .color(Theme.success), style: StrokeStyle(lineWidth: max(1.5, 0.04 * s), dash: [8, 6]))

        // Gates: two orange poles joined by a faint line. Passed gates fade; a missed gate turns red.
        for (index, gate) in model.puzzle.gates.enumerated() where isVisible(gate.y) {
            let missed = model.missedGate == index
            let color = missed ? Theme.failure : Theme.accent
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
            drawObstacle(tree, at: screen(tree.x, tree.y), s: s, hit: false, scenery: true, in: &context)
        }
        for (index, obstacle) in model.puzzle.obstacles.enumerated() where isVisible(obstacle.y) {
            drawObstacle(obstacle, at: screen(obstacle.x, obstacle.y), s: s, hit: model.hitObstacle == index, scenery: false, in: &context)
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

    /// A tree is a pine, one flat triangle; a rock is a flat lump in muted ink. Edge trees are faded,
    /// since they're only scenery.
    private func drawObstacle(_ obstacle: SkiObstacle, at c: CGPoint, s: CGFloat, hit: Bool, scenery: Bool,
                              in context: inout GraphicsContext) {
        let r = CGFloat(obstacle.radius) * s
        let base = obstacle.kind == .tree ? Theme.ink : Theme.mutedInk
        let color = hit ? Theme.failure : scenery ? base.opacity(0.3) : base
        switch obstacle.kind {
        case .tree:
            var pine = Path()
            pine.move(to: CGPoint(x: c.x, y: c.y - r * 1.15))
            pine.addLine(to: CGPoint(x: c.x + r, y: c.y + r * 0.75))
            pine.addLine(to: CGPoint(x: c.x - r, y: c.y + r * 0.75))
            pine.closeSubpath()
            context.fill(pine, with: .color(color))
        case .rock:
            var lump = Path()
            for (i, factor) in obstacle.shape.enumerated() {
                let a = Double(i) / Double(obstacle.shape.count) * 2 * .pi
                let p = CGPoint(x: c.x + CGFloat(cos(a) * factor) * r, y: c.y + CGFloat(sin(a) * factor) * r)
                if i == 0 { lump.move(to: p) } else { lump.addLine(to: p) }
            }
            lump.closeSubpath()
            context.fill(lump, with: .color(color))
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
