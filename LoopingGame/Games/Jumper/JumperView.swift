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

        // Ground, with a dashed guide that scrolls to show the speed.
        context.fill(Path(CGRect(x: 0, y: groundY, width: size.width, height: size.height - groundY)),
                     with: .color(Theme.surfaceStrong))
        var ticks = Path()
        var x = -scroll.truncatingRemainder(dividingBy: 1)
        while x < t.viewWidth + 1 {
            ticks.move(to: screen(x, -t.groundDepth / 2))
            ticks.addLine(to: screen(x + 0.4, -t.groundDepth / 2))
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

        // Obstacles: blocks on the ground to jump, blocks from the top to duck under.
        let top = t.viewHeight - t.groundDepth
        var blocks = Path()
        var hit = Path()
        for (index, obstacle) in model.puzzle.obstacles.enumerated() {
            let left = obstacle.x - scroll
            if left > t.viewWidth { break }
            if left + obstacle.width < 0 { continue }
            let rect: CGRect
            switch obstacle.kind {
            case .low:
                let a = screen(left, t.lowHeight)
                rect = CGRect(x: a.x, y: a.y, width: CGFloat(obstacle.width) * s, height: CGFloat(t.lowHeight) * s)
            case .high:
                let a = screen(left, top)
                rect = CGRect(x: a.x, y: a.y, width: CGFloat(obstacle.width) * s,
                              height: CGFloat(top - t.highBottom) * s)
            }
            let shape = Path(roundedRect: rect, cornerRadius: s * 0.08)
            if model.hitObstacleIndex == index { hit.addPath(shape) } else { blocks.addPath(shape) }
        }
        context.fill(blocks, with: .color(Theme.ink))
        context.fill(hit, with: .color(Theme.failure))

        // Player: a rounded square with an eye dot so it reads as facing right.
        let height = model.playerVisualHeight
        let origin = screen(t.playerX - t.playerWidth / 2, model.playerBottom + height)
        let player = CGRect(x: origin.x, y: origin.y, width: CGFloat(t.playerWidth) * s, height: CGFloat(height) * s)
        let color: Color = model.outcome == .lost ? Theme.failure : Theme.accent
        context.fill(Path(roundedRect: player, cornerRadius: s * 0.14), with: .color(color))
        let eye = 0.1 * s
        context.fill(Path(ellipseIn: CGRect(x: player.maxX - 0.22 * s, y: player.minY + 0.14 * s, width: eye, height: eye)),
                     with: .color(Theme.background))
    }
}
