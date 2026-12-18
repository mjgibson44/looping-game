import SwiftUI

struct UnscrambleView: View {
    let ctx: MiniGameContext
    @State private var model: UnscrambleModel
    @State private var reported = false
    @Namespace private var tiles

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: UnscrambleModel(puzzle: UnscrambleGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
    }

    private static let gap: CGFloat = 6
    private static let panelPadding: CGFloat = 16
    private static let move = Animation.spring(response: 0.28, dampingFraction: 0.82)

    var body: some View {
        MiniGameScaffold(headline: model.isRevealed ? "The word was" : "Unscramble the word") {
            GeometryReader { proxy in
                let side = tileSide(width: proxy.size.width - 2 * Self.panelPadding)
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    cluster(side: side)
                        .miniGamePlayArea()
                    Spacer(minLength: 0)
                }
            }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private func tileSide(width: CGFloat) -> CGFloat {
        let count = CGFloat(model.puzzle.length)
        return min(56, (width - Self.gap * (count - 1)) / count)
    }

    // MARK: - Layout

    /// The answer slots, an arrow pointing up at them, and the scrambled tiles, on one panel.
    private func cluster(side: CGFloat) -> some View {
        VStack(spacing: 20) {
            answerRow(side: side)
                .modifier(ShakeEffect(travel: model.outcome == .lost ? 1 : 0))
                .animation(.linear(duration: 0.4), value: model.outcome)
            Image(systemName: "arrow.up")
                .font(.system(size: 26, weight: .heavy))
                .foregroundStyle(Theme.mutedInk)
            scrambleRow(side: side)
        }
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
    }

    private func answerRow(side: CGFloat) -> some View {
        HStack(spacing: Self.gap) {
            ForEach(model.slots.indices, id: \.self) { slot in
                ZStack {
                    RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
                        .fill(Theme.surfaceStrong)
                    if let tile = model.slots[slot] {
                        tileView(tile, side: side, fill: fill(forSlot: slot))
                    }
                }
                .frame(width: side, height: side)
            }
        }
    }

    /// Each tile leaves a dashed outline behind when it moves up.
    private func scrambleRow(side: CGFloat) -> some View {
        HStack(spacing: Self.gap) {
            ForEach(model.puzzle.letters.indices, id: \.self) { tile in
                ZStack {
                    if model.isPlaced(tile) {
                        RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
                            .strokeBorder(Theme.mutedInk.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    } else {
                        tileView(tile, side: side, fill: Theme.ink, label: Theme.background)
                            .onTapGesture {
                                withAnimation(Self.move) {
                                    if model.tapTile(tile) { Haptics.tap() }
                                }
                            }
                            .remoteTarget(cornerRadius: side * 0.22) {
                                withAnimation(Self.move) {
                                    if model.tapTile(tile) { Haptics.tap() }
                                }
                            }
                    }
                }
                .frame(width: side, height: side)
            }
        }
    }

    /// Letters to read are ink; placed ones take the accent, green once the word is done, and the
    /// out-of-sequence letter that lost the round is red until the answer is shown in green.
    private func fill(forSlot slot: Int) -> Color {
        if model.outcome == .won || model.isRevealed { return Theme.success }
        if slot == model.wrongSlot { return Theme.failure }
        return Theme.accent
    }

    private func tileView(_ tile: Int, side: CGFloat, fill: Color, label: Color = Theme.background) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
                .fill(fill)
            Text(String(model.puzzle.letters[tile]).uppercased())
                .font(.system(size: side * 0.56, weight: .heavy, design: .rounded))
                .foregroundStyle(label)
        }
        .frame(width: side, height: side)
        .contentShape(Rectangle())
        .matchedGeometryEffect(id: tile, in: tiles)
    }

    private func report(_ outcome: UnscrambleModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if outcome == .lost {
            Haptics.thud()
            Task {
                try? await Task.sleep(for: .milliseconds(Int(UnscrambleModel.revealDelay * 1000)))
                withAnimation(Self.move) { model.revealAnswer() }
            }
        }
        let hold = outcome == .won ? UnscrambleModel.winHold : UnscrambleModel.loseHold
        Task {
            try? await Task.sleep(for: .milliseconds(Int(hold * 1000)))
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }
}

/// A quick side-to-side shake, played once each time `travel` goes up by one.
private struct ShakeEffect: GeometryEffect {
    var travel: CGFloat

    var animatableData: CGFloat {
        get { travel }
        set { travel = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 9 * sin(travel * .pi * 6), y: 0))
    }
}
