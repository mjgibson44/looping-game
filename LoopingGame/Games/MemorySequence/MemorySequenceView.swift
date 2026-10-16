import SwiftUI

struct MemorySequenceView: View {
    let ctx: MiniGameContext
    @State private var model: MemorySequenceModel
    /// Pops the sequence's tokens in when the round appears. Cosmetic only (it plays during the Ready beat).
    @State private var revealed = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: MemorySequenceModel(puzzle: MemorySequenceGenerator.generate(difficulty: ctx.difficulty, rng: &rng)))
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
        .onAppear { revealed = true }
    }

    /// The full sequence on one line, with a bar showing how much study time is left.
    private var sequenceCard: some View {
        VStack(spacing: 14) {
            MemorySequenceDisplay(
                tokens: model.puzzle.tokens,
                isShowing: isShowing,
                revealed: revealed,
                tokenSize: sequenceTokenSize
            )
            .frame(maxHeight: 110)
            .animation(.easeOut(duration: 0.2), value: isShowing)

            studyBar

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
            .opacity(isShowing ? 1 : 0)
            .disabled(!isShowing)
        }
    }

    /// Study time left, as a glowing bar that drains.
    private var studyBar: some View {
        GeometryReader { proxy in
            let fraction = CGFloat(model.studyRemainingFraction)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceStrong)
                Capsule()
                    .fill(MemorySequenceStyle.barGradient)
                    .frame(width: proxy.size.width * fraction)
                    .shadow(color: MemorySequenceStyle.glow.opacity(0.6), radius: 4)
            }
        }
        .frame(height: 6)
        .opacity(isShowing ? 1 : 0)
    }

    /// The player's entry, one slot per token.
    private var entrySlots: some View {
        HStack(spacing: slotSpacing) {
            ForEach(0..<length, id: \.self) { index in
                slot(index)
            }
        }
        .animation(.spring(response: 0.25, dampingFraction: 0.6), value: model.entry.count)
    }

    /// A recessed slot. The next one to fill glows; filled ones pop their token in.
    private func slot(_ index: Int) -> some View {
        let isFilled = index < model.entry.count
        let isCursor = index == model.entry.count && !isShowing
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let edge = LinearGradient(
            colors: [Color.black.opacity(0.16), Color.white.opacity(0.3)],
            startPoint: .top, endPoint: .bottom
        )
        return ZStack {
            shape.fill(Theme.surface)
            shape.fill(Theme.accent.opacity(isFilled ? 0.08 : 0))
            shape.strokeBorder(edge, lineWidth: 1)
            if isCursor {
                shape.fill(Theme.accent.opacity(0.14))
                shape.strokeBorder(Theme.accent.opacity(0.8), lineWidth: 1.5)
            }
            if isFilled {
                PadTokenView(token: model.entry[index], size: slotTokenSize)
                    .foregroundStyle(Theme.ink)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
        .frame(height: 36)
        .shadow(color: isCursor ? Theme.accent.opacity(0.45) : Color.clear, radius: 5)
    }
}

// MARK: - Display

/// A dark, glowing readout (like a neon LCD) that shows the sequence, then hides it.
private struct MemorySequenceDisplay: View {
    let tokens: [PadToken]
    let isShowing: Bool
    let revealed: Bool
    let tokenSize: CGFloat

    private static let cornerRadius: CGFloat = 21

    var body: some View {
        let panel = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        ZStack {
            panel.fill(MemorySequenceStyle.panelGradient)
            MemorySequenceScanLines()
                .clipShape(panel)
            // Glare across the top half.
            panel.fill(
                LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0)], startPoint: .top, endPoint: .center)
            )
            panel.strokeBorder(MemorySequenceStyle.rimGradient, lineWidth: 1.5)
            if isShowing {
                sequence
                    .transition(.opacity)
            } else {
                Image(systemName: "eye.slash")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(MemorySequenceStyle.digitInk.opacity(0.55))
                    .shadow(color: MemorySequenceStyle.glow.opacity(0.6), radius: 8)
                    .transition(.opacity)
            }
        }
        .shadow(color: MemorySequenceStyle.glow.opacity(0.28), radius: 12, x: 0, y: 4)
    }

    private var sequence: some View {
        HStack(spacing: 0) {
            ForEach(Array(tokens.enumerated()), id: \.offset) { index, token in
                tokenView(token, index: index)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 8)
    }

    private func tokenView(_ token: PadToken, index: Int) -> some View {
        let color = Self.isSeparator(token) ? MemorySequenceStyle.separatorInk : MemorySequenceStyle.digitInk
        let delay = Double(index) * 0.025
        return PadTokenView(token: token, size: tokenSize)
            .foregroundStyle(color)
            .shadow(color: color.opacity(0.85), radius: 6)
            .scaleEffect(revealed ? 1 : 0.3)
            .opacity(revealed ? 1 : 0)
            .animation(.spring(response: 0.32, dampingFraction: 0.55).delay(delay), value: revealed)
    }

    private static func isSeparator(_ token: PadToken) -> Bool {
        if case .symbol = token { return true }
        return false
    }
}

/// Faint horizontal lines across the readout.
private struct MemorySequenceScanLines: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            var y: CGFloat = 1
            while y < size.height {
                path.addRect(CGRect(x: 0, y: y, width: size.width, height: 1))
                y += 3
            }
            context.fill(path, with: .color(Color.white.opacity(0.04)))
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Style

private enum MemorySequenceStyle {
    static let glow = Color.cyan
    static let digitInk = Color(red: 0.62, green: 0.96, blue: 1.0)
    static let separatorInk = Color(red: 1.0, green: 0.50, blue: 0.84)

    /// The readout stays dark in both light and dark mode, like a screen.
    static let panelGradient = LinearGradient(
        colors: [Color(red: 0.11, green: 0.14, blue: 0.30), Color(red: 0.03, green: 0.05, blue: 0.13)],
        startPoint: .top, endPoint: .bottom
    )

    static let rimGradient = LinearGradient(
        colors: [Color.cyan.opacity(0.55), Color.purple.opacity(0.35)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    static let barGradient = LinearGradient(
        colors: [Color(red: 0.35, green: 0.90, blue: 1.0), Color(red: 0.20, green: 0.45, blue: 1.0)],
        startPoint: .leading, endPoint: .trailing
    )
}
