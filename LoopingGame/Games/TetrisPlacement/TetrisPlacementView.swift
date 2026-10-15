import SwiftUI

struct TetrisPlacementView: View {
    let ctx: MiniGameContext
    @State private var model: TetrisPlacementModel
    @State private var reported = false

    /// Queue column width, in board cells.
    private static let queueColumns: CGFloat = 2.6
    private static let queueSpacing: CGFloat = 8

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = TetrisPlacementGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: TetrisPlacementModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Clear \(model.puzzle.requiredLines) lines") {
            VStack(spacing: 12) {
                linesProgress
                GeometryReader { proxy in
                    let cell = floor(min(
                        (proxy.size.width - Self.queueSpacing) / (CGFloat(TetrisPuzzle.width) + Self.queueColumns),
                        proxy.size.height / CGFloat(TetrisPuzzle.height)
                    ))
                    HStack(alignment: .top, spacing: Self.queueSpacing) {
                        board(cell: cell)
                            .frame(width: cell * CGFloat(TetrisPuzzle.width), height: cell * CGFloat(TetrisPuzzle.height))
                        queue(cell: cell)
                            .frame(width: cell * Self.queueColumns, height: cell * CGFloat(TetrisPuzzle.height))
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                }
                PressButton(title: "Drop", isEnabled: model.outcome == .playing && model.phase == .aiming) {
                    model.drop()
                }
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in
            let before = model.pieceIndex
            model.step(dt: dt)
            if model.pieceIndex != before || model.outcome != .playing { Haptics.thud() }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// One pip per required line, filled as lines are cleared.
    private var linesProgress: some View {
        HStack(spacing: 8) {
            ForEach(0..<model.puzzle.requiredLines, id: \.self) { index in
                Capsule()
                    .fill(index < model.linesCleared ? Theme.success : Theme.surfaceStrong)
                    .frame(width: 28, height: 8)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.linesCleared)
    }

    // MARK: - Drawing

    private func board(cell: CGFloat) -> some View {
        Canvas { context, size in
            let height = TetrisPuzzle.height
            let inset = max(1, cell * 0.06)
            func rect(_ x: Int, _ y: Double) -> CGRect {
                CGRect(
                    x: CGFloat(x) * cell,
                    y: (CGFloat(height) - 1 - CGFloat(y)) * cell,
                    width: cell, height: cell
                ).insetBy(dx: inset, dy: inset)
            }
            func fill(_ x: Int, _ y: Double, _ color: Color) {
                context.fill(Path(roundedRect: rect(x, y), cornerRadius: cell * 0.15), with: .color(color))
            }

            // Well background (playable rows only); the spawn zone stays open.
            let wellTop = CGFloat(height - TetrisPuzzle.dangerRow) * cell
            context.fill(
                Path(roundedRect: CGRect(x: 0, y: wellTop, width: size.width, height: size.height - wellTop), cornerRadius: 6),
                with: .color(Theme.surface)
            )

            for y in 0..<height {
                for x in 0..<TetrisPuzzle.width {
                    if let tile = model.board[x, y] { fill(x, Double(y), Self.color(tile)) }
                }
            }

            // Danger line.
            var line = Path()
            line.move(to: CGPoint(x: 0, y: wellTop))
            line.addLine(to: CGPoint(x: size.width, y: wellTop))
            context.stroke(line, with: .color(Theme.failure), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))

            guard let piece = model.current, model.outcome == .playing else { return }
            let color = Self.color(piece.tile)

            for cellOffset in piece.cells {
                fill(model.x + cellOffset.x, model.pieceY + Double(cellOffset.y), color)
            }
        }
    }

    private func queue(cell: CGFloat) -> some View {
        Canvas { context, size in
            let mini = cell * 0.55
            var top: CGFloat = 0
            for piece in model.upcoming {
                let pieceWidth = CGFloat(piece.width) * mini
                let left = (size.width - pieceWidth) / 2
                for offset in piece.cells {
                    let r = CGRect(
                        x: left + CGFloat(offset.x) * mini,
                        y: top + CGFloat(piece.height - 1 - offset.y) * mini,
                        width: mini, height: mini
                    ).insetBy(dx: 1, dy: 1)
                    context.fill(Path(roundedRect: r, cornerRadius: mini * 0.15), with: .color(Self.color(piece.tile)))
                }
                top += CGFloat(piece.height) * mini + mini
            }
        }
        .padding(.top, cell * 0.5)
    }

    static func color(_ tile: TetrisTile) -> Color {
        switch tile {
        case .garbage: Color.gray.opacity(0.5)
        case .i: .cyan
        case .o: .yellow
        case .t: .purple
        case .s: .green
        case .z: .red
        case .l: .orange
        case .j: .blue
        }
    }

    private func report(_ outcome: TetrisPlacementModel.Outcome) {
        guard !reported, outcome != .playing else { return }
        reported = true
        let result: MiniGameResult = outcome == .won ? .success : .failure
        Task {
            try? await Task.sleep(for: .seconds(0.4))
            ctx.finish(result)
        }
    }
}
