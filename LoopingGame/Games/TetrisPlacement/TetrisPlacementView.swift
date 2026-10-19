import SwiftUI

struct TetrisPlacementView: View {
    let ctx: MiniGameContext
    @State private var model: TetrisPlacementModel
    @State private var reported = false

    /// Queue column width, in board cells.
    private static let queueColumns: CGFloat = 2.6
    private static let queueSpacing: CGFloat = 8
    private static let progressHeight: CGFloat = 8

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = TetrisPlacementGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: TetrisPlacementModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Clear \(model.puzzle.requiredLines) lines") {
            VStack(spacing: 12) {
                GeometryReader { proxy in
                    let cell = floor(min(
                        (proxy.size.width - Self.queueSpacing) / (CGFloat(TetrisPuzzle.width) + Self.queueColumns),
                        (proxy.size.height - Self.progressHeight - 12) / CGFloat(TetrisPuzzle.height)
                    ))
                    VStack(spacing: 12) {
                        linesProgress
                            .miniGamePlayArea()
                        HStack(alignment: .top, spacing: Self.queueSpacing) {
                            board(cell: cell)
                                .frame(width: cell * CGFloat(TetrisPuzzle.width), height: cell * CGFloat(TetrisPuzzle.height))
                            queue(cell: cell)
                                .frame(width: cell * Self.queueColumns, height: cell * CGFloat(TetrisPuzzle.height))
                        }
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
                    .frame(width: 28, height: Self.progressHeight)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.linesCleared)
    }

    // MARK: - Drawing

    private func board(cell: CGFloat) -> some View {
        Canvas { context, size in drawBoard(in: &context, size: size, cell: cell) }
    }

    private func drawBoard(in context: inout GraphicsContext, size: CGSize, cell: CGFloat) {
        let height = TetrisPuzzle.height
        let inset = max(1, cell * 0.06)
        func rect(_ x: Int, _ y: Double) -> CGRect {
            CGRect(
                x: CGFloat(x) * cell,
                y: (CGFloat(height) - 1 - CGFloat(y)) * cell,
                width: cell, height: cell
            ).insetBy(dx: inset, dy: inset)
        }
        func block(_ r: CGRect) -> Path { Path(roundedRect: r, cornerRadius: r.width * 0.18) }

        // Well (playable rows only); the spawn zone stays open.
        let wellTop = CGFloat(height - TetrisPuzzle.dangerRow) * cell
        let wellRect = CGRect(x: 0, y: wellTop, width: size.width, height: size.height - wellTop)
        context.fill(Path(roundedRect: wellRect, cornerRadius: 6), with: .color(Theme.surface))

        // Locked blocks.
        var locked = Path()
        for y in 0..<height {
            for x in 0..<TetrisPuzzle.width where model.board[x, y] != nil {
                locked.addPath(block(rect(x, Double(y))))
            }
        }
        context.fill(locked, with: .color(Theme.mutedInk.opacity(0.5)))

        // Danger line.
        var line = Path()
        line.move(to: CGPoint(x: 0, y: wellTop))
        line.addLine(to: CGPoint(x: size.width, y: wellTop))
        context.stroke(line, with: .color(Theme.failure), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))

        guard let piece = model.current, model.outcome == .playing else { return }

        // Ghost: where the piece lands if dropped now, with a faint guide down to it.
        if let ghostY = model.ghostY {
            var ghost = Path()
            for cellOffset in piece.cells {
                ghost.addPath(block(rect(model.x + cellOffset.x, Double(ghostY + cellOffset.y))))
            }
            var guide = Path()
            for dx in 0..<piece.width {
                let span = piece.columnSpan(dx)
                let x = (CGFloat(model.x + dx) + 0.5) * cell
                guide.move(to: CGPoint(x: x, y: rect(0, model.pieceY + Double(span.bottom)).maxY + inset))
                guide.addLine(to: CGPoint(x: x, y: rect(0, Double(ghostY + span.top)).minY - inset))
            }
            context.stroke(guide, with: .color(Theme.mutedInk.opacity(0.5)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
            context.fill(ghost, with: .color(Theme.accent.opacity(0.28)))
            // A hairline edge keeps it as clear on a dark well as on a light one.
            context.stroke(ghost, with: .color(Theme.accent.opacity(0.7)), lineWidth: 1.5)
        }

        var active = Path()
        for cellOffset in piece.cells {
            active.addPath(block(rect(model.x + cellOffset.x, model.pieceY + Double(cellOffset.y))))
        }
        context.fill(active, with: .color(Theme.accent))
    }

    private func queue(cell: CGFloat) -> some View {
        let mini = cell * 0.55
        let contentHeight = model.upcoming.reduce(CGFloat(0)) { total, piece in
            total + CGFloat(piece.height) * mini + mini
        }
        return VStack(spacing: cell * 0.25) {
            Text("NEXT")
                .font(.system(size: max(9, cell * 0.36), weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.mutedInk)
            Canvas { context, size in
                var blocks = Path()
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
                        blocks.addPath(Path(roundedRect: r, cornerRadius: r.width * 0.18))
                    }
                    top += CGFloat(piece.height) * mini + mini
                }
                context.fill(blocks, with: .color(Theme.ink.opacity(0.75)))
            }
            .frame(height: contentHeight)
        }
        .padding(.top, cell * 0.3)
        .frame(maxWidth: .infinity)
        .card(cornerRadius: 10)
        .frame(maxHeight: .infinity, alignment: .top)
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
