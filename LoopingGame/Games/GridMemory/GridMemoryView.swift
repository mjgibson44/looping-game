import SwiftUI
import UIKit

struct GridMemoryView: View {
    let ctx: MiniGameContext
    @State private var model: GridMemoryModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: GridMemoryModel(puzzle: GridMemoryGenerator.make(difficulty: ctx.difficulty, rng: &rng),
                                                         untimedStudy: ctx.rules.untimedStudy))
    }

    private var isStudying: Bool { model.phase == .studying }
    private var size: Int { model.puzzle.size }
    /// Gap between tiles, as a fraction of the board side.
    private var spacingFraction: CGFloat { size <= 4 ? 0.028 : 0.024 }

    var body: some View {
        MiniGameScaffold(headline: headline, key: isStudying ? "study" : "recall") {
            GeometryReader { proxy in
                // The study bar sits on top of the board, and the headline right above both. The bar,
                // the tiles and the button below all line up along the same sides.
                let gap: CGFloat = 16
                let side = max(0, min(proxy.size.width, proxy.size.height - 6 - Self.controlsHeight - gap * 2))
                VStack(spacing: gap) {
                    // With no time limit there's nothing to count down, but the bar keeps its space.
                    studyBar
                        .opacity(ctx.rules.untimedStudy ? 0 : 1)
                        .frame(width: side)
                        .miniGamePlayArea()
                    board(side: side)
                        .frame(width: side, height: side)
                    ZStack {
                        progressPips
                        startButton
                    }
                    .frame(width: side, height: Self.controlsHeight)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .gameLoop(running: isStudying) { dt in model.step(dt: dt) }
        .onChange(of: model.phase) { _, phase in
            if phase == .recall { Sound.play(.whoosh) }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
        .sensoryFeedback(.impact(weight: .light), trigger: model.found.count)
    }

    /// Shows the tile to look for, drawn in its orange ("Memorize the ■").
    private var headline: Text {
        let tile = Text(Image(systemName: "square.fill")).foregroundStyle(Theme.accent)
        return isStudying ? Text("Memorize the \(tile)") : Text("Tap the \(tile)")
    }

    // MARK: - Board

    private static let controlsHeight: CGFloat = 40

    private func board(side: CGFloat) -> some View {
        // No margin round the tiles, so they line up with the bar and the button.
        let padding: CGFloat = 0
        let inner = side - padding * 2
        let spacing = inner * spacingFraction
        let tile = (inner - spacing * CGFloat(size - 1)) / CGFloat(size)
        let won = model.outcome == .won

        return VStack(spacing: spacing) {
            ForEach(0..<size, id: \.self) { row in
                HStack(spacing: spacing) {
                    ForEach(0..<size, id: \.self) { column in
                        let index = row * size + column
                        GridMemoryTile(state: model.state(of: index), celebrating: won, side: tile)
                        .remoteTarget(isEnabled: model.phase == .recall && model.outcome == .playing,
                                      cornerRadius: tile * 0.2) { handleTap(index) }
                        .accessibilityElement()
                        .accessibilityLabel("Row \(row + 1), column \(column + 1)")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { handleTap(index) }
                    }
                }
            }
        }
        .padding(padding)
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
                    .fill(Theme.accent)
                    .frame(width: max(proxy.size.height, proxy.size.width * model.studyRemainingFraction))
            }
        }
        .frame(height: 6)
        .opacity(isStudying ? 1 : 0)
        .animation(.easeOut(duration: 0.25), value: isStudying)
    }

    /// Ends the study time early, like Memory Sequence's "Start typing". Shown in the pips' place
    /// while studying.
    private var startButton: some View {
        Button {
            Haptics.tap()
            model.startEarly()
        } label: {
            Label("Start tapping", systemImage: "hand.tap")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 40)
        }
        .buttonStyle(.bordered)
        .tint(Theme.accent)
        .remoteTarget(isEnabled: model.isPatternVisible) {
            Haptics.tap()
            model.startEarly()
        }
        .opacity(isStudying ? 1 : 0)
        .disabled(!model.isPatternVisible)
        .animation(.easeOut(duration: 0.2), value: isStudying)
    }

    /// One pip per lit tile, filling as they're found.
    private var progressPips: some View {
        HStack(spacing: 8) {
            ForEach(0..<model.puzzle.lit.count, id: \.self) { index in
                let filled = index < model.found.count
                Circle()
                    .fill(filled ? Theme.accent : Theme.surfaceStrong)
                    .frame(width: 11, height: 11)
            }
        }
        .frame(height: 14)
        .opacity(isStudying ? 0 : 1)
        .animation(.easeOut(duration: 0.25), value: isStudying)
        .accessibilityElement()
        .accessibilityLabel("\(model.found.count) of \(model.puzzle.lit.count) found")
    }

    private func report(_ outcome: GridMemoryModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if outcome == .lost { Haptics.thud() }
        Task {
            // Long enough to see the found tiles turn green, or the wrong and missed tiles.
            try? await Task.sleep(for: .milliseconds(outcome == .lost ? 900 : 400))
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }
}

// MARK: - Tile

/// A flat tile. Empty while hidden, accent while lit or found (with a tick once found), green when
/// the board is cleared, red with a cross when tapped wrongly, and a faint accent when missed.
/// A decoy is an ink circle (black by day, white at night): a different colour, brightness and
/// shape from the orange lit tiles, so it reads apart from them with any colour vision.
private struct GridMemoryTile: View {
    let state: GridMemoryModel.TileState
    let celebrating: Bool
    let side: CGFloat

    private var fill: Color {
        switch state {
        case .hidden: Theme.surfaceStrong
        case .lit: Theme.accent
        case .decoy: Theme.ink
        case .found: celebrating ? Theme.success : Theme.accent
        case .wrong: Theme.failure
        case .missed: Theme.accent.opacity(0.3)
        }
    }

    private var symbol: String? {
        switch state {
        case .found: "checkmark"
        case .wrong: "xmark"
        case .hidden, .lit, .decoy, .missed: nil
        }
    }

    var body: some View {
        RoundedRectangle(cornerRadius: min(Theme.cornerRadius, side * 0.2), style: .continuous)
            .fill(state == .decoy ? Theme.surfaceStrong : fill)
            .overlay {
                if state == .decoy {
                    Circle().fill(fill).padding(side * 0.1)
                }
            }
            .overlay {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: side * 0.36, weight: .heavy))
                        .foregroundStyle(Theme.background)
                }
            }
            .frame(width: side, height: side)
            .animation(.easeOut(duration: 0.15), value: fill)
    }
}

// MARK: - Touch surface

/// A transparent view that reports where each finger lands, immediately.
private struct GridMemoryTouchSurface: UIViewRepresentable {
    let onTouch: (CGPoint) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        #if os(iOS)
        view.isMultipleTouchEnabled = true
        #endif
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
