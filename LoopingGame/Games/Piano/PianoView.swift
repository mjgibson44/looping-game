import SwiftUI
import UIKit

struct PianoView: View {
    let ctx: MiniGameContext
    @State private var model: PianoModel
    @State private var reported = false
    @State private var celebrate = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: PianoModel(puzzle: PianoGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var isListening: Bool { model.phase == .listening }
    private var isPlaying: Bool { model.outcome == .playing }

    var body: some View {
        MiniGameScaffold(headline: isListening ? "Listen" : "Play it back") {
            VStack(spacing: 0) {
                statusCard
                Spacer(minLength: 12)
                PianoKeyboard(
                    keyCount: model.puzzle.keyCount,
                    flash: isPlaying ? model.flash : nil,
                    wrongKey: model.wrongKey,
                    expectedKey: model.expectedKey,
                    celebrate: celebrate,
                    onPress: { key in
                        if model.press(key) { Sound.note(key) }
                    }
                )
                .frame(maxHeight: 400)
            }
        }
        // Runs through the input phase too, so a pressed key's flash fades on the game clock.
        .gameLoop(running: isPlaying) { dt in
            let started = model.notesStarted
            model.step(dt: dt)
            for index in started..<model.notesStarted {
                Sound.note(model.puzzle.notes[index])
            }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    // MARK: - Status

    private var statusSymbol: String {
        switch model.outcome {
        case .won: "checkmark.circle.fill"
        case .lost: "xmark.circle.fill"
        case .playing: isListening ? "ear.fill" : "hand.tap.fill"
        }
    }

    private var statusColor: Color {
        switch model.outcome {
        case .won: Theme.success
        case .lost: Theme.failure
        case .playing: Theme.mutedInk
        }
    }

    /// A listening / playing icon and one pip per note.
    private var statusCard: some View {
        VStack(spacing: 14) {
            Image(systemName: statusSymbol)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(statusColor)
                .frame(height: 40)
            HStack(spacing: 12) {
                ForEach(0..<model.puzzle.notes.count, id: \.self) { index in
                    pip(index)
                }
            }
            .frame(height: 22)
        }
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.surface))
    }

    /// Listening: the pip for the sounding note lights up, and played ones dim. Playing back: each
    /// entered note fills a pip, the next one is tinted, and a wrong one turns red.
    private func pip(_ index: Int) -> some View {
        var fill = Theme.surfaceStrong
        if isListening {
            if model.puzzle.litNote(at: model.time) == index {
                fill = Theme.accent
            } else if index < model.notesStarted {
                fill = Theme.ink.opacity(0.25)
            }
        } else if index < model.entered.count {
            fill = Theme.accent
        } else if index == model.entered.count {
            fill = model.outcome == .lost ? Theme.failure : Theme.accent.opacity(0.3)
        }
        return Circle()
            .fill(fill)
            .frame(width: 16, height: 16)
    }

    private func report(_ outcome: PianoModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if outcome == .won {
            celebrate = true
        } else {
            Haptics.thud()
        }
        Task {
            // Long enough on a loss to see the wrong key and the right one.
            try? await Task.sleep(for: .milliseconds(outcome == .lost ? 900 : 450))
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }
}

// MARK: - Keyboard

/// The keyboard on a flat panel, with a lane above it where a note rises from a lit key.
/// Touches go to the white key under the finger the moment they land.
private struct PianoKeyboard: View {
    let keyCount: Int
    let flash: PianoModel.Flash?
    let wrongKey: Int?
    let expectedKey: Int?
    let celebrate: Bool
    let onPress: (Int) -> Void

    static let spacing: CGFloat = 5
    static let inset: CGFloat = 10
    static let laneHeight: CGFloat = 44

    var body: some View {
        VStack(spacing: 0) {
            noteLane
                .frame(height: Self.laneHeight)
            keys
                .padding(Self.inset)
                .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.surface))
        }
    }

