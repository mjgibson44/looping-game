import SwiftUI
import UIKit

struct GridMemoryView: View {
    let ctx: MiniGameContext
    @State private var model: GridMemoryModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: GridMemoryModel(puzzle: GridMemoryGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var isStudying: Bool { model.phase == .studying }
    private var size: Int { model.puzzle.size }
    /// Gap between tiles, as a fraction of the board side.
    private var spacingFraction: CGFloat { size <= 4 ? 0.028 : 0.024 }

    var body: some View {
        MiniGameScaffold(headline: isStudying ? "Memorize the tiles" : "Tap them all") {
            VStack(spacing: 16) {
                studyBar
                GeometryReader { proxy in
                    let side = min(proxy.size.width, proxy.size.height)
                    board(side: side)
                        .frame(width: side, height: side)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                progressPips
            }
        }
        .gameLoop(running: isStudying) { dt in model.step(dt: dt) }
        .onChange(of: model.phase) { _, phase in
            if phase == .recall { Sound.play(.whoosh) }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
        .sensoryFeedback(.impact(weight: .light), trigger: model.found.count)
    }

    // MARK: - Board

    private func board(side: CGFloat) -> some View {
        let padding = side * 0.035
        let inner = side - padding * 2
        let spacing = inner * spacingFraction
        let tile = (inner - spacing * CGFloat(size - 1)) / CGFloat(size)
        let won = model.outcome == .won

        return VStack(spacing: spacing) {
            ForEach(0..<size, id: \.self) { row in
                HStack(spacing: spacing) {
                    ForEach(0..<size, id: \.self) { column in
                        let index = row * size + column
                        GridMemoryTile(
                            state: model.state(of: index),
                            celebrating: won,
                            side: tile,
                            revealDelay: Double(row + column) * 0.035
                        )
                        .accessibilityElement()
                        .accessibilityLabel("Row \(row + 1), column \(column + 1)")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { handleTap(index) }
                    }
                }
            }
        }
        .padding(padding)
        .background(GridMemoryStyle.tray(cornerRadius: side * 0.07))
        .overlay(
            // Raw UIKit touches, so a tile reacts the moment a finger lands.
            GridMemoryTouchSurface { point in
                let pitch = tile + spacing
                let column = Int(((point.x - padding + spacing / 2) / pitch).rounded(.down))
                let row = Int(((point.y - padding + spacing / 2) / pitch).rounded(.down))
                guard (0..<size).contains(column), (0..<size).contains(row) else { return }
                handleTap(row * size + column)
            }
            .allowsHitTesting(model.phase == .recall && model.outcome == .playing)
            .accessibilityHidden(true)
        )
    }

    private func handleTap(_ index: Int) {
        switch model.tap(index) {
        case .found: Sound.play(.pop)
        case .wrong, .repeated, .ignored: break  // a wrong tap thuds in `report`
        }
    }

    // MARK: - Study bar and progress

    /// Study time left. Fades out once the tiles flip over.
    private var studyBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceStrong)
                Capsule()
                    .fill(GridMemoryStyle.litGradient)
                    .frame(width: max(proxy.size.height, proxy.size.width * model.studyRemainingFraction))
                    .shadow(color: GridMemoryStyle.glow.opacity(0.6), radius: 5)
            }
        }
        .frame(height: 6)
        .opacity(isStudying ? 1 : 0)
        .animation(.easeOut(duration: 0.25), value: isStudying)
    }

    /// One pip per lit tile, filling as they're found.
    private var progressPips: some View {
        HStack(spacing: 8) {
            ForEach(0..<model.puzzle.lit.count, id: \.self) { index in
                let filled = index < model.found.count
                Circle()
                    .fill(filled ? AnyShapeStyle(GridMemoryStyle.litGradient) : AnyShapeStyle(Theme.surfaceStrong))
                    .frame(width: 11, height: 11)
                    .shadow(color: filled ? GridMemoryStyle.glow.opacity(0.7) : .clear, radius: 4)
                    .scaleEffect(filled ? 1.15 : 1)
                    .animation(.spring(response: 0.3, dampingFraction: 0.5), value: filled)
            }
        }
        .frame(height: 14)
        .opacity(isStudying ? 0.45 : 1)
        .animation(.easeOut(duration: 0.25), value: isStudying)
        .accessibilityElement()
        .accessibilityLabel("\(model.found.count) of \(model.puzzle.lit.count) found")
    }

    private func report(_ outcome: GridMemoryModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if outcome == .lost { Haptics.thud() }
        Task {
            // Long enough to see the found tiles celebrate, or the wrong and missed tiles.
            try? await Task.sleep(for: .milliseconds(outcome == .lost ? 900 : 400))
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }
}

// MARK: - Tile

/// A tile that flips between its face-down side and a face-up side whose look depends on the state.
/// The flip is two half turns (down side out to 90°, then the up side in from −90°), so each side is
/// only ever seen the right way round.
private struct GridMemoryTile: View {
    let state: GridMemoryModel.TileState
    let celebrating: Bool
    let side: CGFloat
    /// Extra delay before flipping up, used to ripple the missed tiles in after a loss.
    let revealDelay: Double

    private let half = 0.11
    private var isUp: Bool { state != .hidden }
    private var cornerRadius: CGFloat { side * 0.2 }

