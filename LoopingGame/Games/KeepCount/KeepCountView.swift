import SwiftUI

struct KeepCountView: View {
    let ctx: MiniGameContext
    @State private var model: KeepCountModel
    @State private var reported = false
    @Environment(\.gameLoopPaused) private var isPaused

    /// A bullseye's bonus, in seconds.
    private static let bullseyeSeconds: TimeInterval = 2
    /// The first beat of each bar, and the others.
    private static let downbeat = 84, upbeat = 79

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: KeepCountModel(puzzle: KeepCountGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var puzzle: KeepCountPuzzle { model.puzzle }

    private var headline: String {
        guard model.phase == .done else { return puzzle.instruction }
        if model.isWon { return model.isBullseye ? "Spot on!" : "On the beat" }
        guard let tap = model.missedTap, let target = model.missedTarget else { return "Too late" }
        return tap < puzzle.time(ofTarget: target) ? "Too early" : "Too late"
    }

    private var caption: String {
        switch model.phase {
        case .listening: "Listen"
        case .counting: model.heardBeats - puzzle.beats < puzzle.audible ? "Again" : "Keep counting"
        case .done: resultText
        }
    }

    var body: some View {
        MiniGameScaffold(headline: headline) {
            VStack(spacing: 12) {
                board
                    .frame(maxWidth: .infinity)
                    .frame(height: 240)
                    .miniGamePlayArea()
                    .layoutPriority(1)
                PressButton(
                    title: "Tap",
                    systemImage: "hand.tap.fill",
                    isEnabled: model.phase == .counting,
                    fillsHeight: true,
                    onPress: { if !isPaused { model.tap() } }
                )
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onAppear { Sound.prepareTones([Self.downbeat, Self.upbeat]) }
        .onChange(of: model.heardBeats) { old, heard in
            guard heard > old, heard > 0 else { return }
            Sound.tone(midi: (heard - 1) % puzzle.beats == 0 ? Self.downbeat : Self.upbeat)
        }
        .onChange(of: model.phase) { _, phase in
            guard phase == .done else { return }
            if model.isBullseye, ctx.rules.bonuses { ctx.bonus(Self.bullseyeSeconds) }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    // MARK: - Board

    private var board: some View {
        VStack(spacing: 22) {
            Text(caption)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
                .contentTransition(.opacity)
            beatRow
            if model.phase == .done {
                windowBar
                    .frame(height: 22)
                    .padding(.horizontal, 24)
            } else {
                Color.clear.frame(height: 22)
            }
        }
    }

    /// One dot per beat of the bar, numbered. The beats heard so far fill in; the beats to tap on
    /// are ringed. In the quiet part nothing moves.
    private var beatRow: some View {
        let lit = litBeat
        return HStack(spacing: 0) {
            ForEach(1...puzzle.beats, id: \.self) { beat in
                VStack(spacing: 8) {
                    dot(beat: beat, lit: lit)
                    Text("\(beat)")
                        .font(.system(.headline, design: .rounded).weight(puzzle.targets.contains(beat) ? .heavy : .semibold))
                        .foregroundStyle(puzzle.targets.contains(beat) ? Theme.ink : Theme.mutedInk)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(puzzle.instruction)
    }

    /// The beat of the bar on screen last heard (0 for none), and whether it was heard just now.
    private var litBeat: (beat: Int, fresh: Bool) {
        let heard = model.heardBeats
        guard heard > 0 else { return (0, false) }
        let fresh = model.time - puzzle.time(ofBeat: heard - 1) < puzzle.interval * 0.5
        // The second bar starts empty, even when none of it is heard.
        if model.time >= puzzle.secondBar { return (max(0, heard - puzzle.beats), fresh && heard > puzzle.beats) }
        return (heard, fresh)
    }

    private func dot(beat: Int, lit: (beat: Int, fresh: Bool)) -> some View {
        let isTarget = puzzle.targets.contains(beat)
        let fill: Color
        if model.phase == .done, isTarget, let index = puzzle.targets.firstIndex(of: beat) {
            if index < model.errors.count {
                fill = Theme.success
            } else if beat == model.missedTarget {
                fill = Theme.failure
            } else {
                fill = Theme.surfaceStrong
            }
        } else if beat == lit.beat, lit.fresh {
            fill = Theme.accent
        } else if beat <= lit.beat {
            fill = Theme.accent.opacity(0.35)
        } else {
            fill = Theme.surfaceStrong
        }
        return Circle()
            .fill(fill)
            .frame(width: 28, height: 28)
            .padding(5)
            .overlay(
                Circle().strokeBorder(Theme.success, lineWidth: isTarget ? 2.5 : 0)
            )
    }

    // MARK: - Result

    /// The target that decided the round: the one missed, or the last one hit.
    private var decisive: (target: Int, tap: Double?)? {
        if let target = model.missedTarget { return (target, model.missedTap) }
        guard let target = puzzle.targets.last, let error = model.errors.last else { return nil }
        return (target, puzzle.time(ofTarget: target) + error)
    }

    private var resultText: String {
        guard let decisive else { return "" }
        guard let tap = decisive.tap else { return "No tap on \(decisive.target)" }
        let error = tap - puzzle.time(ofTarget: decisive.target)
        let ms = Int((abs(error) * 1000).rounded())
        if ms < 5 { return "Dead on \(decisive.target)" }
        return "\(ms) ms \(error < 0 ? "early" : "late") on \(decisive.target)"
    }

    /// A beat either side of the decisive target, its window as a band, and the tap marked on it.
    private var windowBar: some View {
        let target = decisive.map { puzzle.time(ofTarget: $0.target) } ?? 0
        let tap = decisive?.tap
        let low = target - puzzle.interval, high = target + puzzle.interval
        func fraction(_ t: Double) -> CGFloat { CGFloat(min(1, max(0, (t - low) / (high - low)))) }
        return GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceStrong).frame(height: 8)
                Capsule()
                    .fill(Theme.success.opacity(0.45))
                    .frame(width: w * (fraction(target + puzzle.halfWindow) - fraction(target - puzzle.halfWindow)), height: 8)
                    .offset(x: w * fraction(target - puzzle.halfWindow))
                // The beats either side, as thin guides, and the target.
                ForEach([low, high], id: \.self) { t in
                    Rectangle().fill(Theme.mutedInk.opacity(0.5)).frame(width: 1.5, height: h * 0.6)
                        .offset(x: w * fraction(t) - 0.75)
                }
                Rectangle()
                    .fill(Theme.ink)
                    .frame(width: 2, height: h)
                    .offset(x: w * fraction(target) - 1)
                if let tap {
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 16, height: 16)
                        .offset(x: w * fraction(tap) - 8)
                }
            }
            .frame(height: h)
        }
        .accessibilityHidden(true)
    }

    private func report(_ outcome: KeepCountModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if ctx.rules.scored { ctx.score(model.quality) }
        ctx.finish(outcome == .won ? .success : .failure)
    }
}
