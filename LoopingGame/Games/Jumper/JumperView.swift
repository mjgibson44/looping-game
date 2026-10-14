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
                    .background(RoundedRectangle(cornerRadius: Theme.cornerRadius).fill(Theme.surface))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    PressButton(
                        title: "Duck",
                        systemImage: "arrow.down",
                        tint: Theme.warning,
                        isEnabled: model.outcome == .playing,
                        onPress: { model.setDuck(true) },
                        onRelease: { model.setDuck(false) }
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
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private var progressBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surface)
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
        let t = JumperTuning.self
        let s = size.width / t.viewWidth
        let groundY = size.height - t.groundDepth * s
        func screen(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: x * s, y: groundY - y * s)
        }
        let scroll = model.scroll

        // Ground and moving ticks for a sense of speed.
        context.fill(
            Path(CGRect(x: 0, y: groundY, width: size.width, height: size.height - groundY)),
            with: .color(Theme.surfaceStrong)
        )
        var ticks = Path()
        let phase = scroll.truncatingRemainder(dividingBy: 1)
        var x = -phase
        while x < t.viewWidth + 1 {
            ticks.move(to: screen(x, -0.2))
            ticks.addLine(to: screen(x + 0.3, -0.2))
            x += 1
        }
        context.stroke(ticks, with: .color(Theme.mutedInk.opacity(0.4)), lineWidth: 2)

        // Finish line.
        let finishX = model.puzzle.finishX - scroll
        if finishX < t.viewWidth + 0.5 {
            var line = Path()
            line.move(to: screen(finishX, 0))
            line.addLine(to: screen(finishX, t.viewHeight))
            context.stroke(line, with: .color(Theme.success), style: StrokeStyle(lineWidth: 3, dash: [6, 5]))
            let flag = context.resolve(Image(systemName: "flag.checkered"))
            context.draw(flag, at: screen(finishX + 0.35, 1.3))
        }

        // Obstacles.
        let top = t.viewHeight - t.groundDepth
        for (index, obstacle) in model.puzzle.obstacles.enumerated() {
            let left = obstacle.x - scroll
            if left > t.viewWidth { break }
            if left + obstacle.width < 0 { continue }
            let isHit = model.hitObstacleIndex == index
            let rect: CGRect
            switch obstacle.kind {
            case .low:
                let a = screen(left, t.lowHeight)
                rect = CGRect(x: a.x, y: a.y, width: obstacle.width * s, height: t.lowHeight * s)
            case .high:
                let a = screen(left, top)
                rect = CGRect(x: a.x, y: a.y, width: obstacle.width * s, height: (top - t.highBottom) * s)
            }
            context.fill(
                Path(roundedRect: rect, cornerRadius: 4),
                with: .color(isHit ? Theme.failure : Theme.ink.opacity(0.75))
            )
        }

        // Player.
        let height = model.playerVisualHeight
        let bottom = model.playerBottom
        let origin = screen(t.playerX - t.playerWidth / 2, bottom + height)
        let playerRect = CGRect(x: origin.x, y: origin.y, width: t.playerWidth * s, height: height * s)
        let color: Color = model.outcome == .lost ? Theme.failure : Theme.accent
        context.fill(Path(roundedRect: playerRect, cornerRadius: 6), with: .color(color))
        // Eye, so the player reads as facing right.
        let eye = CGRect(x: playerRect.maxX - 0.22 * s, y: playerRect.minY + 0.12 * s, width: 0.1 * s, height: 0.1 * s)
        context.fill(Path(ellipseIn: eye), with: .color(.white))
    }
}
