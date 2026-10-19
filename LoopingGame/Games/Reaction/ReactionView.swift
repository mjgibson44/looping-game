import SwiftUI
import UIKit

struct ReactionView: View {
    let ctx: MiniGameContext
    @State private var model: ReactionModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: ReactionModel(puzzle: ReactionGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var headline: String {
        switch model.outcome {
        case .lost: model.loss == .tooSlow ? "Too slow" : "Too soon"
        case .won: "Tap!"
        case .playing: model.display == .go ? "Tap!" : "Wait for it…"
        }
    }

    var body: some View {
        MiniGameScaffold(headline: headline) {
            panel
                .miniGamePlayArea()
                .overlay(
                    ReactionTouchSurface {
                        if model.tap() { Haptics.tap() }
                    }
                )
        }
        .gameLoop(running: model.outcome == .playing) { dt in
            let shown = model.flashesShown
            model.step(dt: dt)
            if model.flashesShown > shown { Sound.play(.tick) }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    // MARK: - Panel

    /// Calm surface while waiting. The real flash fills the whole panel with a tap icon; a decoy is
    /// only a small red disc with a cross, so the two differ by size and symbol, not just colour.
    private var panel: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
            ZStack {
                shape.fill(isPanelLit ? Theme.success : Theme.surface)
                content(side: side)
            }
        }
    }

    private var isPanelLit: Bool {
        switch model.outcome {
        case .won: true
        case .lost: false
        case .playing: model.display == .go
        }
    }

    @ViewBuilder
    private func content(side: CGFloat) -> some View {
        switch model.outcome {
        case .won:
            Text("\(model.reactionMilliseconds ?? 0) ms")
                .font(.system(size: side * 0.17, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color.white)
        case .lost:
            Image(systemName: "xmark")
                .font(.system(size: side * 0.22, weight: .heavy))
                .foregroundStyle(Theme.failure)
        case .playing:
            switch model.display {
            case .waiting:
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: side * 0.14, weight: .semibold))
                    .foregroundStyle(Theme.mutedInk.opacity(0.35))
            case .decoy:
                ZStack {
                    Circle().fill(Theme.failure)
                    Image(systemName: "xmark")
                        .font(.system(size: side * 0.16, weight: .heavy))
                        .foregroundStyle(Color.white)
                }
                .frame(width: side * 0.42, height: side * 0.42)
            case .go:
                Image(systemName: "hand.tap.fill")
                    .font(.system(size: side * 0.3, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
        }
    }

    private func report(_ outcome: ReactionModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if outcome == .won {
            if model.bonus > 0 { ctx.bonus(Double(model.bonus)) }
        } else {
            Haptics.thud()
        }
        Task {
            // Long enough to read the reaction time, or what went wrong.
            try? await Task.sleep(for: .milliseconds(Int(ReactionModel.resultHold * 1000)))
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }
}

/// A transparent view that reports a finger landing immediately (raw UIKit touches, so a reaction
/// is never held back waiting for the finger to move or lift).
private struct ReactionTouchSurface: UIViewRepresentable {
    let onDown: () -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = false
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.onDown = onDown
    }

    final class TouchView: UIView {
        var onDown: () -> Void = {}

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            onDown()
        }
    }
}
