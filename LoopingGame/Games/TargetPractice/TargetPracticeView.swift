import SwiftUI

struct TargetPracticeView: View {
    let ctx: MiniGameContext
    @State private var model: TargetPracticeModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = TargetPracticeGenerator.generate(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: TargetPracticeModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Hit the target") {
            VStack(spacing: 14) {
                Canvas { context, size in draw(in: &context, size: size) }
                    .aspectRatio(TargetPracticeTuning.fieldWidth / TargetPracticeTuning.fieldHeight, contentMode: .fit)
                    .background(RoundedRectangle(cornerRadius: Theme.cornerRadius).fill(Theme.surface))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
                HStack(spacing: 12) {
                    shotsRemaining
                    powerMeter
                }
                Spacer(minLength: 0)
                PressButton(
                    title: buttonTitle,
                    systemImage: buttonImage,
                    isEnabled: canTap,
                    onPress: { model.tap() }
                )
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
        .onChange(of: model.shots.count) { _, _ in
            if model.shots.last?.hit == true { Haptics.success() } else { Haptics.thud() }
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
            ForEach(0..<TargetPracticeTuning.shots, id: \.self) { index in
                Image(systemName: "arrow.up.right")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(index < model.shotsRemaining ? Theme.ink : Theme.mutedInk.opacity(0.3))
            }
        }
        .accessibilityLabel("\(model.shotsRemaining) shots left")
    }

    private var powerMeter: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceStrong)
                Capsule()
                    .fill(Theme.warning)
                    .frame(width: proxy.size.width * model.displayPower)
            }
        }
        .frame(height: 14)
        .opacity(model.phase == .powering ? 1 : 0.5)
    }

    private func report(_ outcome: TargetPracticeModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        ctx.finish(outcome == .won ? .success : .failure)
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let tune = TargetPracticeTuning.self
        let s = size.width / tune.fieldWidth
        func screen(_ p: TargetPracticePoint) -> CGPoint {
            CGPoint(x: p.x * s, y: size.height - p.y * s)
        }
        func screen(_ x: Double, _ y: Double) -> CGPoint { screen(TargetPracticePoint(x: x, y: y)) }

        // Ground.
        let groundTop = screen(0, 0).y
        context.fill(Path(CGRect(x: 0, y: groundTop - 3, width: size.width, height: 3)), with: .color(Theme.surfaceStrong))

        // Target on a post.
        let puzzle = model.puzzle
        var post = Path()
        post.move(to: screen(puzzle.targetX, 0))
        post.addLine(to: screen(puzzle.targetX, puzzle.targetY))
        context.stroke(post, with: .color(Theme.mutedInk.opacity(0.5)), lineWidth: 3)
        let center = screen(puzzle.targetX, puzzle.targetY)
        let rings: [(Double, Color)] = [(1, Theme.failure), (0.68, .white), (0.36, Theme.failure)]
        for (fraction, color) in rings {
            let r = puzzle.targetRadius * fraction * s
            context.fill(Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)),
                         with: .color(color))
        }

        // Earlier shots: faded traces with a landing marker or the stuck arrow.
        for shot in model.shots {
            drawTrace(shot.trace, in: &context, screen: screen, opacity: shot.hit ? 0.5 : 0.25)
            if shot.hit {
                drawArrow(along: shot.trace, in: &context, screen: screen, color: Theme.ink)
            } else if let last = shot.trace.last {
                let p = screen(last.x, max(0, last.y))
                var cross = Path()
                cross.move(to: CGPoint(x: p.x - 5, y: p.y - 5))
                cross.addLine(to: CGPoint(x: p.x + 5, y: p.y + 5))
                cross.move(to: CGPoint(x: p.x - 5, y: p.y + 5))
                cross.addLine(to: CGPoint(x: p.x + 5, y: p.y - 5))
                context.stroke(cross, with: .color(Theme.mutedInk.opacity(0.6)), lineWidth: 2)
            }
        }

        // Arrow in flight.
        if let shot = model.current {
            drawTrace(shot.trace, in: &context, screen: screen, opacity: 0.6)
            drawArrow(along: shot.trace, in: &context, screen: screen, color: Theme.ink)
        }

        // Bow and aim line.
        let bow = screen(tune.bowX, tune.bowY)
        let angle = model.displayAngle * .pi / 180
        if model.phase == .aiming || model.phase == .powering {
            let length = (model.phase == .powering ? 1.2 + 1.2 * model.displayPower : 1.8) * s
            var aim = Path()
            aim.move(to: bow)
            aim.addLine(to: CGPoint(x: bow.x + cos(angle) * length, y: bow.y - sin(angle) * length))
            context.stroke(aim, with: .color(model.phase == .powering ? Theme.warning : Theme.accent),
                           style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [6, 6]))
        }
        var bowPath = Path()
        bowPath.addArc(center: bow, radius: 0.55 * s,
                       startAngle: .radians(-angle - .pi / 2.4), endAngle: .radians(-angle + .pi / 2.4),
                       clockwise: false)
        context.stroke(bowPath, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 4, lineCap: .round))
        context.fill(Path(ellipseIn: CGRect(x: bow.x - 4, y: bow.y - 4, width: 8, height: 8)), with: .color(Theme.accent))
    }

    private func drawTrace(_ trace: [TargetPracticePoint], in context: inout GraphicsContext,
                           screen: (TargetPracticePoint) -> CGPoint, opacity: Double) {
        guard trace.count > 1 else { return }
        var path = Path()
        path.move(to: screen(trace[0]))
        for point in trace.dropFirst() { path.addLine(to: screen(point)) }
        context.stroke(path, with: .color(Theme.ink.opacity(opacity)), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
    }

    private func drawArrow(along trace: [TargetPracticePoint], in context: inout GraphicsContext,
                           screen: (TargetPracticePoint) -> CGPoint, color: Color) {
        guard let tip = trace.last else { return }
        let previous = trace.count > 1 ? trace[trace.count - 2] : TargetPracticePoint(x: tip.x - 1, y: tip.y)
        let heading = atan2(tip.y - previous.y, tip.x - previous.x)
        let length = 0.8
        let tail = TargetPracticePoint(x: tip.x - cos(heading) * length, y: tip.y - sin(heading) * length)
        var shaft = Path()
        shaft.move(to: screen(tail))
        shaft.addLine(to: screen(tip))
        context.stroke(shaft, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        let head = 0.22
        var headPath = Path()
        headPath.move(to: screen(tip))
        headPath.addLine(to: screen(TargetPracticePoint(x: tip.x - cos(heading - 0.5) * head, y: tip.y - sin(heading - 0.5) * head)))
        headPath.addLine(to: screen(TargetPracticePoint(x: tip.x - cos(heading + 0.5) * head, y: tip.y - sin(heading + 0.5) * head)))
        headPath.closeSubpath()
        context.fill(headPath, with: .color(color))
    }
}
