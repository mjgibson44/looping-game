import SwiftUI

struct EchoView: View {
    let ctx: MiniGameContext
    @State private var model: EchoModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: EchoModel(puzzle: EchoGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var isWatching: Bool { model.phase == .watching }
    private var isPlaying: Bool { model.outcome == .playing }

    static let spacing: CGFloat = 10
    static let inset: CGFloat = 10

    var body: some View {
        MiniGameScaffold(headline: isWatching ? "Watch" : "Repeat it") {
            VStack(spacing: 16) {
                Spacer(minLength: 0)
                pips
                    .miniGamePlayArea()
                board
                Spacer(minLength: 0)
            }
        }
        // Runs through the repeat phase too, so a tapped pad's flash fades on the game clock.
        .gameLoop(running: isPlaying) { dt in
            let started = model.stepsStarted
            model.step(dt: dt)
            for index in started..<model.stepsStarted {
                Sound.note(EchoPuzzle.padNotes[model.puzzle.sequence[index]])
            }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    // MARK: - Status

    /// One pip per step. Watching: the sounding step lights up and played ones dim. Repeating: each
    /// entered step fills a pip, the next one is tinted, and a wrong one turns red.
    private var pips: some View {
        HStack(spacing: 12) {
            ForEach(0..<model.puzzle.sequence.count, id: \.self) { index in
                Circle()
                    .fill(pipFill(index))
                    .frame(width: 16, height: 16)
            }
        }
        .frame(height: 22)
    }

    private func pipFill(_ index: Int) -> Color {
        if isWatching {
            if model.puzzle.litStep(at: model.time) == index { return Theme.accent }
            if index < model.stepsStarted { return Theme.ink.opacity(0.25) }
            return Theme.surfaceStrong
        }
        if index < model.entered.count { return Theme.accent }
        if index == model.entered.count {
            return model.outcome == .lost ? Theme.failure : Theme.accent.opacity(0.3)
        }
        return Theme.surfaceStrong
    }

    // MARK: - Board

    private var board: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                VStack(spacing: Self.spacing) {
                    ForEach(0..<2, id: \.self) { row in
                        HStack(spacing: Self.spacing) {
                            ForEach(0..<2, id: \.self) { column in
                                padView(row * 2 + column)
                                    .remoteTarget(cornerRadius: Theme.cornerRadius) {
                                        let pad = row * 2 + column
                                        if model.press(pad) { Sound.note(EchoPuzzle.padNotes[pad]) }
                                    }
                            }
                        }
                    }
                }
                EchoTouchSurface { point in
                    let pad = EchoLayout.pad(at: point, side: Double(side - 2 * Self.inset))
                    if model.press(pad) { Sound.note(EchoPuzzle.padNotes[pad]) }
                }
            }
            .padding(Self.inset)
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private enum PadMode { case idle, lit, wrong, expected }

    private func mode(for pad: Int) -> PadMode {
        if pad == model.wrongPad { return .wrong }
        if pad == model.expectedPad { return .expected }
        if model.outcome == .won || (isPlaying && model.litPad == pad) { return .lit }
        return .idle
    }

    /// Every pad is the same flat tile, told apart by its place and its note: plain until it lights
    /// up in ink. A wrong tap turns its pad red with a cross; the pad that was due gets a tick.
    private func padView(_ pad: Int) -> some View {
        let mode = mode(for: pad)
        let fill: Color = switch mode {
        case .idle: Theme.surfaceStrong
        case .lit, .expected: Theme.ink
        case .wrong: Theme.failure
        }
        return ZStack {
            RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                .fill(fill)
            if mode == .wrong || mode == .expected {
                Image(systemName: mode == .wrong ? "xmark" : "checkmark")
                    .font(.system(size: 40, weight: .heavy))
                    .foregroundStyle(Theme.background)
            }
        }
        .animation(.easeOut(duration: 0.08), value: mode)
    }

    private func report(_ outcome: EchoModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if outcome == .lost { Haptics.thud() }
        Task {
            // Long enough on a loss to see the wrong pad and the right one.
            try? await Task.sleep(for: .milliseconds(outcome == .lost ? 900 : Int(EchoModel.winHold * 1000)))
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }
}

/// A transparent view that reports every finger's landing point immediately (raw UIKit touches, so
/// nothing waits for the finger to move or lift).
private struct EchoTouchSurface: UIViewRepresentable {
    let onDown: (CGPoint) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        #if os(iOS)
        view.isMultipleTouchEnabled = true
        #endif
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.onDown = onDown
    }

    final class TouchView: UIView {
        var onDown: (CGPoint) -> Void = { _ in }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                onDown(touch.location(in: self))
            }
        }
    }
}
