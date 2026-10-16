import SwiftUI

struct TetrisPlacementView: View {
    let ctx: MiniGameContext
    @State private var model: TetrisPlacementModel
    @State private var reported = false
    @Environment(\.colorScheme) private var colorScheme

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
                let filled = index < model.linesCleared
                Capsule()
                    .fill(filled ? AnyShapeStyle(Theme.success.deepGradient) : AnyShapeStyle(Theme.surfaceStrong))
                    .frame(width: 28, height: 8)
                    .shadow(color: filled ? Theme.success.opacity(0.6) : .clear, radius: 4)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.linesCleared)
    }

    // MARK: - Drawing

    private func board(cell: CGFloat) -> some View {
        Canvas { context, size in drawBoard(in: &context, size: size, cell: cell) }
    }

    private func drawBoard(in context: inout GraphicsContext, size: CGSize, cell: CGFloat) {
        let palette = TetrisPalette(scheme: colorScheme)
        let height = TetrisPuzzle.height
        let width = TetrisPuzzle.width
        let inset = max(1, cell * 0.06)
        func rect(_ x: Int, _ y: Double) -> CGRect {
            CGRect(
                x: CGFloat(x) * cell,
                y: (CGFloat(height) - 1 - CGFloat(y)) * cell,
                width: cell, height: cell
            ).insetBy(dx: inset, dy: inset)
        }

        // Well (playable rows only); the spawn zone stays open.
        let wellTop = CGFloat(height - TetrisPuzzle.dangerRow) * cell
        let wellRect = CGRect(x: 0, y: wellTop, width: size.width, height: size.height - wellTop)
        let wellPath = Path(roundedRect: wellRect, cornerRadius: 6)
        context.fill(wellPath, with: .linearGradient(
            Gradient(colors: [palette.wellTop, palette.wellBottom]),
            startPoint: CGPoint(x: 0, y: wellRect.minY), endPoint: CGPoint(x: 0, y: wellRect.maxY)))

        // Depth: soft inner shading along the walls and floor, then a faint cell grid.
        var well = context
        well.clip(to: wellPath)
        let depth = cell * 0.45
        let shade = Gradient(colors: [palette.innerShadow, palette.innerShadow.opacity(0)])
        well.fill(Path(CGRect(x: 0, y: wellRect.minY, width: depth, height: wellRect.height)),
                  with: .linearGradient(shade, startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: depth, y: 0)))
        well.fill(Path(CGRect(x: size.width - depth, y: wellRect.minY, width: depth, height: wellRect.height)),
                  with: .linearGradient(shade, startPoint: CGPoint(x: size.width, y: 0),
                                        endPoint: CGPoint(x: size.width - depth, y: 0)))
        well.fill(Path(CGRect(x: 0, y: wellRect.maxY - depth, width: size.width, height: depth)),
                  with: .linearGradient(shade, startPoint: CGPoint(x: 0, y: wellRect.maxY),
                                        endPoint: CGPoint(x: 0, y: wellRect.maxY - depth)))
        var grid = Path()
        for x in 1..<width {
            let gx = CGFloat(x) * cell
            grid.move(to: CGPoint(x: gx, y: wellTop))
            grid.addLine(to: CGPoint(x: gx, y: size.height))
        }
        for y in 1..<TetrisPuzzle.dangerRow {
            let gy = size.height - CGFloat(y) * cell
            grid.move(to: CGPoint(x: 0, y: gy))
            grid.addLine(to: CGPoint(x: size.width, y: gy))
        }
        well.stroke(grid, with: .color(palette.grid), lineWidth: 0.5)
        context.stroke(Path(roundedRect: wellRect.insetBy(dx: 0.75, dy: 0.75), cornerRadius: 6),
                       with: .color(palette.rim), lineWidth: 1.5)

        // Locked blocks.
        var locked = TetrisBlockBatch()
        for y in 0..<height {
            for x in 0..<width {
                if let tile = model.board[x, y] { locked.add(rect(x, Double(y)), tile: tile) }
            }
        }
        locked.draw(in: &context)

        // Danger line: a red glow, a faint wash above it, then the dashed line.
        let wash = CGRect(x: 0, y: wellTop - cell * 0.8, width: size.width, height: cell * 0.8)
        context.fill(Path(wash), with: .linearGradient(
            Gradient(colors: [Theme.failure.opacity(0), Theme.failure.opacity(palette.dangerWash)]),
            startPoint: CGPoint(x: 0, y: wash.minY), endPoint: CGPoint(x: 0, y: wash.maxY)))
        var line = Path()
        line.move(to: CGPoint(x: 0, y: wellTop))
        line.addLine(to: CGPoint(x: size.width, y: wellTop))
        context.stroke(line, with: .color(Theme.failure.opacity(0.25)), lineWidth: 6)
        context.stroke(line, with: .color(Theme.failure), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))

        guard let piece = model.current, model.outcome == .playing else { return }

        // A light streak above the piece while it hard-drops.
        if case .falling = model.phase {
            let color = Self.color(piece.tile)
            for dx in 0..<piece.width {
                let span = piece.columnSpan(dx)
                let top = rect(model.x + dx, model.pieceY + Double(span.top))
                let streak = CGRect(x: top.minX, y: top.minY - cell * 2.5, width: top.width, height: cell * 2.5)
                context.fill(Path(streak), with: .linearGradient(
                    Gradient(colors: [color.opacity(0), color.opacity(0.4)]),
                    startPoint: CGPoint(x: 0, y: streak.minY), endPoint: CGPoint(x: 0, y: streak.maxY)))
            }
        }

        var active = TetrisBlockBatch()
        for cellOffset in piece.cells {
            active.add(rect(model.x + cellOffset.x, model.pieceY + Double(cellOffset.y)), tile: piece.tile)
        }
        active.draw(in: &context)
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
                var batch = TetrisBlockBatch()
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
                        batch.add(r, tile: piece.tile)
                    }
                    top += CGFloat(piece.height) * mini + mini
                }
                batch.draw(in: &context)
            }
            .frame(height: contentHeight)
        }
        .padding(.top, cell * 0.3)
        .frame(maxWidth: .infinity)
        .card(cornerRadius: 10)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    static func color(_ tile: TetrisTile) -> Color {
        switch tile {
        case .garbage: Color(.systemGray2)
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

/// Collects blocks so a whole board draws in a handful of fills: one per colour, then shared
/// bevel highlights, shades and gloss clipped to the blocks.
private struct TetrisBlockBatch {
    private var fills: [TetrisTile: Path] = [:]
    private var all = Path()
    private var light = Path()
    private var dark = Path()
    private var gloss = Path()

    mutating func add(_ r: CGRect, tile: TetrisTile) {
        let b = r.width * 0.16
        let shape = Path(roundedRect: r, cornerRadius: r.width * 0.16)
        fills[tile, default: Path()].addPath(shape)
        all.addPath(shape)

        // Top and left bevel.
        var lit = Path()
        lit.move(to: CGPoint(x: r.minX, y: r.minY))
        lit.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        lit.addLine(to: CGPoint(x: r.maxX - b, y: r.minY + b))
        lit.addLine(to: CGPoint(x: r.minX + b, y: r.minY + b))
        lit.addLine(to: CGPoint(x: r.minX + b, y: r.maxY - b))
        lit.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        lit.closeSubpath()
        light.addPath(lit)

        // Bottom and right bevel.
        var shaded = Path()
        shaded.move(to: CGPoint(x: r.maxX, y: r.minY))
        shaded.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        shaded.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        shaded.addLine(to: CGPoint(x: r.minX + b, y: r.maxY - b))
        shaded.addLine(to: CGPoint(x: r.maxX - b, y: r.maxY - b))
        shaded.addLine(to: CGPoint(x: r.maxX - b, y: r.minY + b))
        shaded.closeSubpath()
        dark.addPath(shaded)

        // A glossy streak across the top of the face.
        let shine = CGRect(x: r.minX + b * 1.4, y: r.minY + b * 1.3, width: r.width * 0.34, height: b * 0.9)
        gloss.addPath(Path(roundedRect: shine, cornerRadius: b * 0.45))
    }

    func draw(in context: inout GraphicsContext) {
        guard !all.isEmpty else { return }
        for (tile, path) in fills {
            context.fill(path, with: .color(TetrisPlacementView.color(tile)))
        }
        var layer = context
        layer.clip(to: all)
        layer.fill(light, with: .color(.white.opacity(0.4)))
        layer.fill(dark, with: .color(.black.opacity(0.25)))
        layer.fill(gloss, with: .color(.white.opacity(0.45)))
        context.stroke(all, with: .color(.black.opacity(0.2)), lineWidth: 0.5)
    }
}

/// Well colours, tuned separately for light and dark mode.
private struct TetrisPalette {
    let wellTop: Color
    let wellBottom: Color
    let innerShadow: Color
    let grid: Color
    let rim: Color
    let dangerWash: Double

    init(scheme: ColorScheme) {
        if scheme == .dark {
            wellTop = Color(red: 0.14, green: 0.15, blue: 0.21)
            wellBottom = Color(red: 0.08, green: 0.09, blue: 0.13)
            innerShadow = Color.black.opacity(0.45)
            grid = Color.white.opacity(0.05)
            rim = Color(red: 0.34, green: 0.37, blue: 0.47)
            dangerWash = 0.18
        } else {
            wellTop = Color(red: 0.92, green: 0.94, blue: 0.98)
            wellBottom = Color(red: 0.81, green: 0.85, blue: 0.93)
            innerShadow = Color(red: 0.20, green: 0.26, blue: 0.40).opacity(0.18)
            grid = Color.black.opacity(0.05)
            rim = Color(red: 0.66, green: 0.71, blue: 0.81)
            dangerWash = 0.12
        }
    }
}
