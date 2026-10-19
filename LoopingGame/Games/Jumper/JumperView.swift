import SwiftUI

struct JumperView: View {
    let ctx: MiniGameContext
    @State private var model: JumperModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = JumperGenerator.generate(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: JumperModel(puzzle: puzzle))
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
                        onPress: { model.pressJump() },
                        onRelease: { model.releaseJump() }
                    )
                }
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private var progressBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceStrong)
                Capsule()
                    .fill(Theme.success)
                    .frame(width: proxy.size.width * model.progress)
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

        // Ground (with gaps for pits), with a dashed guide that scrolls to show the speed.
        let pits = model.puzzle.obstacles.filter { $0.kind == .pit }
        var ground = Path(CGRect(x: 0, y: groundY, width: size.width, height: size.height - groundY))
        for pit in pits {
            let left = CGFloat(pit.x - scroll) * s
            ground = ground.subtracting(Path(CGRect(x: left, y: groundY, width: CGFloat(pit.width) * s,
                                                    height: size.height - groundY)))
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

        // Finish line and flag.
        let finishX = model.puzzle.finishX - scroll
        if finishX < t.viewWidth + 0.5 {
            var finish = Path()
            finish.move(to: screen(finishX, 0))
            finish.addLine(to: screen(finishX, t.viewHeight))
            context.stroke(finish, with: .color(Theme.success), style: StrokeStyle(lineWidth: line * 1.5, dash: [s * 0.2, s * 0.15]))
            var flag = context.resolve(Image(systemName: "flag.fill"))
            flag.shading = .color(Theme.success)
            context.draw(flag, at: screen(finishX + 0.35, 1.3))
        }

        // Platforms are ground you can stand on (a platform in a pit stands up from its floor); walls (to
        // jump) and hanging blocks (to duck under, or not to jump into) are hazards. A moving one has a
        // faint outline of how far it reaches.
        let top = t.viewHeight - t.groundDepth
        var floors = Path()
        var blocks = Path()
        var hit = Path()
        var guides = Path()
        func block(_ left: Double, from bottom: Double, to height: Double, width: Double) -> CGRect {
            let a = screen(left, height)
            return CGRect(x: a.x, y: a.y, width: CGFloat(width) * s, height: CGFloat(height - bottom) * s)
        }
        for (index, obstacle) in model.puzzle.obstacles.enumerated() {
            let left = obstacle.x - scroll
            if left > t.viewWidth { break }
            if left + obstacle.width < 0 { continue }
            let rect: CGRect
            let edge = obstacle.height(at: model.time)
            switch obstacle.kind {
            case .wall:
                rect = block(left, from: 0, to: edge, width: obstacle.width)
                if obstacle.isMoving {
                    guides.addPath(Path(roundedRect: block(left, from: 0, to: obstacle.height, width: obstacle.width),
                                        cornerRadius: s * 0.08))
                }
            case .platform:
                let inPit = pits.contains { $0.x <= obstacle.x && obstacle.x + obstacle.width <= $0.x + $0.width }
                rect = block(left, from: inPit ? -t.groundDepth - 0.1 : 0, to: edge, width: obstacle.width)
            case .high, .ceiling:
                rect = block(left, from: edge, to: top, width: obstacle.width)
                if obstacle.isMoving {
                    guides.addPath(Path(roundedRect: block(left, from: obstacle.height, to: top, width: obstacle.width),
                                        cornerRadius: s * 0.08))
                }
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
        context.stroke(guides, with: .color(Theme.mutedInk.opacity(0.5)),
                       style: StrokeStyle(lineWidth: line, dash: [s * 0.12, s * 0.1]))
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