    var body: some View {
        let delay = state == .missed ? revealDelay : 0
        let shake: [CGFloat] = [0, -7, 6, -4, 2]
        ZStack {
            downFace
                .rotation3DEffect(.degrees(isUp ? 90 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
                .animation(isUp ? Animation.easeIn(duration: half).delay(delay) : Animation.easeOut(duration: half).delay(half), value: isUp)
            upFace
                .animation(.easeOut(duration: 0.3), value: celebrating)
                .animation(nil, value: state)
                .rotation3DEffect(.degrees(isUp ? 0 : -90), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
                .animation(isUp ? Animation.easeOut(duration: half).delay(delay + half) : Animation.easeIn(duration: half), value: isUp)
            burstRing
        }
        .frame(width: side, height: side)
        // A quick pop when a tile is found.
        .phaseAnimator([0, 1, 2], trigger: state == .found) { content, phase in
            content.scaleEffect(phase == 1 ? 1.1 : 1)
        } animation: { phase in
            phase == 1 ? Animation.spring(response: 0.18, dampingFraction: 0.5) : Animation.spring(response: 0.3, dampingFraction: 0.6)
        }
        // A shake on the wrong tile.
        .phaseAnimator([0, 1, 2, 3, 4], trigger: state == .wrong) { content, phase in
            content.offset(x: shake[phase])
        } animation: { _ in
            Animation.linear(duration: 0.06)
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var downFace: some View {
        shape
            .fill(GridMemoryStyle.downGradient)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            )
            .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
    }

    @ViewBuilder
    private var upFace: some View {
        switch state {
        case .hidden, .lit:
            // `.hidden` only shows mid-flip, as the lit side turns away after studying.
            litFace(symbol: nil)
        case .found:
            litFace(symbol: "checkmark", success: celebrating)
        case .wrong:
            shape
                .fill(GridMemoryStyle.wrongGradient)
                .overlay(symbol("xmark", color: .white))
                .shadow(color: Theme.failure.opacity(0.6), radius: 10)
        case .missed:
            shape
                .fill(GridMemoryStyle.glow.opacity(0.18))
                .overlay(
                    shape.strokeBorder(
                        GridMemoryStyle.litGradient,
                        style: StrokeStyle(lineWidth: max(2, side * 0.05), dash: [side * 0.12, side * 0.08])
                    )
                )
                .overlay(symbol("eye.fill", color: GridMemoryStyle.glow).opacity(0.75))
        }
    }

    private func litFace(symbol name: String?, success: Bool = false) -> some View {
        shape
            .fill(success ? GridMemoryStyle.successGradient : GridMemoryStyle.litGradient)
            .overlay(
                // A soft highlight across the top for a lit, glassy look.
                shape
                    .fill(LinearGradient(colors: [.white.opacity(0.4), .white.opacity(0)], startPoint: .top, endPoint: .center))
                    .padding(side * 0.06)
            )
            .overlay {
                if let name { symbol(name, color: .white) }
            }
            .shadow(color: (success ? Theme.success : GridMemoryStyle.glow).opacity(0.65), radius: side * 0.16)
    }

    private func symbol(_ name: String, color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: side * 0.36, weight: .heavy))
            .foregroundStyle(color)
            .shadow(color: .black.opacity(0.15), radius: 1, y: 1)
    }

    /// A ring that swells out and fades when the tile is found.
    private var burstRing: some View {
        shape
            .strokeBorder(GridMemoryStyle.glow, lineWidth: 3)
            .phaseAnimator([0, 1, 2], trigger: state == .found) { content, phase in
                content
                    .scaleEffect(phase == 2 ? 1.45 : 1)
                    .opacity(phase == 1 ? 0.9 : 0)
            } animation: { phase in
                phase == 2 ? Animation.easeOut(duration: 0.45) : Animation.linear(duration: 0.01)
            }
            .allowsHitTesting(false)
    }
}

// MARK: - Style

private enum GridMemoryStyle {
    static let glow = Color.cyan

    static let litGradient = LinearGradient(
        colors: [Color(red: 0.35, green: 0.90, blue: 1.0), Color(red: 0.20, green: 0.45, blue: 1.0)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    static let successGradient = LinearGradient(
        colors: [Color(red: 0.45, green: 0.95, blue: 0.60), Color(red: 0.10, green: 0.68, blue: 0.45)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    static let wrongGradient = LinearGradient(
        colors: [Color(red: 1.0, green: 0.45, blue: 0.45), Color(red: 0.85, green: 0.12, blue: 0.25)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    /// Face-down tiles: system greys, so they adapt to light and dark mode.
    static let downGradient = LinearGradient(
        colors: [Color(.systemGray4), Color(.systemGray3)],
        startPoint: .top, endPoint: .bottom
    )

    /// The board the tiles sit on: a raised surface with a faint cyan wash and a soft shadow.
    static func tray(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return shape
            .fill(Theme.surface)
            .overlay(
                shape.fill(
                    LinearGradient(colors: [glow.opacity(0.12), .purple.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
                )
            )
            .overlay(shape.strokeBorder(.white.opacity(0.25), lineWidth: 1))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 5)
    }
}

// MARK: - Touch surface

/// A transparent view that reports where each finger lands, immediately.
private struct GridMemoryTouchSurface: UIViewRepresentable {
    let onTouch: (CGPoint) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.onTouch = onTouch
    }

    final class TouchView: UIView {
        var onTouch: (CGPoint) -> Void = { _ in }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                onTouch(touch.location(in: self))
            }
        }
    }
}
