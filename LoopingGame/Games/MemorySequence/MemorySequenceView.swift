import SwiftUI

struct MemorySequenceView: View {
    let ctx: MiniGameContext
    @State private var model: MemorySequenceModel

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: MemorySequenceModel(puzzle: MemorySequenceGenerator.generate(difficulty: ctx.difficulty, rng: &rng),
                                                             untimedStudy: ctx.rules.untimedStudy))
    }

    private var isShowing: Bool { model.phase == .showing }

    /// Glyph sizes shrink for longer sequences so 12 tokens fit one line on an iPhone SE
    /// (343pt of content width).
    private var length: Int { model.puzzle.length }
    private var sequenceTokenSize: CGFloat { length <= 8 ? 34 : length <= 10 ? 30 : 25 }
    private var slotTokenSize: CGFloat { length <= 10 ? 20 : 17 }
    private var slotSpacing: CGFloat { length <= 10 ? 6 : 4 }

    var body: some View {
        MiniGameScaffold(headline: isShowing ? "Memorize this" : "Enter it") {
            VStack(spacing: 16) {
                sequenceCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                entrySlots
                NumberPad(
                    entry: model.entry,
                    symbolKey: MemorySequenceGenerator.separator,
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
        VStack(spacing: 14) {
            sequencePanel
                .frame(maxHeight: 110)
                .animation(.easeOut(duration: 0.2), value: isShowing)

            // With no time limit there's nothing to count down, but the bar keeps its space.
            studyBar
                .opacity(ctx.rules.untimedStudy ? 0 : 1)

            Button {
                Haptics.tap()
                model.startEarly()
            } label: {
                Label("Start typing", systemImage: "keyboard")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.bordered)
            .tint(Theme.accent)
            .remoteTarget(isEnabled: isShowing) {
                Haptics.tap()
                model.startEarly()
            }
            .opacity(isShowing ? 1 : 0)
            .disabled(!isShowing)
        }
    }

    /// The sequence while studying, then a hidden-eye symbol.
    private var sequencePanel: some View {
        ZStack {
            if isShowing {
                HStack(spacing: 0) {
                    ForEach(Array(model.puzzle.tokens.enumerated()), id: \.offset) { _, token in
                        PadTokenView(token: token, size: sequenceTokenSize)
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
    }

    /// Study time left, as a bar that drains.
    private var studyBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceStrong)
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: proxy.size.width * CGFloat(model.studyRemainingFraction))
            }
        }
        .frame(height: 6)
        .opacity(isShowing ? 1 : 0)
    }

    /// The player's entry, one slot per token. The next slot to fill is tinted with the accent.
    private var entrySlots: some View {
        HStack(spacing: slotSpacing) {
            ForEach(0..<length, id: \.self) { index in
                let isCursor = index == model.entry.count && !isShowing
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isCursor ? Theme.accent.opacity(0.25) : Theme.surfaceStrong)
                    if index < model.entry.count {
                        PadTokenView(token: model.entry[index], size: slotTokenSize)
                            .foregroundStyle(Theme.ink)
                    }
                }
                .frame(height: 36)
            }
        }
    }
}
