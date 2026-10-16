import SwiftUI

struct BaseballView: View {
    let ctx: MiniGameContext
    @State private var model: BaseballModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = BaseballGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: BaseballModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Hit \(model.puzzle.hitsNeeded) pitches") {
            VStack(spacing: 14) {
                scoreboard
                Canvas { context, size in draw(in: &context, size: size) }
                    .aspectRatio(0.8, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                PressButton(
                    title: "Swing",
                    systemImage: "figure.baseball",
                    isEnabled: model.canSwing,
                    onPress: { model.swing() }
                )
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.hits) { _, _ in Haptics.thud() }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private var scoreboard: some View {
        HStack {
            pips(label: "Hits", filled: model.hits, total: model.puzzle.hitsNeeded, color: Theme.success)
            Spacer()
            pips(label: "Strikes", filled: model.strikes, total: model.puzzle.strikesAllowed, color: Theme.failure)
        }
    }

    private func pips(label: String, filled: Int, total: Int, color: Color) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
            ForEach(0..<total, id: \.self) { index in
                Circle()
                    .fill(index < filled ? color : Theme.surfaceStrong)
                    .frame(width: 12, height: 12)
            }
        }
    }

    private func report(_ outcome: BaseballModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        ctx.finish(outcome == .won ? .success : .failure)
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        // Field units are 0...1 in both axes, stretched to the canvas (it is nearly square).
        func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * size.width, y: y * size.height) }
        func circle(_ x: Double, _ y: Double, _ r: CGFloat) -> Path {
            let c = point(x, y)
            return Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }
        let unit = min(size.width, size.height)

        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.success.opacity(0.22)))

        // Infield dirt: a diamond with home plate at the bottom corner.
        var dirt = Path()
        dirt.move(to: point(0.5, 0.97))
        dirt.addLine(to: point(0.97, 0.5))
        dirt.addLine(to: point(0.5, 0.03))
        dirt.addLine(to: point(0.03, 0.5))
        dirt.closeSubpath()
        context.fill(dirt, with: .color(Theme.warning.opacity(0.25)))

        // Mound and rubber.
        let release = BaseballPuzzle.releasePoint
        context.fill(circle(release.x, release.y, unit * 0.07), with: .color(Theme.warning.opacity(0.35)))
        let rubber = CGRect(x: point(release.x, release.y).x - unit * 0.035, y: point(release.x, release.y).y - unit * 0.008,
                            width: unit * 0.07, height: unit * 0.016)
        context.fill(Path(rubber), with: .color(.white))

        // Batter's boxes and the plate.
        for side in [-1.0, 1.0] {
            let rect = CGRect(x: point(0.5 + side * 0.1, 0).x - unit * 0.06, y: point(0, BaseballPuzzle.plateY).y - unit * 0.1,
                              width: unit * 0.12, height: unit * 0.2)
            context.stroke(Path(rect), with: .color(.white.opacity(0.8)), lineWidth: 2)
        }
        let plate = point(0.5, BaseballPuzzle.plateY)
        let w = unit * 0.045
        var home = Path()
        home.move(to: CGPoint(x: plate.x - w, y: plate.y - w))
        home.addLine(to: CGPoint(x: plate.x + w, y: plate.y - w))
        home.addLine(to: CGPoint(x: plate.x + w, y: plate.y))
        home.addLine(to: CGPoint(x: plate.x, y: plate.y + w))
        home.addLine(to: CGPoint(x: plate.x - w, y: plate.y))
        home.closeSubpath()
        context.fill(home, with: .color(.white))

        // Pitcher: leans back during the windup.
        let lean = model.isWindingUp ? sin(min(model.pitchTime / model.pitch.windup, 1) * Double.pi) * 0.025 : 0
        context.fill(circle(release.x, release.y - 0.045 - lean, unit * 0.035), with: .color(Theme.accent))

        // Batter and bat.
        let pivot = BaseballModel.batPivot
        context.fill(circle(pivot.x - 0.06, pivot.y + 0.02, unit * 0.045), with: .color(Theme.accent))
        let angle = model.batAngle
        let tip = point(pivot.x + cos(angle) * BaseballModel.batLength, pivot.y + sin(angle) * BaseballModel.batLength)
        var bat = Path()
        bat.move(to: point(pivot.x, pivot.y))
        bat.addLine(to: tip)
        context.stroke(bat, with: .color(Theme.ink.opacity(0.75)), style: StrokeStyle(lineWidth: unit * 0.022, lineCap: .round))

        // Ball.
        let ballRadius = unit * 0.022
        if let ball = model.pitchedBall ?? model.battedBall {
            let shadow = circle(ball.x + 0.008, ball.y + 0.01, ballRadius)
            context.fill(shadow, with: .color(.black.opacity(0.15)))
            let shape = circle(ball.x, ball.y, ballRadius)
            context.fill(shape, with: .color(.white))
            context.stroke(shape, with: .color(Theme.failure.opacity(0.7)), lineWidth: 1.5)
        }

        // A word on how the pitch went.
        if let result = model.result {
            let word: String
            let color: Color
            switch result {
            case .hit(let timing): word = abs(timing) < 0.3 ? "Crushed it!" : "Hit!"; color = Theme.success
            case .strike: word = "Strike \(model.strikes)"; color = Theme.failure
            }
            let text = Text(word).font(.system(size: unit * 0.08, weight: .heavy, design: .rounded)).foregroundStyle(color)
            context.draw(text, at: point(0.5, 0.5))
        }
    }
}
