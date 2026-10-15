import SwiftUI

struct StackerView: View {
    let ctx: MiniGameContext
    @State private var model: StackerModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = StackerGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: StackerModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Stack to the top") {
            VStack(spacing: 12) {
                GeometryReader { proxy in
                    let cell = floor(min(
                        proxy.size.width / CGFloat(StackerPuzzle.columns),
                        proxy.size.height / CGFloat(StackerPuzzle.rows)
                    ))
                    board(cell: cell)
                        .frame(width: cell * CGFloat(StackerPuzzle.columns), height: cell * CGFloat(StackerPuzzle.rows))
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                PressButton(title: "Drop", isEnabled: model.outcome == .playing) {
                    drop()
                }
            }
        }
        .gameLoop(running: model.isAnimating) { dt in
            model.step(dt: dt)
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private func board(cell: CGFloat) -> some View {
        Canvas { context, _ in
            let rows = StackerPuzzle.rows
            let inset = max(1.5, cell * 0.06)
            func rect(column: Double, row: Int, dy: CGFloat = 0) -> Path {
                let origin = CGPoint(x: CGFloat(column) * cell, y: CGFloat(rows - 1 - row) * cell + dy)
                return Path(
                    roundedRect: CGRect(origin: origin, size: CGSize(width: cell, height: cell)).insetBy(dx: inset, dy: inset),
                    cornerRadius: cell * 0.18
                )
            }

            // Empty grid, with the goal row tinted.
            for row in 0..<rows {
                for column in 0..<StackerPuzzle.columns {
                    let color = row == rows - 1 ? Theme.success.opacity(0.18) : Theme.surface
                    context.fill(rect(column: Double(column), row: row), with: .color(color))
                }
            }

            for (row, segment) in model.placed.enumerated() {
                for column in segment.left...segment.right {
                    context.fill(rect(column: Double(column), row: row), with: .color(Theme.accent))
                }
            }

            if model.outcome == .playing {
                let segment = model.current
                for column in segment.left...segment.right {
                    context.fill(rect(column: Double(column), row: model.row), with: .color(Theme.warning))
                }
            }

            for piece in model.trimmed {
                let progress = piece.age / StackerModel.trimLifetime
                let drop = CGFloat(progress * progress) * cell * 3
                context.fill(
                    rect(column: Double(piece.column), row: piece.row, dy: drop),
                    with: .color(Theme.failure.opacity(1 - progress))
                )
            }
        }
    }

    private func drop() {
        guard let result = model.drop() else { return }
        if result.trimmed > 0 { Haptics.thud() }
    }

    private func report(_ outcome: StackerModel.Outcome) {
        guard !reported, outcome != .playing else { return }
        reported = true
        let result: MiniGameResult = outcome == .won ? .success : .failure
        // A short beat so the final drop is visible before the result card.
        Task {
            try? await Task.sleep(for: .seconds(0.4))
            ctx.finish(result)
        }
    }
}
