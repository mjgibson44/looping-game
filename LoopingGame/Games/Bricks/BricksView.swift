import SwiftUI

struct BricksView: View {
    let ctx: MiniGameContext
    @State private var model: BricksModel
    @State private var reported = false
    @State private var bonusReported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = BricksGenerator.generate(difficulty: ctx.difficulty, rng: &rng, bonuses: ctx.rules.bonuses)
        _model = State(initialValue: BricksModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Keep the ball alive") {
            VStack(spacing: 12) {
                VStack(spacing: 12) {
                    progressBar
                    Canvas { context, size in draw(in: &context, size: size) }
                        .aspectRatio(BricksTuning.width / BricksTuning.height, contentMode: .fit)
                        .background(Theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                }
                .miniGamePlayArea()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                SteerSlider(value: model.targetFraction) { model.steer(toFraction: $0) }
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.brokenCount) { _, _ in Sound.play(.pop) }
        .onChange(of: model.paddleHits) { _, _ in Sound.play(.tick) }
        .onChange(of: model.bonusEarned) { _, earned in
            guard earned, !bonusReported else { return }
            bonusReported = true
            ctx.bonus(TimeInterval(BricksTuning.bonusSeconds))
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// Fills up as the survival time runs; full means the round is won.
    private var progressBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceStrong)
                Capsule()
                    .fill(Theme.success)
                    .frame(width: proxy.size.width * (model.bricksLeft == 0 ? 1 : model.progress))
            }
        }
        .frame(height: 6)
    }

    private func report(_ outcome: BricksModel.Outcome) {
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

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let t = BricksTuning.self
        let s = size.width / CGFloat(t.width)
        func rect(_ r: BricksRect) -> CGRect {
            CGRect(x: CGFloat(r.minX) * s, y: CGFloat(r.minY) * s, width: CGFloat(r.width) * s, height: CGFloat(r.height) * s)
        }

        // Bricks: neutral blocks to clear, plus one bonus brick.
        var bricks = Path()
        let puzzle = model.puzzle
        for (index, brick) in puzzle.bricks.enumerated() where model.alive[index] && index != puzzle.bonusIndex {
            bricks.addPath(Path(roundedRect: rect(brick), cornerRadius: s * 0.1))
        }
        context.fill(bricks, with: .color(Theme.ink.opacity(0.7)))
        if let bonus = puzzle.bonusIndex, model.alive[bonus] {
            let box = rect(puzzle.bricks[bonus])
            context.fill(Path(roundedRect: box, cornerRadius: s * 0.1), with: .color(Theme.warning))
            let label = Text("+\(t.bonusSeconds)")
                .font(.system(size: box.height * 0.62, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.background)
            context.draw(label, at: CGPoint(x: box.midX, y: box.midY))
        }

        // Paddle and ball: what you control. The ball turns red once it's past the paddle.
        let paddleWidth = CGFloat(puzzle.paddleWidth) * s
        let paddle = CGRect(x: CGFloat(model.paddleX) * s - paddleWidth / 2, y: CGFloat(t.paddleY) * s,
                            width: paddleWidth, height: CGFloat(t.paddleHeight) * s)
        context.fill(Path(roundedRect: paddle, cornerRadius: paddle.height / 2), with: .color(Theme.accent))

        let r = CGFloat(t.ballRadius) * s
        let ball = CGPoint(x: CGFloat(model.ball.x) * s, y: CGFloat(model.ball.y) * s)
        let ballColor = model.missed ? Theme.failure : Theme.accent
        context.fill(Path(ellipseIn: CGRect(x: ball.x - r, y: ball.y - r, width: r * 2, height: r * 2)), with: .color(ballColor))
    }
}