    /// Slots line up with the keys below (same inset and spacing).
    private var noteLane: some View {
        HStack(spacing: Self.spacing) {
            ForEach(0..<keyCount, id: \.self) { key in
                ZStack {
                    Color.clear
                    if let flash, flash.key == key, wrongKey == nil {
                        floatingNote(key: key, progress: flash.progress)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, Self.inset)
        .allowsHitTesting(false)
    }

    /// A note that rises out of the key and fades, driven by the game clock (no SwiftUI animation).
    private func floatingNote(key: Int, progress: Double) -> some View {
        let fadeIn = min(1, progress * 8)
        let fadeOut = min(1, (1 - progress) * 2.5)
        return Image(systemName: "music.note")
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(Theme.accent)
            .offset(y: CGFloat(0.5 - progress) * (Self.laneHeight - 14))
            .opacity(fadeIn * fadeOut)
    }

    private func mode(for key: Int) -> PianoKeyView.Mode {
        if key == wrongKey { return .wrong }
        if key == expectedKey { return .expected }
        if key == flash?.key { return .lit }
        return .idle
    }

    private var keys: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            let keyWidth = (width - Self.spacing * CGFloat(keyCount - 1)) / CGFloat(keyCount)
            let blackKeys = (0..<(keyCount - 1)).filter { PianoLayout.hasBlackKey(after: $0) }
            ZStack(alignment: .topLeading) {
                HStack(spacing: Self.spacing) {
                    ForEach(0..<keyCount, id: \.self) { key in
                        PianoKeyView(key: key, mode: mode(for: key), celebrate: celebrate)
                    }
                }
                ForEach(blackKeys, id: \.self) { index in
                    BlackKeyView()
                        .frame(width: keyWidth * 0.56, height: height * 0.52)
                        .position(
                            x: CGFloat(index + 1) * (keyWidth + Self.spacing) - Self.spacing / 2,
                            y: height * 0.26
                        )
                }
                .allowsHitTesting(false)
                PianoTouchSurface { point in
                    onPress(PianoLayout.key(atX: Double(point.x), width: Double(width),
                                            spacing: Double(Self.spacing), count: keyCount))
                }
            }
        }
    }
}

/// One white key with its note name. Lit, it fills with the accent; wrong is red with a cross,
/// expected green with a tick, and every key turns green on a win.
private struct PianoKeyView: View {
    enum Mode: Equatable { case idle, lit, wrong, expected }

    let key: Int
    let mode: Mode
    let celebrate: Bool

    private var fill: Color {
        switch mode {
        case .wrong: Theme.failure
        case .expected: Theme.success
        case .lit: Theme.accent
        case .idle: celebrate ? Theme.success : Color.white
        }
    }

    var body: some View {
        let isOn = mode != .idle || celebrate
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 4, bottomLeadingRadius: 10,
            bottomTrailingRadius: 10, topTrailingRadius: 4,
            style: .continuous
        )
        ZStack(alignment: .bottom) {
            shape.fill(fill)
            VStack(spacing: 6) {
                if mode == .wrong || mode == .expected {
                    Image(systemName: mode == .wrong ? "xmark" : "checkmark")
                        .font(.system(size: 16, weight: .heavy))
                }
                Text(PianoLayout.noteNames[key % PianoLayout.noteNames.count])
                    .font(.system(.footnote, design: .rounded).weight(.bold))
            }
            // The keys are white in both light and dark mode, so the label is a fixed grey.
            .foregroundStyle(isOn ? Color.white : Color.black.opacity(0.4))
            .padding(.bottom, 12)
        }
        .overlay(shape.stroke(Color.black.opacity(0.12), lineWidth: 1))
        .animation(.easeOut(duration: 0.1), value: mode)
    }
}

/// A black key (not playable).
private struct BlackKeyView: View {
    var body: some View {
        UnevenRoundedRectangle(
            topLeadingRadius: 2, bottomLeadingRadius: 6,
            bottomTrailingRadius: 6, topTrailingRadius: 2,
            style: .continuous
        )
        .fill(Color.black)
    }
}

/// A transparent view that reports every finger's landing point immediately (raw UIKit touches, so
/// nothing waits for the finger to move or lift).
private struct PianoTouchSurface: UIViewRepresentable {
    let onDown: (CGPoint) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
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
