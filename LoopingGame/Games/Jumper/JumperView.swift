import SwiftUI

struct JumperView: View {
    let ctx: MiniGameContext
    @State private var model: JumperModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        if ctx.rules.infinite {
            _model = State(initialValue: JumperModel(endlessSeed: ctx.seed, tierAt: { ctx.tier(at: $0) },
                                                         overdriveAt: { InfiniteRamp.overdrive(at: $0) }))
        } else {
            var rng = ctx.makeRNG()
            let puzzle = JumperGenerator.generate(difficulty: ctx.difficulty, rng: &rng)
            _model = State(initialValue: JumperModel(puzzle: puzzle))
        }
    }

    var body: some View {
        MiniGameScaffold(headline: "Don't get hit") {
            VStack(spacing: 14) {
                progressBar
                Canvas { context, size in draw(in: &context, size: size) }
                    .aspectRatio(JumperTuning.viewWidth / JumperTuning.viewHeight, contentMode: .fit)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    PressButton(
                        title: "Duck",
                        systemImage: "arrow.down",
                        tint: Theme.warning,
                        isEnabled: model.outcome == .playing,
                        onPress: { model.duck() }
                    )
                    PressButton(
                        title: "Jump",
                        systemImage: "arrow.up",
                        isEnabled: model.outcome == .playing,
                        onPress: { model.jump() }
                    )
                }
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.cleared) { _, cleared in
            if ctx.rules.infinite { ctx.progress(cleared) }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// How far through the level. An endless course has no end, so the bar's space stays empty.
    private var progressBar: some View {
        GeometryReader { proxy in
            if !model.isEndless {
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.surfaceStrong)
                    Capsule()
                        .fill(Theme.success)
                        .frame(width: proxy.size.width * model.progress)
                }
            }
        }
        .frame(height: 6)
    }

    private func report(_ outcome: JumperModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if outcome == .lost { Haptics.thud() }
        Task {
            try? await Task.sleep(for: .milliseconds(outcome == .lost ? 450 : 150))
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let t = JumperTuning.self
        let s = size.width / CGFloat(t.viewWidth)
        let line = max(1.5, s * 0.04)
        let groundY = size.height - CGFloat(t.groundDepth) * s
        func screen(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: CGFloat(x) * s, y: groundY - CGFloat(y) * s)
        }
        let scroll = model.scroll

        // A pillar is a platform standing between pits: it reaches down through the pit.
        let obstacles = model.puzzle.obstacles
        func isPit(_ index: Int, touching x: Double) -> Bool {
            guard obstacles.indices.contains(index), obstacles[index].kind == .pit else { return false }
            let pit = obstacles[index]
            return abs(pit.x - x) < 1e-6 || abs(pit.x + pit.width - x) < 1e-6
        }
        func isPillar(_ index: Int) -> Bool {
            let obstacle = obstacles[index]
            return obstacle.kind == .platform
                && (isPit(index - 1, touching: obstacle.x) || isPit(index + 1, touching: obstacle.x + obstacle.width))
        }

        // Ground (with gaps for pits and the pillars in them), with a dashed guide that scrolls to show
        // the speed.
        // Only the gaps on screen matter. The ground is drawn as plain rectangles between them: path
        // boolean operations are too slow to run every frame.
        let pits = obstacles.indices
            .filter { (obstacles[$0].kind == .pit || isPillar($0))
                && obstacles[$0].x - scroll < t.viewWidth + 1 && obstacles[$0].x + obstacles[$0].width - scroll > -1 }
            .map { obstacles[$0] }
        var ground = Path()
        var groundStart: CGFloat = 0
        for pit in pits.sorted(by: { $0.x < $1.x }) {
            let left = CGFloat(pit.x - scroll) * s
            if left > groundStart {
                ground.addRect(CGRect(x: groundStart, y: groundY, width: left - groundStart, height: size.height - groundY))
            }
            groundStart = max(groundStart, left + CGFloat(pit.width) * s)
        }
        if groundStart < size.width {
            ground.addRect(CGRect(x: groundStart, y: groundY, width: size.width - groundStart, height: size.height - groundY))
        }
        context.fill(ground, with: .color(Theme.surfaceStrong))
        var ticks = Path()
        var x = -scroll.truncatingRemainder(dividingBy: 1)
        while x < t.viewWidth + 1 {
            let worldX = x + scroll
            if !pits.contains(where: { worldX + 0.4 > $0.x && worldX < $0.x + $0.width }) {
                ticks.move(to: screen(x, -t.groundDepth / 2))
                ticks.addLine(to: screen(x + 0.4, -t.groundDepth / 2))
            }
            x += 1
        }
        context.stroke(ticks, with: .color(Theme.mutedInk.opacity(0.4)),
                       style: StrokeStyle(lineWidth: line, lineCap: .round))

        // Finish line and flag (an endless course has none).
        let finishX = model.isEndless ? .infinity : model.puzzle.finishX - scroll
        if finishX < t.viewWidth + 0.5 {
            var finish = Path()
            finish.move(to: screen(finishX, 0))
            finish.addLine(to: screen(finishX, t.viewHeight))
            context.stroke(finish, with: .color(Theme.success), style: StrokeStyle(lineWidth: line * 1.5, dash: [s * 0.2, s * 0.15]))
            var flag = context.resolve(Image(systemName: "flag.fill"))
            flag.shading = .color(Theme.success)
            context.draw(flag, at: screen(finishX + 0.35, 1.3))
        }

        // Platforms are ground you can stand on (a pillar between pits reaches down through the pit);
        // walls (to jump) and hanging blocks (to duck under, or not to jump into) are hazards.
        let top = t.viewHeight - t.groundDepth
        var floors = Path()
        var blocks = Path()
        var hit = Path()
        for (index, obstacle) in obstacles.enumerated() {
            let left = obstacle.x - scroll
            if left > t.viewWidth { break }
            if left + obstacle.width < 0 { continue }
            let rect: CGRect
            switch obstacle.kind {
            case .wall, .platform:
                let a = screen(left, obstacle.height)
                // A pillar runs off the bottom of the canvas (so its lower corners are clipped).
                let bottom = isPillar(index) ? -t.groundDepth - 0.2 : 0
                rect = CGRect(x: a.x, y: a.y, width: CGFloat(obstacle.width) * s,
                              height: CGFloat(obstacle.height - bottom) * s)
            case .high, .ceiling:
                let a = screen(left, top)
                rect = CGRect(x: a.x, y: a.y, width: CGFloat(obstacle.width) * s,
                              height: CGFloat(top - obstacle.height) * s)
            case .pit:
                continue
            }
            let shape = Path(roundedRect: rect, cornerRadius: s * 0.08)
            if model.hitObstacleIndex == index {
                hit.addPath(shape)
            } else if obstacle.kind == .platform {
                floors.addPath(shape)
            } else {
                blocks.addPath(shape)
            }
        }
        context.fill(floors, with: .color(Theme.mutedInk.opacity(0.45)))
        context.fill(blocks, with: .color(Theme.ink))
        context.fill(hit, with: .color(Theme.failure))

        // Player: a stick figure filling its hitbox. It runs, tucks its legs in the air and crouches to duck.
        let height = model.playerVisualHeight
        let origin = screen(t.playerX - t.playerWidth / 2, model.playerBottom + height)
        let box = CGRect(x: origin.x, y: origin.y, width: CGFloat(t.playerWidth) * s, height: CGFloat(height) * s)
        let color: Color = model.outcome == .lost ? Theme.failure : Theme.accent
        drawStickFigure(in: &context, box: box, color: color, s: s)
    }

    private func drawStickFigure(in context: inout GraphicsContext, box: CGRect, color: Color, s: CGFloat) {
        let w = box.width, h = box.height
        func p(_ fx: CGFloat, _ fy: CGFloat) -> CGPoint { CGPoint(x: box.minX + fx * w, y: box.minY + fy * h) }
        var limbs = Path()
        func line(_ points: CGPoint...) {
            limbs.move(to: points[0])
            for point in points.dropFirst() { limbs.addLine(to: point) }
        }
        let head: CGPoint
        let r: CGFloat
        if model.isDucking {
            // Crouched low, leaning forward.
            r = h * 0.2
            head = p(0.74, 0.22)
            let hip = p(0.3, 0.55)
            line(p(0.6, 0.38), hip)
            line(hip, p(0.5, 0.75), p(0.38, 1))
            line(hip, p(0.2, 0.8), p(0.1, 1))
            line(p(0.55, 0.42), p(0.9, 0.6))
        } else {
            r = min(w * 0.24, h * 0.13)
            head = p(0.55, 0.13)
            let neck = p(0.5, 0.26)
            let hip = p(0.46, 0.6)
            line(neck, hip)
            if model.isAirborne {
                // In the air: knees up, arms raised.
                line(hip, p(0.85, 0.7), p(0.5, 0.92))
                line(hip, p(0.7, 0.8), p(0.3, 0.95))
                line(p(0.5, 0.32), p(0.95, 0.12))
                line(p(0.5, 0.32), p(0.1, 0.18))
            } else {
                // Running: legs and arms swing in opposite phase.
                let swing = CGFloat(sin(model.time * 2 * .pi * 3))
                line(hip, p(0.5 + 0.3 * swing, 0.8), p(0.46 + 0.42 * swing, 1))
                line(hip, p(0.5 - 0.3 * swing, 0.8), p(0.46 - 0.42 * swing, 1))
                line(p(0.5, 0.33), p(0.5 - 0.35 * swing, 0.5))
                line(p(0.5, 0.33), p(0.5 + 0.35 * swing, 0.5))
            }
        }
        context.stroke(limbs, with: .color(color),
                       style: StrokeStyle(lineWidth: max(2, 0.08 * s), lineCap: .round, lineJoin: .round))
        context.fill(Path(ellipseIn: CGRect(x: head.x - r, y: head.y - r, width: r * 2, height: r * 2)), with: .color(color))
    }
}
