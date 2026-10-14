import SwiftUI

struct MemorySequenceView: View {
    let ctx: MiniGameContext
    @State private var model: MemorySequenceModel

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: MemorySequenceModel(puzzle: MemorySequenceGenerator.generate(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var isShowing: Bool { model.phase == .showing }

    var body: some View {
        MiniGameScaffold(headline: isShowing ? "Memorize this" : "Enter it") {
            VStack(spacing: 16) {
                sequenceCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                entrySlots
                NumberPad(
                    entry: model.entry,
                    showsSymbols: true,
                    showsConfirm: false,
                    showsDisplay: false,
                    onKey: { model.enter($0) },
                    onDelete: { model.delete() }
                )
                .frame(maxHeight: 260)
                .opacity(isShowing ? 0.35 : 1)
                .allowsHitTesting(!isShowing && model.outcome == .playing)
                .animation(.easeOut(duration: 0.2), value: isShowing)
            }
        }
        .gameLoop(running: isShowing) { dt in model.step(dt: dt) }
        .onChange(of: model.outcome) { _, outcome in
            switch outcome {
            case .won: ctx.finish(.success)
            case .lost: ctx.finish(.failure)
            case .playing: break
            }
        }
    }

    /// The full sequence on one line, with a bar showing how much study time is left.
    private var sequenceCard: some View {
        let tokens = model.puzzle.tokens
        return VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.cornerRadius * 1.5)
                    .fill(Theme.surface)
                if isShowing {
                    HStack(spacing: 0) {
                        ForEach(Array(tokens.enumerated()), id: \.offset) { _, token in
                            PadTokenView(token: token, size: 30)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 8)
                    .transition(.opacity)
                } else {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(Theme.mutedInk)
                        .transition(.opacity)
                }
            }
            .frame(maxHeight: 110)
            .animation(.easeOut(duration: 0.2), value: isShowing)

            GeometryReader { proxy in
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: proxy.size.width * model.studyRemainingFraction)
            }
            .frame(height: 4)
            .opacity(isShowing ? 1 : 0)
        }
    }

    /// The player's entry, one slot per token.
    private var entrySlots: some View {
        HStack(spacing: 6) {
            ForEach(0..<MemorySequencePuzzle.length, id: \.self) { index in
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(index == model.entry.count && !isShowing ? Theme.accent.opacity(0.15) : Theme.surface)
                    if index < model.entry.count {
                        PadTokenView(token: model.entry[index], size: 20)
                            .foregroundStyle(Theme.ink)
                    }
                }
                .frame(height: 36)
            }
        }
    }
}
