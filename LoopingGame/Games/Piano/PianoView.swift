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

    private var statusGradient: LinearGradient {
        let colors: [Color] = switch model.outcome {
        case .won: [Theme.success, Theme.success.opacity(0.7)]
        case .lost: [Theme.failure, Theme.failure.opacity(0.7)]
        case .playing: [Color.indigo, Color.purple]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// A listening / playing icon and one pip per note.
    private var statusCard: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius * 1.5, style: .continuous)
        return VStack(spacing: 14) {
            Image(systemName: statusSymbol)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(statusGradient)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.pulse, options: .repeating, isActive: isListening && isPlaying)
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
        .background(
            shape.fill(
                LinearGradient(
                    colors: [Color.indigo.opacity(0.18), Color.purple.opacity(0.07)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            )
        )
        .overlay(shape.strokeBorder(Color.indigo.opacity(0.18), lineWidth: 1))
    }

    /// Listening: pips light up as the tune plays. Playing back: each pip fills with the colour of
    /// the key entered for it; the next one is ringed, and a wrong one turns red.
    private func pip(_ index: Int) -> some View {
        let notes = model.puzzle.notes
        var fill = Color.clear
        var ring = Theme.mutedInk.opacity(0.4)
        var glow = Color.clear
        var scale: CGFloat = 1
        if isListening {
            if model.puzzle.litNote(at: model.time) == index {
                fill = PianoPalette.color(notes[index])
                ring = fill
                glow = fill
                scale = 1.35
            } else if index < model.notesStarted {
                fill = Theme.ink.opacity(0.25)
                ring = .clear
            }
        } else if index < model.entered.count {
            fill = PianoPalette.color(model.entered[index])
            ring = fill
            glow = fill.opacity(0.6)
        } else if index == model.entered.count {
            if model.outcome == .lost {
                fill = Theme.failure
                ring = Theme.failure
                glow = Theme.failure.opacity(0.6)
                scale = 1.25
            } else {
                ring = Theme.ink.opacity(0.7)
                scale = 1.15
            }
        }
        return Circle()
            .fill(fill)
            .overlay(Circle().strokeBorder(ring, lineWidth: 2))
            .frame(width: 16, height: 16)
            .scaleEffect(scale)
            .shadow(color: glow, radius: 6)
            .animation(.spring(response: 0.25, dampingFraction: 0.55), value: scale)
            .animation(.easeOut(duration: 0.15), value: fill)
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

// MARK: - Palette

/// One accent colour per key, running round the colour wheel from C.
enum PianoPalette {
    private static let hues: [Double] = [0.99, 0.07, 0.14, 0.33, 0.48, 0.58, 0.72, 0.88, 0.95, 0.03]

    static func color(_ key: Int) -> Color {
        Color(hue: hues[key % hues.count], saturation: 0.72, brightness: 0.95)
    }
}

// MARK: - Keyboard

/// The keyboard in a lacquered case, with a lane above it where a note floats up from a lit key.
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
            VStack(spacing: 8) {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.80, green: 0.14, blue: 0.22), Color(red: 0.48, green: 0.05, blue: 0.12)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                    .frame(height: 5)
                keys
            }
            .padding(Self.inset)
            .background(housing)
        }
    }

    private var housing: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return shape
            .fill(LinearGradient(colors: [Color(white: 0.22), Color(white: 0.07)], startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            .shadow(color: .black.opacity(0.28), radius: 14, y: 8)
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
        let color = PianoPalette.color(key)
        let fadeIn = min(1, progress * 8)
        let fadeOut = min(1, (1 - progress) * 2.5)
        return Image(systemName: "music.note")
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(color)
            .shadow(color: color.opacity(0.6), radius: 6)
            .scaleEffect(CGFloat(0.75 + 0.4 * progress))
            .rotationEffect(.degrees(sin(progress * .pi * 2) * 12))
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

/// One white key: a soft gradient face with its accent colour as a bar and a note name. Lit, it
/// fills with that colour and glows; wrong is red with a cross, expected green with a tick.
private struct PianoKeyView: View {
    enum Mode: Equatable { case idle, lit, wrong, expected }

    let key: Int
    let mode: Mode
    let celebrate: Bool

    var body: some View {
        let accent = PianoPalette.color(key)
        let tint: Color = mode == .wrong ? Theme.failure : (mode == .expected ? Theme.success : accent)
        let isOn = mode != .idle || celebrate
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 4, bottomLeadingRadius: 10,
            bottomTrailingRadius: 10, topTrailingRadius: 4,
            style: .continuous
        )
        ZStack(alignment: .bottom) {
            shape.fill(LinearGradient(colors: [Color(white: 1), Color(white: 0.86)], startPoint: .top, endPoint: .bottom))
            shape.fill(LinearGradient(colors: [tint.opacity(0.45), tint], startPoint: .top, endPoint: .bottom))
                .opacity(isOn ? 1 : 0)
            // A sheen across the top of the key.
            shape.fill(
                LinearGradient(
                    colors: [Color.white.opacity(0.7), Color.white.opacity(0)],
                    startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.3)
                )
            )
            VStack(spacing: 6) {
                if mode == .wrong || mode == .expected {
                    Image(systemName: mode == .wrong ? "xmark" : "checkmark")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(Color.white)
                        .transition(.scale.combined(with: .opacity))
                }
                Text(PianoLayout.noteNames[key % PianoLayout.noteNames.count])
                    .font(.system(.footnote, design: .rounded).weight(.bold))
                    .foregroundStyle(isOn ? Color.white : accent)
                Capsule()
                    .fill(isOn ? Color.white.opacity(0.9) : accent)
                    .frame(height: 6)
                    .padding(.horizontal, 7)
            }
            .padding(.bottom, 12)
        }
        .overlay(shape.stroke(Color.black.opacity(0.12), lineWidth: 1))
        .shadow(color: isOn ? tint.opacity(0.75) : Color.black.opacity(0.2), radius: isOn ? 14 : 2, y: isOn ? 0 : 2)
        .scaleEffect(mode == .lit ? 0.97 : 1, anchor: .top)
        .offset(y: mode == .lit ? 3 : (celebrate ? -8 : 0))
        .animation(.easeOut(duration: 0.1), value: mode)
        .animation(.spring(response: 0.35, dampingFraction: 0.45).delay(Double(key) * 0.05), value: celebrate)
    }
}

/// A decorative black key (not playable).
private struct BlackKeyView: View {
    var body: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: 2, bottomLeadingRadius: 6,
            bottomTrailingRadius: 6, topTrailingRadius: 2,
            style: .continuous
        )
        shape
            .fill(LinearGradient(colors: [Color(white: 0.3), Color(white: 0.04)], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .bottom) {
                Capsule()
                    .fill(Color.white.opacity(0.16))
                    .frame(height: 4)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 5)
            }
            .shadow(color: .black.opacity(0.45), radius: 3, y: 3)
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
