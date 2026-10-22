import SwiftUI

struct BaseballView: View {
    let ctx: MiniGameContext
    @State private var model: BaseballModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        if ctx.rules.infinite {
            _model = State(initialValue: BaseballModel(infiniteSeed: ctx.seed))
        } else {
            var rng = ctx.makeRNG()
            let puzzle = BaseballGenerator.make(difficulty: ctx.difficulty, rng: &rng)
            _model = State(initialValue: BaseballModel(puzzle: puzzle, scored: ctx.rules.scored))
        }
    }

    /// The down-the-middle bonus cone is offered.
    private var bonuses: Bool { ctx.rules.bonuses }

    var body: some View {
        MiniGameScaffold(headline: "Hit it fair") {
            VStack(spacing: 14) {
                count
                Canvas { context, size in draw(in: &context, size: size) }
                    .aspectRatio(BaseballFrame.aspect, contentMode: .fit)
                    .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.surface))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    .frame(maxWidth: .infinity)
                    // The field takes what it needs first; the button fills the rest.
                    .layoutPriority(1)
                PressButton(
                    title: "Swing",
                    systemImage: "figure.baseball",
                    isEnabled: model.canSwing,
                    fillsHeight: true,
                    onPress: { model.swing() }
                )
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.contactTiming != nil) { _, contact in
            guard contact else { return }
            Haptics.thud()
            if bonuses, model.hitDownTheMiddle { ctx.bonus(BaseballModel.middleBonus) }
        }
        .onChange(of: model.points) { _, points in
            if ctx.rules.infinite { ctx.progress(points) }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// The strike count, the pitches in a scored at-bat, or in Infinite (where one strike is out)
    /// the running hit count.
    @ViewBuilder private var count: some View {
        if model.scored {
            pitches
        } else if model.infinite {
            HStack(spacing: 6) {
                Text("Points")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.mutedInk)
                Text("\(model.points)")
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
            }
        } else {
            strikes
        }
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

    /// Scored: one pip per pitch, filled once it's thrown (green for a fair hit, red otherwise).
    private var pitches: some View {
        HStack(spacing: 6) {
            Text("Pitches")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
            ForEach(0..<BaseballModel.scoredPitches, id: \.self) { index in
                Circle()
                    .fill(pipColor(index))
                    .frame(width: 12, height: 12)
            }
        }
    }

    private func pipColor(_ index: Int) -> Color {
        guard index < model.results.count else { return Theme.surfaceStrong }
        if case .hit = model.results[index] { return Theme.success }
        return Theme.failure
    }

    private func report(_ outcome: BaseballModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if ctx.rules.scored { ctx.score(outcome == .won ? model.quality : 0) }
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

        // Scored and Infinite: a dashed guide straight up the middle, where perfect contact sends the
        // ball and scores the most.
        if model.scored || model.infinite {
            var guide = Path()
            guide.move(to: home)
            guide.addLine(to: CGPoint(x: home.x, y: home.y - fence))
            context.stroke(guide, with: .color(Theme.mutedInk.opacity(0.45)),
                           style: StrokeStyle(lineWidth: hairline, dash: [unit * 0.03, unit * 0.03]))
        }

        // Down the middle: a faint bonus cone straight up centre field, with its "+N" by the fence.
        if bonuses {
            let cone = BaseballModel.middleConeAngle
            var middle = Path()
            middle.move(to: home)
            for angle in [-Double.pi / 2 - cone, -Double.pi / 2 + cone] {
                middle.addLine(to: CGPoint(x: home.x + cos(angle) * fence, y: home.y + sin(angle) * fence))
            }
            middle.closeSubpath()
            context.fill(middle, with: .color(Theme.warning.opacity(0.18)))
            if model.result == nil {
                let bonus = Text("+\(Int(BaseballModel.middleBonus))")
                    .font(.system(size: unit * 0.06, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.warning)
                context.draw(bonus, at: CGPoint(x: home.x, y: home.y - fence * 0.88))
            }
        }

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

        // Batter, seen from above facing the plate: shoulders, a helmeted head and both arms out to
        // the hands, which hold the bat at the pivot.
        let pivot = BaseballModel.batPivot
        let body = frame.point(pivot.x - 0.095, pivot.y + 0.01)
        let shoulderSpan = unit * 0.075
        var feet = Path()
        for side in [CGFloat(-1), 1] {
            feet.addEllipse(in: CGRect(x: body.x - unit * 0.005, y: body.y + side * unit * 0.06 - unit * 0.016,
                                       width: unit * 0.045, height: unit * 0.032))
        }
        context.fill(feet, with: .color(Theme.ink.opacity(0.6)))
        let shoulders = CGRect(x: body.x - unit * 0.032, y: body.y - shoulderSpan, width: unit * 0.064, height: shoulderSpan * 2)
        context.fill(Path(roundedRect: shoulders, cornerRadius: unit * 0.032), with: .color(Theme.accent.opacity(0.55)))
        let hands = frame.point(pivot.x, pivot.y)
        var arms = Path()
        for side in [CGFloat(-1), 1] {
            arms.move(to: CGPoint(x: body.x + unit * 0.01, y: body.y + side * shoulderSpan * 0.8))
            arms.addLine(to: hands)
        }
        context.stroke(arms, with: .color(Theme.accent), style: StrokeStyle(lineWidth: unit * 0.016, lineCap: .round))
        // Helmet, with its brim pointing at the pitcher.
        let headRadius = unit * 0.036
        let brim = CGRect(x: body.x - unit * 0.012, y: body.y - headRadius - unit * 0.022, width: unit * 0.024, height: unit * 0.03)
        context.fill(Path(roundedRect: brim, cornerRadius: unit * 0.012), with: .color(Theme.accent))
        context.fill(Path(ellipseIn: CGRect(x: body.x - headRadius, y: body.y - headRadius,
                                            width: headRadius * 2, height: headRadius * 2)), with: .color(Theme.accent))

        // Bat: a thin handle swelling to a rounded barrel.
        let angle = model.batAngle
        let along = CGPoint(x: cos(angle), y: sin(angle))
        let across = CGPoint(x: -along.y, y: along.x)
        let length = BaseballModel.batLength * unit
        func batPoint(_ t: CGFloat, _ halfWidth: CGFloat) -> CGPoint {
            CGPoint(x: hands.x + along.x * length * t + across.x * halfWidth * unit,
                    y: hands.y + along.y * length * t + across.y * halfWidth * unit)
        }
        let profile: [(CGFloat, CGFloat)] = [(-0.04, 0.007), (0.0, 0.005), (0.45, 0.006), (0.75, 0.011), (0.95, 0.013)]
        var bat = Path()
        bat.move(to: batPoint(profile[0].0, profile[0].1))
        for (t, w) in profile.dropFirst() { bat.addLine(to: batPoint(t, w)) }
        for (t, w) in profile.reversed() { bat.addLine(to: batPoint(t, -w)) }
        bat.closeSubpath()
        let barrelEnd = batPoint(0.95, 0)
        let capRadius = 0.013 * unit
        bat.addEllipse(in: CGRect(x: barrelEnd.x - capRadius, y: barrelEnd.y - capRadius, width: capRadius * 2, height: capRadius * 2))
        context.fill(bat, with: .color(Color.brown))

        // Ball: held by the pitcher during the windup, then pitched, then batted.
        let ballRadius = unit * 0.018
        if let ball = model.battedBall ?? model.pitchedBall {
            context.fill(frame.circle(ball.x, ball.y, ballRadius), with: .color(Theme.ink))
        } else if model.isWindingUp {
            context.fill(frame.circle(release.x + 0.04, release.y - 0.02, ballRadius), with: .color(Theme.ink))
        }

        // Result word.
        let word: (String, Color)? = switch model.result {
        case .hit where model.infinite: ("Hit! +\(model.lastPoints)", Theme.success)
        case .hit: bonuses && model.hitDownTheMiddle ? ("Down the middle!", Theme.success) : ("Hit!", Theme.success)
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
