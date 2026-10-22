import SwiftUI

struct TargetPracticeView: View {
    let ctx: MiniGameContext
    @State private var model: TargetPracticeModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        if ctx.rules.infinite {
            _model = State(initialValue: TargetPracticeModel(endlessSeed: ctx.seed, bonuses: ctx.rules.bonuses))
        } else {
            var rng = ctx.makeRNG()
            let puzzle = TargetPracticeGenerator.generate(difficulty: ctx.difficulty, rng: &rng, bonuses: ctx.rules.bonuses)
            _model = State(initialValue: TargetPracticeModel(puzzle: puzzle))
        }
    }

    var body: some View {
        MiniGameScaffold(headline: "Hit the target") {
            VStack(spacing: 14) {
                Canvas { context, size in draw(in: &context, size: size) }
                    .aspectRatio(TargetPracticeTuning.fieldWidth / TargetPracticeTuning.fieldHeight, contentMode: .fit)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    // The field takes what it needs first; the button fills the rest.
                    .layoutPriority(1)
                HStack(spacing: 12) {
                    if model.isEndless { hitCount } else { shotsRemaining }
                    powerMeter
                }
                PressButton(
                    title: buttonTitle,
                    systemImage: buttonImage,
                    isEnabled: canTap,
                    fillsHeight: true,
                    onPress: { model.tap() }
                )
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
        .onChange(of: model.shots.count) { _, _ in
            // A new Infinite setup clears the shots; that's no shot landing.
            guard let shot = model.shots.last else { return }
            if shot.hit { Haptics.success() } else { Haptics.thud() }
            if model.bonusEarned, ctx.rules.bonuses { ctx.bonus(TargetPracticeTuning.bullseyeBonus) }
        }
        .onChange(of: model.hits) { _, hits in
            if model.isEndless { ctx.progress(hits) }
        }
    }

    private var canTap: Bool {
        model.outcome == .playing && (model.phase == .aiming || model.phase == .powering)
    }

    private var buttonTitle: String {
        switch model.phase {
        case .aiming: "Aim"
        case .powering: "Power"
        case .flying, .settling: "…"
        }
    }

    private var buttonImage: String? {
        switch model.phase {
        case .aiming: "scope"
        case .powering: "bolt.fill"
        case .flying, .settling: nil
        }
    }

    private var shotsRemaining: some View {
        HStack(spacing: 4) {
            ForEach(0..<model.puzzle.shots, id: \.self) { index in
                Image(systemName: "arrow.up.right")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(index < model.shotsRemaining ? Theme.ink : Theme.mutedInk.opacity(0.3))
            }
        }
        .accessibilityLabel("\(model.shotsRemaining) shots left")
    }

    /// Infinite: targets hit so far (there's one arrow per setup, so no arrows to count).
    private var hitCount: some View {
        Label("\(model.hits)", systemImage: "target")
            .font(.headline.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(Theme.ink)
            .contentTransition(.numericText())
            .accessibilityLabel("\(model.hits) hits")
    }

    private var powerMeter: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceStrong)
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: proxy.size.width * model.displayPower)
            }
        }
        .frame(height: 14)
        .opacity(model.phase == .powering ? 1 : 0.5)
    }

    private func report(_ outcome: TargetPracticeModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if ctx.rules.scored { ctx.score(outcome == .won ? model.quality : 0) }
        ctx.finish(outcome == .won ? .success : .failure)
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let tune = TargetPracticeTuning.self
        let s = size.width / CGFloat(tune.fieldWidth)
        let line = max(1.5, s * 0.04)
        func screen(_ p: TargetPracticePoint) -> CGPoint {
            CGPoint(x: CGFloat(p.x) * s, y: size.height - CGFloat(p.y) * s)
        }
        func screen(_ x: Double, _ y: Double) -> CGPoint { screen(TargetPracticePoint(x: x, y: y)) }

        // Ground.
        let groundDepth = 0.16 * s
        context.fill(Path(CGRect(x: 0, y: size.height - groundDepth, width: size.width, height: groundDepth)),
                     with: .color(Theme.surfaceStrong))

        // Target on a post: a tall board with the bullseye strip across its middle.
        let puzzle = model.puzzle
        var post = Path()
        post.move(to: screen(puzzle.targetX, 0))
        post.addLine(to: screen(puzzle.targetX, model.targetY))
        context.stroke(post, with: .color(Theme.mutedInk.opacity(0.5)), lineWidth: line * 1.5)
        let center = screen(puzzle.targetX, model.targetY)
        let halfWidth = CGFloat(tune.targetHalfWidth) * s
        let board = CGRect(x: center.x - halfWidth, y: center.y - CGFloat(puzzle.targetHalfHeight) * s,
                           width: halfWidth * 2, height: CGFloat(puzzle.targetHalfHeight * 2) * s)
        context.fill(Path(roundedRect: board, cornerRadius: halfWidth * 0.6), with: .color(Theme.success))
        if puzzle.bullseye {
            let stripHalf = CGFloat(puzzle.stripHalfHeight) * s
            context.fill(Path(CGRect(x: board.minX, y: center.y - stripHalf, width: board.width, height: stripHalf * 2)),
                         with: .color(Theme.warning))
        } else if ctx.rules.scored {
            // Scored: a hairline across the middle, the centre that full accuracy aims for.
            var middle = Path()
            middle.move(to: CGPoint(x: board.minX, y: center.y))
            middle.addLine(to: CGPoint(x: board.maxX, y: center.y))
            context.stroke(middle, with: .color(Theme.surface), lineWidth: line)
        }

        // Floating barrier.
        if let barrier = puzzle.barrier {
            let topLeft = screen(barrier.x, barrier.top)
            let rect = CGRect(x: topLeft.x, y: topLeft.y,
                              width: CGFloat(barrier.width) * s, height: CGFloat(barrier.top - barrier.bottom) * s)
            context.fill(Path(roundedRect: rect, cornerRadius: min(0.08 * s, rect.width / 2)), with: .color(Theme.ink))
        }

        // The shot that just landed: only its arrow, and only until the next aim starts. A miss shows red.
        if model.phase == .settling, let shot = model.shots.last {
            drawFlightArrow(along: shot.trace, in: &context, screen: screen, s: s,
                            color: shot.hit ? Theme.accent : Theme.failure)
        }

        // Arrow in flight, with its path.
        if let shot = model.current {
            drawTrace(shot.trace, in: &context, screen: screen, line: line)
            drawFlightArrow(along: shot.trace, in: &context, screen: screen, s: s, color: Theme.accent)
        }

        // Aim line, then the bow with an arrow nocked.
        let bow = screen(tune.bowX, tune.bowY)
        let angle = model.displayAngle * .pi / 180
        let readying = model.phase == .aiming || model.phase == .powering
        if readying {
            let length = CGFloat(model.phase == .powering ? 1.2 + 1.2 * model.displayPower : 1.8) * s
            var aim = Path()
            aim.move(to: bow)
            aim.addLine(to: CGPoint(x: bow.x + CGFloat(cos(angle)) * length, y: bow.y - CGFloat(sin(angle)) * length))
            context.stroke(aim, with: .color(Theme.mutedInk.opacity(0.6)),
                           style: StrokeStyle(lineWidth: line, lineCap: .round, dash: [s * 0.15, s * 0.15]))
        }
        drawBow(&context, at: bow, angle: angle, s: s, line: line, nocked: readying && model.shotsRemaining > 0)
    }

    /// The arrow's path so far, as a faint dashed guide.
    private func drawTrace(_ trace: [TargetPracticePoint], in context: inout GraphicsContext,
                           screen: (TargetPracticePoint) -> CGPoint, line: CGFloat) {
        guard trace.count > 1 else { return }
        var path = Path()
        path.move(to: screen(trace[0]))
        for point in trace.dropFirst() { path.addLine(to: screen(point)) }
        context.stroke(path, with: .color(Theme.mutedInk.opacity(0.4)),
                       style: StrokeStyle(lineWidth: line, lineCap: .round, dash: [4, 4]))
    }

    private func drawFlightArrow(along trace: [TargetPracticePoint], in context: inout GraphicsContext,
                                 screen: (TargetPracticePoint) -> CGPoint, s: CGFloat, color: Color) {
        guard let tip = trace.last else { return }
        let previous = trace.count > 1 ? trace[trace.count - 2] : TargetPracticePoint(x: tip.x - 1, y: tip.y)
        let heading = atan2(tip.y - previous.y, tip.x - previous.x)
        let length = 0.8
        let tail = TargetPracticePoint(x: tip.x - cos(heading) * length, y: tip.y - sin(heading) * length)
        drawArrow(&context, tip: screen(tip), tail: screen(tail), s: s, color: color)
    }

    /// A straight shaft with a triangular head, in whatever frame `context` is in.
    private func drawArrow(_ context: inout GraphicsContext, tip: CGPoint, tail: CGPoint, s: CGFloat, color: Color) {
        let dx = tip.x - tail.x
        let dy = tip.y - tail.y
        let length = max(CGFloat(hypot(Double(dx), Double(dy))), 0.001)
        let d = CGPoint(x: dx / length, y: dy / length)
        let n = CGPoint(x: -d.y, y: d.x)
        let headLength = 0.2 * s
        let headHalf = 0.08 * s
        let base = CGPoint(x: tip.x - d.x * headLength, y: tip.y - d.y * headLength)

        var shaft = Path()
        shaft.move(to: tail)
        shaft.addLine(to: base)
        context.stroke(shaft, with: .color(color), style: StrokeStyle(lineWidth: max(2, 0.06 * s), lineCap: .round))

        var head = Path()
        head.move(to: tip)
        head.addLine(to: CGPoint(x: base.x + n.x * headHalf, y: base.y + n.y * headHalf))
        head.addLine(to: CGPoint(x: base.x - n.x * headHalf, y: base.y - n.y * headHalf))
        head.closeSubpath()
        context.fill(head, with: .color(color))
    }

    /// A simple arc bow in its own frame (+x is the aim direction). The string is drawn back by the
    /// power meter, with an arrow nocked while aiming.
    private func drawBow(_ context: inout GraphicsContext, at bow: CGPoint, angle: Double, s: CGFloat, line: CGFloat,
                         nocked: Bool) {
        var k = context
        k.translateBy(x: bow.x, y: bow.y)
        k.rotate(by: .radians(-angle))

        let radius = 0.55 * s
        let spread = Double.pi / 2.4
        let topTip = CGPoint(x: radius * CGFloat(cos(spread)), y: -radius * CGFloat(sin(spread)))
        let bottomTip = CGPoint(x: topTip.x, y: -topTip.y)
        let pull = CGFloat(model.phase == .powering ? model.displayPower : 0)
        let nock = CGPoint(x: topTip.x - 0.38 * s * pull, y: 0)

        var string = Path()
        string.move(to: topTip)
        string.addLine(to: nock)
        string.addLine(to: bottomTip)
        k.stroke(string, with: .color(Theme.mutedInk.opacity(0.6)), lineWidth: line)

        if nocked {
            drawArrow(&k, tip: CGPoint(x: nock.x + 0.8 * s, y: 0), tail: nock, s: s, color: Theme.accent)
        }

        var limbs = Path()
        limbs.addArc(center: .zero, radius: radius, startAngle: .radians(-spread), endAngle: .radians(spread),
                     clockwise: false)
        k.stroke(limbs, with: .color(Theme.accent), style: StrokeStyle(lineWidth: max(3, 0.09 * s), lineCap: .round))
    }
}
