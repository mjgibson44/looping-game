import SwiftUI

struct StackerView: View {
    let ctx: MiniGameContext
    @State private var model: StackerModel
    @State private var reported = false
    /// Infinite: the lowest row on screen as drawn. It eases towards `model.visibleBottom`, so the
    /// tower slides down as it grows instead of jumping a row.
    @State private var shownBottom: Double = 0

    /// Space between the play field and the edge of the play area.
    private static let bezel: CGFloat = 6
    private static let hintHeight: CGFloat = 22
    /// Infinite: every this many rows is drawn a shade darker...
    private static let bandEvery = 5
    /// ...and every this many rows has its height marked at the side.
    private static let heightMarkEvery = 10

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = StackerGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: StackerModel(puzzle: puzzle, rules: ctx.rules))
    }

    /// The "+3" perfect-run hint is only shown where bonuses are paid.
    private var showsHint: Bool { ctx.rules.bonuses && !ctx.rules.infinite }

    var body: some View {
        MiniGameScaffold(headline: ctx.rules.infinite ? "Keep stacking" : "Stack to the top") {
            // The board is as big as fits above a button of the minimum height; the button fills the rest.
            GeometryReader { proxy in
                let bezel = Self.bezel
                let hint = showsHint ? Self.hintHeight + 8 : 0
                let cell = floor(min(
                    (proxy.size.width - bezel * 2) / CGFloat(StackerPuzzle.columns),
                    (proxy.size.height - PressButton.minHeight - 12 - bezel * 2 - hint) / CGFloat(StackerPuzzle.rows)
                ))
                VStack(spacing: 12) {
                    VStack(spacing: 8) {
                        board(cell: cell)
                            .frame(width: cell * CGFloat(StackerPuzzle.columns), height: cell * CGFloat(StackerPuzzle.rows))
                            .clipped()
                            .padding(bezel)
                            .background(RoundedRectangle(cornerRadius: Theme.cornerRadius).fill(Theme.surface))
                            .miniGamePlayArea()
                        if showsHint { perfectHint }
                    }
                    .frame(width: proxy.size.width)
                    PressButton(title: "Drop", isEnabled: model.outcome == .playing, fillsHeight: true) {
                        drop()
                    }
                }
            }
        }
        .gameLoop(running: model.isAnimating) { dt in
            model.step(dt: dt)
            let target = Double(model.visibleBottom)
            shownBottom = abs(target - shownBottom) < 0.001 ? target : shownBottom + (target - shownBottom) * min(1, dt * 10)
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
        .onChange(of: model.score) { _, score in
            if ctx.rules.infinite { ctx.progress(score) }
        }
    }

    /// The perfect-run bonus on offer: shown until a drop trims a cell.
    private var perfectHint: some View {
        Label("+\(Int(StackerModel.perfectBonus))", systemImage: "star.fill")
            .font(.system(.subheadline, design: .rounded).weight(.heavy))
            .foregroundStyle(Theme.warning)
            .frame(height: Self.hintHeight)
            .opacity(model.isPerfect ? 1 : 0)
            .animation(.easeOut(duration: 0.25), value: model.isPerfect)
    }

    private func board(cell: CGFloat) -> some View {
        Canvas { context, size in draw(in: &context, size: size, cell: cell) }
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize, cell: CGFloat) {
        let rows = StackerPuzzle.rows
        let columns = StackerPuzzle.columns
        // Infinite scrolls the tower: `bottom` is the lowest row on screen, fractional while it slides.
        let bottom = model.infinite ? shownBottom : 0
        let firstRow = Int(bottom.rounded(.down))
        func cellRect(column: Int, row: Int) -> CGRect {
            CGRect(x: CGFloat(column) * cell, y: CGFloat(Double(rows - 1) - (Double(row) - bottom)) * cell,
                   width: cell, height: cell)
        }

        // Empty cells, with the goal row tinted (there's no goal in Infinite). One extra row is drawn
        // while the tower slides.
        var slots = Path()
        var goalSlots = Path()
        for row in firstRow...(firstRow + rows) {
            for column in 0..<columns {
                let slot = blockPath(center: center(cellRect(column: column, row: row)), cell: cell)
                if row == rows - 1 && !model.infinite { goalSlots.addPath(slot) } else { slots.addPath(slot) }
            }
        }
        context.fill(slots, with: .color(Theme.surfaceStrong))
        context.fill(goalSlots, with: .color(Theme.success.opacity(0.3)))

        // Infinite: the height every `heightMarkEvery` rows, under the blocks, so it climbs with the tower.
        if model.infinite {
            for row in firstRow...(firstRow + rows) where row > 0 && (row + 1) % Self.heightMarkEvery == 0 {
                let rect = cellRect(column: columns - 1, row: row)
                context.draw(
                    Text("\(row + 1)")
                        .font(.system(size: cell * 0.42, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.mutedInk),
                    at: center(rect)
                )
            }
        }

        // Placed blocks (all green once it's won), then the moving row. In Infinite every
        // `bandEvery`th row is a shade darker, so the rows can be seen moving down as it scrolls.
        let won = model.outcome == .won
        var placed = Path()
        var banded = Path()
        for (row, segment) in model.placed.enumerated() where row >= firstRow {
            let isBand = model.infinite && (row + 1) % Self.bandEvery == 0
            for column in segment.left...segment.right {
                let block = blockPath(center: center(cellRect(column: column, row: row)), cell: cell)
                if isBand { banded.addPath(block) } else { placed.addPath(block) }
            }
        }
        context.fill(placed, with: .color(won ? Theme.success : Theme.accent.opacity(0.55)))
        context.fill(banded, with: .color(Theme.accent.opacity(0.85)))

        if model.outcome == .playing {
            let segment = model.current
            var mover = Path()
            for column in segment.left...segment.right {
                mover.addPath(blockPath(center: center(cellRect(column: column, row: model.row)), cell: cell))
            }
            context.fill(mover, with: .color(Theme.accent))
        }

        // Trimmed cells fall away from the tower and fade.
        for piece in model.trimmed where piece.row >= firstRow {
            let progress = CGFloat(piece.age / StackerModel.trimLifetime)
            let away: CGFloat
            if piece.row < model.placed.count {
                away = piece.column < model.placed[piece.row].left ? -1 : 1
            } else {
                away = piece.column < columns / 2 ? -1 : 1
            }
            let rect = cellRect(column: piece.column, row: piece.row)
            let drop = progress * progress * cell * 3
            let drift = away * progress * cell * 0.6
            var layer = context
            layer.opacity = Double(1 - progress)
            layer.translateBy(x: rect.midX + drift, y: rect.midY + drop)
            layer.rotate(by: .radians(Double(away * progress) * 0.9))
            layer.fill(blockPath(center: .zero, cell: cell), with: .color(Theme.failure))
        }
    }

    private func center(_ rect: CGRect) -> CGPoint { CGPoint(x: rect.midX, y: rect.midY) }

    /// A flat rounded square filling one cell, centred on `center`.
    private func blockPath(center: CGPoint, cell: CGFloat) -> Path {
        let inset = max(1.5, cell * 0.06)
        let side = cell - inset * 2
        return Path(roundedRect: CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side),
                    cornerRadius: cell * 0.18)
    }

    private func drop() {
        guard let result = model.drop() else { return }
        if result.trimmed > 0 { Haptics.thud() }
    }

    private func report(_ outcome: StackerModel.Outcome) {
        guard !reported, outcome != .playing else { return }
        reported = true
        if model.ranOff { Haptics.thud() }
        // Infinite never ends in a win.
        let result: MiniGameResult = outcome == .won && !ctx.rules.infinite ? .success : .failure
        // A perfect stack's bonus lands the moment the last row does.
        if ctx.rules.bonuses, model.earnedBonus > 0 { ctx.bonus(model.earnedBonus) }
        // A short beat so the final drop is visible before the result card.
        Task {
            try? await Task.sleep(for: .seconds(0.4))
            if ctx.rules.scored { ctx.score(model.quality) }
            ctx.finish(result)
        }
    }
}
