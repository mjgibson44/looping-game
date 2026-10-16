import SwiftUI

struct PathfinderView: View {
    let ctx: MiniGameContext
    @State private var model: PathfinderModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: PathfinderModel(puzzle: PathfinderGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
    }

    var body: some View {
        MiniGameScaffold(headline: "Reach the flag") {
            VStack(spacing: 12) {
                movesLeft
                Canvas { context, size in draw(in: &context, size: size) }
                    .aspectRatio(Double(model.puzzle.columns) / Double(model.puzzle.rows), contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 10) {
                    moveButton(.left, systemImage: "arrow.turn.up.left", label: "Left")
                    moveButton(.forward, systemImage: "arrow.up", label: "Forward")
                    moveButton(.right, systemImage: "arrow.turn.up.right", label: "Right")
                }
            }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private var movesLeft: some View {
        let low = model.movesLeft <= 2 && model.outcome == .playing
        return Label("\(model.movesLeft) moves left", systemImage: "figure.walk")
            .font(.headline)
            .foregroundStyle(low ? Theme.failure : Theme.mutedInk)
            .contentTransition(.numericText())
    }

    private func moveButton(_ move: PathfinderMove, systemImage: String, label: String) -> some View {
        PressButton(title: "", systemImage: systemImage, isEnabled: model.outcome == .playing,
                    onPress: { model.move(move) })
            .accessibilityLabel(label)
    }

    private func report(_ outcome: PathfinderModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if outcome == .lost { Haptics.thud() }
        Task {
            try? await Task.sleep(for: .milliseconds(outcome == .lost ? 500 : 200))
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let puzzle = model.puzzle
        let s = min(size.width / CGFloat(puzzle.columns), size.height / CGFloat(puzzle.rows))
        let origin = CGPoint(x: (size.width - s * CGFloat(puzzle.columns)) / 2, y: (size.height - s * CGFloat(puzzle.rows)) / 2)
        func rect(_ cell: PathfinderPuzzle.Cell, inset: CGFloat = 0) -> CGRect {
            CGRect(x: origin.x + CGFloat(cell.column) * s, y: origin.y + CGFloat(cell.row) * s, width: s, height: s)
                .insetBy(dx: inset, dy: inset)
        }
        func center(_ cell: PathfinderPuzzle.Cell) -> CGPoint { CGPoint(x: rect(cell).midX, y: rect(cell).midY) }

        for row in 0..<puzzle.rows {
            for column in 0..<puzzle.columns {
                let cell = PathfinderPuzzle.Cell(column: column, row: row)
                let isRock = puzzle.isBlocked(cell)
                let isCrash = cell == model.crashCell
                let fill: Color = isCrash ? Theme.failure : isRock ? Theme.mutedInk.opacity(0.55) : Theme.surface
                context.fill(Path(roundedRect: rect(cell, inset: 2), cornerRadius: s * 0.18), with: .color(fill))
            }
        }

        // The goal.
        context.fill(Path(roundedRect: rect(puzzle.goal, inset: 2), cornerRadius: s * 0.18),
                     with: .color(Theme.success.opacity(0.35)))
        var flag = context.resolve(Image(systemName: "flag.fill"))
        flag.shading = .color(Theme.success)
        context.draw(flag, in: rect(puzzle.goal, inset: s * 0.24))

        // Trail.
        if model.trail.count > 1 {
            var trail = Path()
            trail.move(to: center(model.trail[0]))
            for cell in model.trail.dropFirst() { trail.addLine(to: center(cell)) }
            context.stroke(trail, with: .color(Theme.accent.opacity(0.35)),
                           style: StrokeStyle(lineWidth: s * 0.12, lineCap: .round, lineJoin: .round))
        }

        // The player: an arrow pointing the way it faces.
        let c = center(model.cell)
        let angle: Double = switch model.heading {
        case .up: -Double.pi / 2
        case .right: 0
        case .down: Double.pi / 2
        case .left: Double.pi
        }
        func point(_ a: Double, _ r: CGFloat) -> CGPoint { CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r) }
        var arrow = Path()
        arrow.move(to: point(angle, s * 0.36))
        arrow.addLine(to: point(angle + 2.4, s * 0.32))
        arrow.addLine(to: point(angle + Double.pi, s * 0.12))
        arrow.addLine(to: point(angle - 2.4, s * 0.32))
        arrow.closeSubpath()
        context.fill(arrow, with: .color(model.loss == .crashed ? Theme.failure : Theme.accent))
    }
}
