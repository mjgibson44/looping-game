import SwiftUI

struct InnerClockView: View {
    let ctx: MiniGameContext
    @State private var model: InnerClockModel
    @State private var reported = false

    /// A bullseye's bonus, in seconds.
    private static let bullseyeSeconds: TimeInterval = 2

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: InnerClockModel(puzzle: InnerClockGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var headline: String {
        switch model.phase {
        case .waiting: return "Start the countdown"
        case .counting: return "Stop it at zero"
        case .done:
            if model.isHit { return model.isBullseye ? "Spot on!" : "Close enough" }
            return (model.error ?? 0) < 0 ? "Too early" : "Too late"
        }
    }

    var body: some View {
        MiniGameScaffold(headline: headline) {
            VStack(spacing: 12) {
                card
                    .frame(maxWidth: .infinity)
                    .frame(height: 240)
                    .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.surface))
                    .miniGamePlayArea()
                    .layoutPriority(1)
                PressButton(
                    title: model.phase == .waiting ? "Start" : "Stop",
                    systemImage: model.phase == .waiting ? "play.fill" : "stop.fill",
                    isEnabled: model.phase != .done,
                    fillsHeight: true,
                    onPress: { model.tap() }
                )
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.phase) { _, phase in
            guard phase == .done else { return }
            if model.isHit, model.isBullseye, ctx.rules.bonuses { ctx.bonus(Self.bullseyeSeconds) }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    @ViewBuilder
    private var card: some View {
        switch model.phase {
        case .waiting:
            Text(model.puzzle.targetText)
                .font(.system(size: 96, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(Theme.ink)
        case .counting:
            Image(systemName: "hourglass")
                .font(.system(size: 72, weight: .bold))
                .foregroundStyle(Theme.mutedInk.opacity(0.6))
                .accessibilityLabel("Counting")
        case .done:
            result
        }
    }

    /// What you stopped at, against the target, and where it fell in the window.
    private var result: some View {
        let stopped = model.stoppedAt ?? 0
        return VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(InnerClockPuzzle.format(stopped, digits: 2))
                    .font(.system(size: 64, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(model.isHit ? Theme.success : Theme.failure)
                if model.isHit, model.isBullseye, ctx.rules.bonuses {
                    Text("+\(Int(Self.bullseyeSeconds))")
                        .font(.system(.title2, design: .rounded).weight(.heavy))
                        .foregroundStyle(Theme.warning)
                }
            }
            Text("of \(model.puzzle.targetText)")
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
            windowBar(stopped: stopped)
                .frame(height: 22)
                .padding(.horizontal, 24)
        }
    }

    /// The window as a green band around the target, with your stop marked on it.
    private func windowBar(stopped: Double) -> some View {
        let puzzle = model.puzzle
        // Twice the window either side of the target.
        let span = puzzle.target * puzzle.tolerance * 2
        let low = puzzle.target - span, high = puzzle.target + span
        func fraction(_ t: Double) -> CGFloat { CGFloat(min(1, max(0, (t - low) / (high - low)))) }
        return GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceStrong).frame(height: 8)
                Capsule()
                    .fill(Theme.success.opacity(0.45))
                    .frame(width: w * (fraction(puzzle.window.upperBound) - fraction(puzzle.window.lowerBound)), height: 8)
                    .offset(x: w * fraction(puzzle.window.lowerBound))
                Rectangle()
                    .fill(Theme.ink)
                    .frame(width: 2, height: h)
                    .offset(x: w * fraction(puzzle.target) - 1)
                Circle()
                    .fill(Theme.accent)
                    .frame(width: 16, height: 16)
                    .offset(x: w * fraction(stopped) - 8)
            }
            .frame(height: h)
        }
        .accessibilityHidden(true)
    }

    private func report(_ outcome: InnerClockModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if ctx.rules.scored { ctx.score(model.quality) }
        ctx.finish(outcome == .won ? .success : .failure)
    }
}
