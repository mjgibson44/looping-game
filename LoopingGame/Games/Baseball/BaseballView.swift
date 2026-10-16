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
        MiniGameScaffold(headline: "Hit it fair") {
            VStack(spacing: 14) {
                strikes
                Canvas { context, size in draw(in: &context, size: size) }
                    .aspectRatio(BaseballFrame.aspect, contentMode: .fit)
                    .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.surface))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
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
        .onChange(of: model.contactTiming != nil) { _, contact in if contact { Haptics.thud() } }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private var strikes: some View {
        HStack(spacing: 6) {
            Text("Strikes")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
            ForEach(0..<model.puzzle.strikesAllowed, id: \.self) { index in
                Circle()
                    .fill(index < model.strikes ? Theme.failure : Theme.surfaceStrong)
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
        let frame = BaseballFrame(size: size)
        let unit = frame.scale
        let home = frame.point(0.5, BaseballPuzzle.plateY)
        let hairline = max(1.5, unit * 0.006)

        // Fair territory: a wedge between the foul lines out to the fence.
        let fence = BaseballFrame.fenceRadius * unit
        var fair = Path()
        fair.move(to: home)
        let angles = stride(from: -135.0, through: -45.0, by: 3).map { $0 * .pi / 180 }
        for angle in angles {
            fair.addLine(to: CGPoint(x: home.x + cos(angle) * fence, y: home.y + sin(angle) * fence))
        }
        fair.closeSubpath()
        context.fill(fair, with: .color(Theme.success.opacity(0.12)))
        context.stroke(fair, with: .color(Theme.mutedInk.opacity(0.5)), lineWidth: hairline)

        // Base paths and bases.
        let d = BaseballFrame.baseDistance
        let plateY = BaseballPuzzle.plateY
        let bases = [(0.5 + d, plateY - d), (0.5, plateY - 2 * d), (0.5 - d, plateY - d)]
        var paths = Path()
        paths.move(to: home)
        for base in bases { paths.addLine(to: frame.point(base.0, base.1)) }
        paths.closeSubpath()
        context.stroke(paths, with: .color(Theme.mutedInk.opacity(0.35)), lineWidth: hairline)
        let baseSize = unit * 0.045
        for base in bases {
            let c = frame.point(base.0, base.1)
            var square = Path(CGRect(x: -baseSize / 2, y: -baseSize / 2, width: baseSize, height: baseSize))
            square = square.applying(CGAffineTransform(rotationAngle: .pi / 4).concatenating(.init(translationX: c.x, y: c.y)))
            context.fill(square, with: .color(Theme.mutedInk.opacity(0.6)))
        }
        var plate = Path()
        let p = unit * 0.03
        plate.move(to: CGPoint(x: home.x - p, y: home.y - p * 0.6))
        plate.addLine(to: CGPoint(x: home.x + p, y: home.y - p * 0.6))
        plate.addLine(to: CGPoint(x: home.x + p, y: home.y + p * 0.2))
        plate.addLine(to: CGPoint(x: home.x, y: home.y + p))
        plate.addLine(to: CGPoint(x: home.x - p, y: home.y + p * 0.2))
        plate.closeSubpath()
        context.fill(plate, with: .color(Theme.mutedInk.opacity(0.6)))

        // Pitcher and catcher.
        let release = BaseballPuzzle.releasePoint
        context.fill(frame.circle(release.x, release.y - 0.035, unit * 0.032), with: .color(Theme.mutedInk))
        context.fill(frame.circle(0.5, 0.97, unit * 0.032), with: .color(Theme.mutedInk.opacity(0.5)))

        // Batter and bat.
        let pivot = BaseballModel.batPivot
        context.fill(frame.circle(pivot.x - 0.07, pivot.y + 0.03, unit * 0.035), with: .color(Theme.accent))
        let hands = frame.point(pivot.x, pivot.y)
        let angle = model.batAngle
        let tip = CGPoint(x: hands.x + cos(angle) * BaseballModel.batLength * unit,
                          y: hands.y + sin(angle) * BaseballModel.batLength * unit)
        var bat = Path()
        bat.move(to: hands)
        bat.addLine(to: tip)
        context.stroke(bat, with: .color(Theme.accent), style: StrokeStyle(lineWidth: unit * 0.022, lineCap: .round))

        // Ball: held by the pitcher during the windup, then pitched, then batted.
        let ballRadius = unit * 0.018
        if let ball = model.battedBall ?? model.pitchedBall {
            context.fill(frame.circle(ball.x, ball.y, ballRadius), with: .color(Theme.ink))
        } else if model.isWindingUp {
            context.fill(frame.circle(release.x + 0.04, release.y - 0.02, ballRadius), with: .color(Theme.ink))
        }

        // Result word.
        let word: (String, Color)? = switch model.result {
        case .hit: ("Hit!", Theme.success)
        case .foul: ("Foul", Theme.failure)
        case .strike: ("Strike", Theme.failure)
        case nil: nil
        }
        if let (text, color) = word {
            let label = Text(text).font(.system(size: unit * 0.09, weight: .heavy, design: .rounded)).foregroundStyle(color)
            context.draw(label, at: frame.point(0.5, -0.3))
        }
    }
}

/// Maps field units (x 0...1 across, y 0...1 from the pitcher to the plate) onto the canvas,
/// zoomed out to show the whole infield and the fence.
private struct BaseballFrame {
    /// Canvas width over height.
    static let aspect = 0.75
    /// Field units shown from top to bottom.
    static let visibleTop = -0.46
    static let visibleBottom = 1.14
    static let fenceRadius = 1.3
    static let baseDistance = 0.5

    let size: CGSize
    var scale: CGFloat { size.height / CGFloat(Self.visibleBottom - Self.visibleTop) }

    func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: size.width / 2 + CGFloat(x - 0.5) * scale, y: CGFloat(y - Self.visibleTop) * scale)
    }

    func circle(_ x: Double, _ y: Double, _ r: CGFloat) -> Path {
        let c = point(x, y)
        return Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }
}
