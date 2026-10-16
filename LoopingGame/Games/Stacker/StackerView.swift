import SwiftUI

struct StackerView: View {
    let ctx: MiniGameContext
    @State private var model: StackerModel
    @State private var reported = false

    /// Space between the play field and the cabinet's neon frame.
    private static let bezel: CGFloat = 6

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
                    let bezel = Self.bezel
                    let cell = floor(min(
                        (proxy.size.width - bezel * 2) / CGFloat(StackerPuzzle.columns),
                        (proxy.size.height - bezel * 2) / CGFloat(StackerPuzzle.rows)
                    ))
                    board(cell: cell)
                        .frame(width: cell * CGFloat(StackerPuzzle.columns), height: cell * CGFloat(StackerPuzzle.rows))
                        .padding(bezel)
                        .background(StackerCabinet())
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
        Canvas { context, size in draw(in: &context, size: size, cell: cell) }
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize, cell: CGFloat) {
        let rows = StackerPuzzle.rows
        let columns = StackerPuzzle.columns
        let inset = max(1.5, cell * 0.06)
        func cellRect(column: Int, row: Int) -> CGRect {
            CGRect(x: CGFloat(column) * cell, y: CGFloat(rows - 1 - row) * cell, width: cell, height: cell)
        }

        // Faint scanlines and grid on the dark screen.
        var scan = Path()
        var sy: CGFloat = 2
        while sy < size.height {
            scan.move(to: CGPoint(x: 0, y: sy))
            scan.addLine(to: CGPoint(x: size.width, y: sy))
            sy += 4
        }
        context.stroke(scan, with: .color(.white.opacity(0.025)), lineWidth: 1)

        var slots = Path()
        for row in 0..<rows {
            for column in 0..<columns {
                slots.addPath(Path(roundedRect: cellRect(column: column, row: row).insetBy(dx: inset, dy: inset),
                                   cornerRadius: cell * 0.18))
            }
        }
        context.fill(slots, with: .color(.white.opacity(0.045)))

        var grid = Path()
        for column in 1..<columns {
            let x = CGFloat(column) * cell
            grid.move(to: CGPoint(x: x, y: 0))
            grid.addLine(to: CGPoint(x: x, y: size.height))
        }
        for row in 1..<rows {
            let y = CGFloat(row) * cell
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: size.width, y: y))
        }
        context.stroke(grid, with: .color(StackerStyle.gridLine), lineWidth: 0.5)

        // Goal row: a green band with a glowing finish line under it.
        let goal = cellRect(column: 0, row: rows - 1)
        let goalBand = CGRect(x: 0, y: goal.minY, width: size.width, height: cell)
        context.fill(Path(goalBand), with: .linearGradient(
            Gradient(colors: [StackerStyle.goal.opacity(0.28), StackerStyle.goal.opacity(0.08)]),
            startPoint: CGPoint(x: 0, y: goalBand.minY), endPoint: CGPoint(x: 0, y: goalBand.maxY)))
        var finish = Path()
        finish.move(to: CGPoint(x: 0, y: goalBand.maxY))
        finish.addLine(to: CGPoint(x: size.width, y: goalBand.maxY))
        context.stroke(finish, with: .color(StackerStyle.goal.opacity(0.3)), lineWidth: 5)
        context.stroke(finish, with: .color(StackerStyle.goal.opacity(0.9)),
                       style: StrokeStyle(lineWidth: 1.5, dash: [cell * 0.3, cell * 0.2]))

        // The moving row: a warm wash across the row and a fading light trail behind the block.
        if model.outcome == .playing {
            let segment = model.current
            let rowRect = cellRect(column: 0, row: model.row)
            context.fill(Path(CGRect(x: 0, y: rowRect.minY, width: size.width, height: cell)),
                         with: .color(StackerStyle.mover.opacity(0.07)))
            // Kept faint so the trail never reads as part of the block's width.
            let trailOpacity: [Double] = [0.12, 0.06, 0.03]
            for (step, opacity) in trailOpacity.enumerated() {
                let column = model.direction > 0 ? segment.left - 1 - step : segment.right + 1 + step
                guard column >= 0, column < columns else { continue }
                let rect = cellRect(column: column, row: model.row).insetBy(dx: inset, dy: inset)
                context.fill(Path(roundedRect: rect, cornerRadius: cell * 0.18),
                             with: .color(StackerStyle.mover.opacity(opacity)))
            }
        }

        // Placed blocks, shifting hue as the tower climbs (all green once it's won).
        let won = model.outcome == .won
        for (row, segment) in model.placed.enumerated() {
            let color = won ? StackerStyle.goal : StackerStyle.neon(row: row)
            for column in segment.left...segment.right {
                let rect = cellRect(column: column, row: row)
                drawBlock(&context, center: CGPoint(x: rect.midX, y: rect.midY), cell: cell, color: color)
            }
        }

        if model.outcome == .playing {
            let segment = model.current
            for column in segment.left...segment.right {
                let rect = cellRect(column: column, row: model.row)
                drawBlock(&context, center: CGPoint(x: rect.midX, y: rect.midY), cell: cell, color: StackerStyle.mover)
            }
        }

        // Trimmed cells tumble away from the tower and fade.
        for piece in model.trimmed {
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
            drawBlock(&layer, center: .zero, cell: cell, color: StackerStyle.trim)
        }
    }

    /// A glowing, bevelled neon block centred on `center`.
    private func drawBlock(_ context: inout GraphicsContext, center: CGPoint, cell: CGFloat, color: Color) {
        let inset = max(1.5, cell * 0.06)
        let side = cell - inset * 2
        let rect = CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
        let corner = cell * 0.18

        // Glow halo (a radial gradient, so no blur filter).
        let glowRadius = cell * 0.75
        let glowRect = CGRect(x: center.x - glowRadius, y: center.y - glowRadius, width: glowRadius * 2, height: glowRadius * 2)
        context.fill(Path(ellipseIn: glowRect), with: .radialGradient(
            Gradient(colors: [color.opacity(0.4), color.opacity(0)]),
            center: center, startRadius: side * 0.3, endRadius: glowRadius))

        // Outer bevel: lit from the top left.
        let outer = Gradient(colors: [color.mix(with: .white, by: 0.45), color, color.deepened()])
        context.fill(Path(roundedRect: rect, cornerRadius: corner), with: .linearGradient(
            outer, startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)))

        // Raised inner face.
        let bevel = cell * 0.13
        let face = rect.insetBy(dx: bevel, dy: bevel)
        let inner = Gradient(colors: [color.mix(with: .white, by: 0.15), color.mix(with: .black, by: 0.06)])
        context.fill(Path(roundedRect: face, cornerRadius: corner * 0.6), with: .linearGradient(
            inner, startPoint: CGPoint(x: face.minX, y: face.minY), endPoint: CGPoint(x: face.minX, y: face.maxY)))

        // Gloss.
        let gloss = CGRect(x: face.minX + face.width * 0.08, y: face.minY + face.height * 0.08,
                           width: face.width * 0.5, height: face.height * 0.22)
        context.fill(Path(roundedRect: gloss, cornerRadius: gloss.height / 2), with: .color(.white.opacity(0.4)))
        context.stroke(Path(roundedRect: rect, cornerRadius: corner), with: .color(.white.opacity(0.35)), lineWidth: 0.75)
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

// MARK: - Style

private enum StackerStyle {
    static let screenTop = Color(red: 0.07, green: 0.06, blue: 0.16)
    static let screenBottom = Color(red: 0.03, green: 0.04, blue: 0.10)
    static let gridLine = Color.cyan.opacity(0.10)
    static let goal = Color(red: 0.30, green: 0.95, blue: 0.55)
    static let mover = Color(red: 1.0, green: 0.68, blue: 0.18)
    static let trim = Color(red: 1.0, green: 0.28, blue: 0.35)

    /// Placed rows run from cyan at the bottom to magenta at the top.
    static func neon(row: Int) -> Color {
        let t = Double(row) / Double(max(1, StackerPuzzle.rows - 1))
        return Color(hue: 0.52 + 0.36 * t, saturation: 0.72, brightness: 1.0)
    }
}

/// The arcade cabinet behind the play field: a dark screen inside a neon frame.
private struct StackerCabinet: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        shape
            .fill(LinearGradient(colors: [StackerStyle.screenTop, StackerStyle.screenBottom],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [.cyan, .purple, .pink], startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 2
                )
            )
            .shadow(color: Color.purple.opacity(0.35), radius: 10)
            .shadow(color: .black.opacity(0.18), radius: 6, y: 4)
    }
}
