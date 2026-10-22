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
                VStack(spacing: 12) {
                    HStack(spacing: 18) {
                        movesLeft
                        if ctx.rules.bonuses || ctx.rules.scored { par }
                    }
                    .miniGamePlayArea()
                    Canvas { context, size in draw(in: &context, size: size) }
                        .aspectRatio(Double(model.puzzle.columns) / Double(model.puzzle.rows), contentMode: .fit)
                }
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

    /// The fewest moves that reach the flag, and the bonus for matching it (just the par in a Points
    /// duel, where it means full marks for moves). Greys out once it's out of reach.
    private var par: some View {
        let bonus = ctx.rules.bonuses ? " · +\(Int(PathfinderModel.parBonus))s" : ""
        return Label("Par \(model.puzzle.shortest)\(bonus)", systemImage: "star.fill")
            .font(.headline)
            .foregroundStyle(model.canMakePar ? Theme.warning : Theme.mutedInk.opacity(0.5))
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
        if ctx.rules.bonuses, model.madePar { ctx.bonus(PathfinderModel.parBonus) }
        let quality = model.quality
        Task {
            try? await Task.sleep(for: .milliseconds(outcome == .lost ? 500 : 200))
            if ctx.rules.scored { ctx.score(quality) }
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let puzzle = model.puzzle
        let s = min(size.width / CGFloat(puzzle.columns), size.height / CGFloat(puzzle.rows))
        let boardSize = CGSize(width: s * CGFloat(puzzle.columns), height: s * CGFloat(puzzle.rows))
        let origin = CGPoint(x: (size.width - boardSize.width) / 2, y: (size.height - boardSize.height) / 2)
        func rect(_ cell: PathfinderPuzzle.Cell, inset: CGFloat = 0) -> CGRect {
            CGRect(x: origin.x + CGFloat(cell.column) * s, y: origin.y + CGFloat(cell.row) * s, width: s, height: s)
                .insetBy(dx: inset, dy: inset)
        }
        func center(_ cell: PathfinderPuzzle.Cell) -> CGPoint { CGPoint(x: rect(cell).midX, y: rect(cell).midY) }

        // The play area.
        context.fill(Path(roundedRect: CGRect(origin: origin, size: boardSize), cornerRadius: Theme.cornerRadius),
                     with: .color(Theme.surface))

        // Cells: open ground, rocks and the goal.
        let gap = max(2, s * 0.05)
        let corner = s * 0.2
        for row in 0..<puzzle.rows {
            for column in 0..<puzzle.columns {
                let cell = PathfinderPuzzle.Cell(column: column, row: row)
                let fill: Color = if cell == model.crashCell {
                    Theme.failure
                } else if puzzle.isBlocked(cell) {
                    Theme.ink
                } else if cell == puzzle.goal {
                    Theme.success.opacity(0.3)
                } else {
                    Theme.surfaceStrong
                }
                context.fill(Path(roundedRect: rect(cell, inset: gap), cornerRadius: corner), with: .color(fill))
            }
        }
        var flag = context.resolve(Image(systemName: "flag.fill"))
        flag.shading = .color(Theme.success)
        context.draw(flag, in: rect(puzzle.goal, inset: s * 0.26))

        // Walking off the board: a red bar along the edge the player bumped into.
        if let crash = model.crashCell, !puzzle.contains(crash) {
            let tile = rect(model.cell, inset: gap)
            let (a, b): (CGPoint, CGPoint) = switch model.heading {
            case .up: (CGPoint(x: tile.minX + corner, y: tile.minY), CGPoint(x: tile.maxX - corner, y: tile.minY))
            case .down: (CGPoint(x: tile.minX + corner, y: tile.maxY), CGPoint(x: tile.maxX - corner, y: tile.maxY))
            case .left: (CGPoint(x: tile.minX, y: tile.minY + corner), CGPoint(x: tile.minX, y: tile.maxY - corner))
            case .right: (CGPoint(x: tile.maxX, y: tile.minY + corner), CGPoint(x: tile.maxX, y: tile.maxY - corner))
            }
            var edge = Path()
            edge.move(to: a)
            edge.addLine(to: b)
            context.stroke(edge, with: .color(Theme.failure), style: StrokeStyle(lineWidth: max(3, s * 0.08), lineCap: .round))
        }

        // The player: a disc with a small arrow pointing the way it faces.
        let c = center(model.cell)
        let angle: Double = switch model.heading {
        case .up: -Double.pi / 2
        case .right: 0
        case .down: Double.pi / 2
        case .left: Double.pi
        }
        let r = s * 0.32
        context.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                     with: .color(model.loss == .crashed ? Theme.failure : Theme.accent))
        func point(_ a: Double, _ length: CGFloat) -> CGPoint {
            CGPoint(x: c.x + CGFloat(cos(a)) * length, y: c.y + CGFloat(sin(a)) * length)
        }
        var arrow = Path()
        arrow.move(to: point(angle, r * 0.62))
        arrow.addLine(to: point(angle + 2.4, r * 0.55))
        arrow.addLine(to: point(angle + Double.pi, r * 0.15))
        arrow.addLine(to: point(angle - 2.4, r * 0.55))
        arrow.closeSubpath()
        context.fill(arrow, with: .color(.white))
    }
}
