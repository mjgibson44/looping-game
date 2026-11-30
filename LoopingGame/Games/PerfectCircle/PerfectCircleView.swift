import SwiftUI

struct PerfectCircleView: View {
    let ctx: MiniGameContext
    @State private var model: PerfectCircleModel
    @State private var reported = false
    /// A finger is down and its stroke has been handed to the model.
    @State private var touching = false
    @Environment(\.gameLoopPaused) private var isPaused

    /// A perfect circle's bonus, in seconds.
    private static let perfectSeconds: TimeInterval = 2

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: PerfectCircleModel(puzzle: PerfectCircleGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var headline: String {
        switch model.verdict {
        case nil: return "Draw a perfect circle"
        case .round: return model.isPerfect ? "Perfect!" : "Round enough"
        case .notRound: return "Not round enough"
        case .tooSmall: return "Too small"
        case .notClosed: return "Go all the way round"
        }
    }

    var body: some View {
        MiniGameScaffold(headline: headline) {
            VStack(spacing: 12) {
                Spacer(minLength: 0)
                board
                    .aspectRatio(1, contentMode: .fit)
                    .miniGamePlayArea()
                    .layoutPriority(1)
                score
                    .frame(height: 76)
                Spacer(minLength: 0)
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.phase) { _, phase in
            guard phase == .done else { return }
            if model.isPerfect, ctx.rules.bonuses { ctx.bonus(Self.perfectSeconds) }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    // MARK: - Board

    private var board: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            Canvas { context, _ in draw(in: &context, side: side) }
                .frame(width: side, height: side)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let point = CGPoint(x: value.location.x / side, y: value.location.y / side)
                            if touching {
                                model.move(to: point)
                            } else if !isPaused, model.phase == .waiting {
                                touching = true
                                model.begin(at: point)
                            }
                        }
                        .onEnded { _ in
                            guard touching else { return }
                            touching = false
                            model.lift()
                        }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityLabel("Drawing board")
    }

    private func draw(in context: inout GraphicsContext, side: CGFloat) {
        func scaled(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * side, y: p.y * side) }
        let hairline = max(1.5, side * 0.004)

        // The true circle, once the stroke is judged, as a guide to compare against.
        if model.phase == .done, let fit = model.fit, model.verdict != .notClosed {
            let r = CGFloat(fit.radius) * side
            let c = scaled(fit.center)
            context.stroke(
                Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                with: .color(Theme.mutedInk.opacity(0.7)),
                style: StrokeStyle(lineWidth: hairline, dash: [6, 6])
            )
        }

        // The stroke.
        if model.points.count > 1 {
            var path = Path()
            path.move(to: scaled(model.points[0]))
            for p in model.points.dropFirst() { path.addLine(to: scaled(p)) }
            let lost = model.phase == .done && model.verdict != .round
            context.stroke(
                path,
                with: .color(lost ? Theme.failure : Theme.accent),
                style: StrokeStyle(lineWidth: max(5, side * 0.016), lineCap: .round, lineJoin: .round)
            )
        }

        // The dot to draw around.
        let dot = scaled(model.puzzle.dot)
        let dotRadius = max(5, side * 0.016)
        context.fill(Path(ellipseIn: CGRect(x: dot.x - dotRadius, y: dot.y - dotRadius, width: 2 * dotRadius, height: 2 * dotRadius)),
                     with: .color(Theme.ink))
    }

    // MARK: - Score

    /// The roundness needed, then how round the circle came out.
    @ViewBuilder
    private var score: some View {
        if model.phase == .done, let roundness = model.roundness, model.verdict == .round || model.verdict == .notRound {
            VStack(spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(PerfectCirclePuzzle.percent(roundness))
                        .font(.system(size: 48, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(model.verdict == .round ? Theme.success : Theme.failure)
                    if model.isPerfect, ctx.rules.bonuses {
                        Text("+\(Int(Self.perfectSeconds))")
                            .font(.system(.title2, design: .rounded).weight(.heavy))
                            .foregroundStyle(Theme.warning)
                    }
                }
                needText
            }
        } else {
            needText
        }
    }

    private var needText: some View {
        Text("Needs \(PerfectCirclePuzzle.percent(model.puzzle.threshold)) round")
            .font(.system(.title3, design: .rounded).weight(.semibold))
            .foregroundStyle(Theme.mutedInk)
    }

    private func report(_ outcome: PerfectCircleModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if ctx.rules.scored { ctx.score(model.quality) }
        ctx.finish(outcome == .won ? .success : .failure)
    }
}
