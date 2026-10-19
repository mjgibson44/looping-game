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
        MiniGameScaffold(headline: model.isShowingWrong ? "Try again" : "Unscramble the word") {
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
        // Only the wrong-answer pause is timed: the tiles go back when it runs out.
        .gameLoop(running: model.isShowingWrong) { dt in
            var next = model
            next.step(dt: dt)
            if model.isShowingWrong, !next.isShowingWrong {
                withAnimation(Self.move) { model = next }
            } else {
                model = next
            }
        }
        .onChange(of: model.wrongAttempts) { _, _ in
            Haptics.thud()
            ctx.penalize(UnscrambleModel.wrongPenalty)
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
                .modifier(ShakeEffect(travel: CGFloat(model.wrongAttempts)))
                .animation(.linear(duration: 0.4), value: model.wrongAttempts)
            Image(systemName: "arrow.up")
                .font(.system(size: 26, weight: .heavy))
                .foregroundStyle(Theme.mutedInk)
            scrambleRow(side: side)
        }
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.surface))
    }

    private func answerRow(side: CGFloat) -> some View {
        HStack(spacing: Self.gap) {
            ForEach(model.slots.indices, id: \.self) { slot in
                ZStack {
                    RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
                        .fill(Theme.surfaceStrong)
                    if let tile = model.slots[slot] {
                        tileView(tile, side: side, fill: placedFill)
                            .onTapGesture {
                                withAnimation(Self.move) {
                                    if model.tapSlot(slot) { Haptics.tap() }
                                }
                            }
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
                    }
                }
                .frame(width: side, height: side)
            }
        }
    }

    /// Letters to read are ink; placed ones take the accent, then red for a wrong word, green for a win.
    private var placedFill: Color {
        if model.outcome == .won { return Theme.success }
        if model.isShowingWrong { return Theme.failure }
        return Theme.accent
    }

    private func tileView(_ tile: Int, side: CGFloat, fill: Color, label: Color = .white) -> some View {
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
        guard outcome == .won, !reported else { return }
        reported = true
        Task {
            try? await Task.sleep(for: .milliseconds(Int(UnscrambleModel.winHold * 1000)))
            ctx.finish(.success)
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
