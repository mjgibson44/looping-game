import SwiftUI

struct PathfinderView: View {
    let ctx: MiniGameContext
    @State private var model: PathfinderModel
    @State private var reported = false
    @Environment(\.colorScheme) private var colorScheme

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
        let palette = PathfinderPalette(scheme: colorScheme)
        let s = min(size.width / CGFloat(puzzle.columns), size.height / CGFloat(puzzle.rows))
        let origin = CGPoint(x: (size.width - s * CGFloat(puzzle.columns)) / 2, y: (size.height - s * CGFloat(puzzle.rows)) / 2)
        let grid = PathfinderGrid(origin: origin, s: s)

        // The board: soil showing between the tiles.
        let board = CGRect(x: origin.x, y: origin.y, width: s * CGFloat(puzzle.columns), height: s * CGFloat(puzzle.rows))
        context.fill(Path(roundedRect: board, cornerRadius: s * 0.22), with: .color(palette.board))

        drawTiles(&context, grid: grid, palette: palette)
        drawGoal(&context, grid: grid, palette: palette)
        drawTrail(&context, grid: grid, palette: palette)
        drawRocks(&context, grid: grid, palette: palette)
        drawFlag(&context, grid: grid, palette: palette)
        drawOffGridCrash(&context, grid: grid)
        drawPlayer(&context, grid: grid, palette: palette)
    }

    /// Grass tiles in a soft lawn check, each a touch lighter or darker, with a few tufts and
    /// tiny flowers at fixed spots.
    private func drawTiles(_ context: inout GraphicsContext, grid: PathfinderGrid, palette: PathfinderPalette) {
        let puzzle = model.puzzle
        let s = grid.s
        var tufts = Path()
        var petals = Path()
        var centres = Path()
        for row in 0..<puzzle.rows {
            for column in 0..<puzzle.columns {
                let cell = PathfinderPuzzle.Cell(column: column, row: row)
                let tile = grid.rect(cell, inset: 1.5)
                let base = (row + column).isMultiple(of: 2) ? palette.grass : palette.grassAlt
                let n = Self.noise(cell, 1)
                let tone: Color = n > 0.5 ? .white : .black
                let shade = base.mix(with: tone, by: abs(n - 0.5) * 0.14)
                let shape = Path(roundedRect: tile, cornerRadius: s * 0.16)
                if cell == model.crashCell {
                    context.fill(shape, with: .linearGradient(Gradient(colors: [Theme.failure, Theme.failure.deepened()]),
                                                              startPoint: CGPoint(x: tile.midX, y: tile.minY),
                                                              endPoint: CGPoint(x: tile.midX, y: tile.maxY)))
                    continue
                }
                context.fill(shape, with: .linearGradient(Gradient(colors: [shade.mix(with: .white, by: 0.06), shade]),
                                                          startPoint: CGPoint(x: tile.midX, y: tile.minY),
                                                          endPoint: CGPoint(x: tile.midX, y: tile.maxY)))
                guard !puzzle.isBlocked(cell), cell != puzzle.goal else { continue }

                // Tufts: three short blades fanning up.
                var rng = SeededRNG(seed: Self.seed(cell, 2))
                let tuftCount = rng.unit() < 0.55 ? 1 + Int(rng.unit() * 2) : 0
                for _ in 0..<tuftCount {
                    let x = tile.minX + tile.width * CGFloat(0.2 + 0.6 * rng.unit())
                    let y = tile.minY + tile.height * CGFloat(0.3 + 0.55 * rng.unit())
                    let blade = s * 0.09
                    for lean in [-0.45, 0.0, 0.45] {
                        tufts.move(to: CGPoint(x: x, y: y))
                        tufts.addLine(to: CGPoint(x: x + CGFloat(sin(lean)) * blade, y: y - CGFloat(cos(lean)) * blade))
                    }
                }
                // Now and then a tiny flower.
                if rng.unit() < 0.14 {
                    let fx = tile.minX + tile.width * CGFloat(0.25 + 0.5 * rng.unit())
                    let fy = tile.minY + tile.height * CGFloat(0.25 + 0.5 * rng.unit())
                    let petal = s * 0.035
                    for k in 0..<5 {
                        let a = Double(k) / 5 * 2 * Double.pi
                        let px = fx + CGFloat(cos(a)) * petal * 1.2
                        let py = fy + CGFloat(sin(a)) * petal * 1.2
                        petals.addEllipse(in: CGRect(x: px - petal, y: py - petal, width: petal * 2, height: petal * 2))
                    }
                    centres.addEllipse(in: CGRect(x: fx - petal * 0.8, y: fy - petal * 0.8, width: petal * 1.6, height: petal * 1.6))
                }
            }
        }
        context.stroke(tufts, with: .color(palette.tuft), style: StrokeStyle(lineWidth: max(1, s * 0.028), lineCap: .round))
        context.fill(petals, with: .color(palette.petal))
        context.fill(centres, with: .color(Color.yellow))
    }

    /// A warm glow on the goal tile.
    private func drawGoal(_ context: inout GraphicsContext, grid: PathfinderGrid, palette: PathfinderPalette) {
        let goal = model.puzzle.goal
        let s = grid.s
        let tile = grid.rect(goal, inset: 1.5)
        let c = grid.center(goal)
        context.fill(Path(roundedRect: tile, cornerRadius: s * 0.16), with: .color(palette.goalTile))
        let glow = s * 0.8
        context.fill(Path(ellipseIn: CGRect(x: c.x - glow, y: c.y - glow, width: glow * 2, height: glow * 2)),
                     with: .radialGradient(Gradient(colors: [palette.glow, palette.glow.opacity(0)]),
                                           center: c, startRadius: 0, endRadius: glow))
        context.stroke(Path(roundedRect: tile, cornerRadius: s * 0.16), with: .color(Color.yellow.opacity(0.7)), lineWidth: 2)
    }

    /// A worn dirt path along the route so far, with footprints stepping along it.
    private func drawTrail(_ context: inout GraphicsContext, grid: PathfinderGrid, palette: PathfinderPalette) {
        let trail = model.trail
        guard trail.count > 1 else { return }
        let s = grid.s
        var path = Path()
        path.move(to: grid.center(trail[0]))
        for cell in trail.dropFirst() { path.addLine(to: grid.center(cell)) }
        context.stroke(path, with: .color(palette.path),
                       style: StrokeStyle(lineWidth: s * 0.24, lineCap: .round, lineJoin: .round))

        var prints = Path()
        let footWidth = s * 0.075, footLength = s * 0.12
        let foot = Path(ellipseIn: CGRect(x: -footWidth / 2, y: -footLength / 2, width: footWidth, height: footLength))
        var step = 0
        for index in 1..<trail.count {
            let a = grid.center(trail[index - 1])
            let b = grid.center(trail[index])
            let angle = atan2(Double(b.y - a.y), Double(b.x - a.x))
            let perpX = CGFloat(-sin(angle)), perpY = CGFloat(cos(angle))
            for fraction in [0.3, 0.75] {
                let side: CGFloat = step.isMultiple(of: 2) ? -1 : 1
                step += 1
                let f = CGFloat(fraction)
                let offset = side * s * 0.06
                let x = a.x + (b.x - a.x) * f + perpX * offset
                let y = a.y + (b.y - a.y) * f + perpY * offset
                let transform = CGAffineTransform(translationX: x, y: y).rotated(by: CGFloat(angle - Double.pi / 2))
                prints.addPath(foot, transform: transform)
            }
        }
        context.fill(prints, with: .color(palette.footprint))
    }

    /// Boulders: a soft shadow, a lumpy body lit from the top left, a highlight and a crack.
    private func drawRocks(_ context: inout GraphicsContext, grid: PathfinderGrid, palette: PathfinderPalette) {
        let puzzle = model.puzzle
        let s = grid.s
        for row in 0..<puzzle.rows {
            for column in 0..<puzzle.columns {
                let cell = PathfinderPuzzle.Cell(column: column, row: row)
                guard puzzle.isBlocked(cell) else { continue }
                var rng = SeededRNG(seed: Self.seed(cell, 3))
                let c = grid.center(cell)
                let center = CGPoint(x: c.x + s * CGFloat(rng.unit() - 0.5) * 0.08, y: c.y + s * 0.02)
                let radius = s * 0.34
                var factors: [CGFloat] = []
                for _ in 0..<9 { factors.append(CGFloat(0.8 + 0.2 * rng.unit())) }

                softEllipse(&context, center: CGPoint(x: center.x + radius * 0.18, y: center.y + radius * 0.5),
                            width: radius * 2.3, height: radius * 1.1, color: palette.shadow)

                let body = Self.blob(center: center, radius: radius, squash: 0.85, factors: factors)
                context.fill(body, with: .linearGradient(
                    Gradient(colors: [palette.rockLight, palette.rockDark]),
                    startPoint: CGPoint(x: center.x - radius * 0.6, y: center.y - radius * 0.7),
                    endPoint: CGPoint(x: center.x + radius * 0.6, y: center.y + radius * 0.7)))
                let highlight = Self.blob(center: CGPoint(x: center.x - radius * 0.22, y: center.y - radius * 0.25),
                                          radius: radius * 0.5, squash: 0.7, factors: factors)
                context.fill(highlight, with: .color(palette.rockHighlight))

                var crack = Path()
                crack.move(to: CGPoint(x: center.x + radius * 0.15, y: center.y - radius * 0.1))
                crack.addLine(to: CGPoint(x: center.x + radius * 0.3, y: center.y + radius * 0.15))
                crack.addLine(to: CGPoint(x: center.x + radius * 0.22, y: center.y + radius * 0.4))
                context.stroke(crack, with: .color(palette.rockDark.deepened().opacity(0.6)),
                               style: StrokeStyle(lineWidth: max(1, s * 0.022), lineCap: .round, lineJoin: .round))

                if cell == model.crashCell {
                    context.stroke(body, with: .color(Color.white.opacity(0.9)), lineWidth: 2.5)
                } else {
                    context.stroke(body, with: .color(palette.rockDark.deepened().opacity(0.35)), lineWidth: 1)
                }

                // Sometimes a pebble alongside.
                if rng.unit() < 0.5 {
                    let pebble = s * 0.06
                    let sideSign: CGFloat = rng.unit() < 0.5 ? -1 : 1
                    let px = center.x + sideSign * radius * 0.95
                    let py = center.y + radius * 0.55
                    context.fill(Path(ellipseIn: CGRect(x: px - pebble, y: py - pebble * 0.75, width: pebble * 2, height: pebble * 1.5)),
                                 with: .color(palette.rockDark))
                }
            }
        }
    }

    /// A closed, lumpy outline: a squashed circle whose radius wobbles by `factors`.
    private static func blob(center: CGPoint, radius: CGFloat, squash: CGFloat, factors: [CGFloat]) -> Path {
        var path = Path()
        let n = factors.count
        guard n > 2 else { return path }
        func vertex(_ i: Int) -> CGPoint {
            let a = Double(i) / Double(n) * 2 * Double.pi - Double.pi / 2
            let length = radius * factors[i % n]
            return CGPoint(x: center.x + CGFloat(cos(a)) * length, y: center.y + CGFloat(sin(a)) * length * squash)
        }
        // Smooth the polygon by curving through the midpoints of its edges.
        let first = vertex(0), second = vertex(1)
        path.move(to: CGPoint(x: (first.x + second.x) / 2, y: (first.y + second.y) / 2))
        for i in 1...n {
            let p = vertex(i)
            let next = vertex(i + 1)
            path.addQuadCurve(to: CGPoint(x: (p.x + next.x) / 2, y: (p.y + next.y) / 2), control: p)
        }
        path.closeSubpath()
        return path
    }

    /// A pennant on a pole, planted in the goal tile.
    private func drawFlag(_ context: inout GraphicsContext, grid: PathfinderGrid, palette: PathfinderPalette) {
        let s = grid.s
        let c = grid.center(model.puzzle.goal)
        let base = CGPoint(x: c.x - s * 0.1, y: c.y + s * 0.3)
        let top = CGPoint(x: base.x, y: c.y - s * 0.32)

        softEllipse(&context, center: CGPoint(x: base.x + s * 0.08, y: base.y + s * 0.02),
                    width: s * 0.36, height: s * 0.12, color: palette.shadow)
        context.fill(Path(ellipseIn: CGRect(x: base.x - s * 0.06, y: base.y - s * 0.025, width: s * 0.12, height: s * 0.05)),
                     with: .color(Color.black.opacity(0.35)))

        var pole = Path()
        pole.move(to: base)
        pole.addLine(to: top)
        context.stroke(pole, with: .color(palette.pole), style: StrokeStyle(lineWidth: max(1.5, s * 0.04), lineCap: .round))

        let tip = CGPoint(x: top.x + s * 0.36, y: top.y + s * 0.13)
        let low = CGPoint(x: top.x, y: top.y + s * 0.27)
        var flag = Path()
        flag.move(to: top)
        flag.addQuadCurve(to: tip, control: CGPoint(x: top.x + s * 0.18, y: top.y - s * 0.03))
        flag.addQuadCurve(to: low, control: CGPoint(x: top.x + s * 0.18, y: low.y + s * 0.02))
        flag.closeSubpath()
        context.fill(flag, with: .linearGradient(
            Gradient(colors: [Color(red: 1, green: 0.45, blue: 0.22), Color(red: 0.86, green: 0.14, blue: 0.22)]),
            startPoint: top, endPoint: tip))
        context.stroke(flag, with: .color(Color.white.opacity(0.35)), lineWidth: 1)
        let knob = max(1.5, s * 0.035)
        context.fill(Path(ellipseIn: CGRect(x: top.x - knob, y: top.y - knob, width: knob * 2, height: knob * 2)),
                     with: .color(Color.yellow))
    }

    /// Walking off the board: a red bar along the edge the player bumped into.
    private func drawOffGridCrash(_ context: inout GraphicsContext, grid: PathfinderGrid) {
        guard let crash = model.crashCell, !model.puzzle.contains(crash) else { return }
        let tile = grid.rect(model.cell, inset: 1.5)
        var edge = Path()
        switch model.heading {
        case .up:
            edge.move(to: CGPoint(x: tile.minX + 4, y: tile.minY))
            edge.addLine(to: CGPoint(x: tile.maxX - 4, y: tile.minY))
        case .down:
            edge.move(to: CGPoint(x: tile.minX + 4, y: tile.maxY))
            edge.addLine(to: CGPoint(x: tile.maxX - 4, y: tile.maxY))
        case .left:
            edge.move(to: CGPoint(x: tile.minX, y: tile.minY + 4))
            edge.addLine(to: CGPoint(x: tile.minX, y: tile.maxY - 4))
        case .right:
            edge.move(to: CGPoint(x: tile.maxX, y: tile.minY + 4))
            edge.addLine(to: CGPoint(x: tile.maxX, y: tile.maxY - 4))
        }
        context.stroke(edge, with: .color(Theme.failure), style: StrokeStyle(lineWidth: 5, lineCap: .round))
    }

    /// The player: a glossy disc with a white arrow pointing the way it faces.
    private func drawPlayer(_ context: inout GraphicsContext, grid: PathfinderGrid, palette: PathfinderPalette) {
        let s = grid.s
        let c = grid.center(model.cell)
        let angle: Double = switch model.heading {
        case .up: -Double.pi / 2
        case .right: 0
        case .down: Double.pi / 2
        case .left: Double.pi
        }
        let color = model.loss == .crashed ? Theme.failure : Theme.accent
        let r = s * 0.31

        softEllipse(&context, center: CGPoint(x: c.x + r * 0.15, y: c.y + r * 0.35),
                    width: r * 2.4, height: r * 1.5, color: palette.shadow)
        let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        context.fill(disc, with: .linearGradient(Gradient(colors: [color.mix(with: .white, by: 0.2), color.deepened()]),
                                                 startPoint: CGPoint(x: c.x, y: c.y - r), endPoint: CGPoint(x: c.x, y: c.y + r)))
        var gloss = context
        gloss.clip(to: disc)
        gloss.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.7, y: c.y - r * 1.05, width: r * 1.4, height: r * 0.9)),
                   with: .linearGradient(Gradient(colors: [Color.white.opacity(0.4), Color.white.opacity(0)]),
                                         startPoint: CGPoint(x: c.x, y: c.y - r), endPoint: CGPoint(x: c.x, y: c.y - r * 0.1)))
        context.stroke(disc, with: .color(Color.white), lineWidth: max(1.5, s * 0.04))

        func point(_ a: Double, _ length: CGFloat) -> CGPoint {
            CGPoint(x: c.x + CGFloat(cos(a)) * length, y: c.y + CGFloat(sin(a)) * length)
        }
        var arrow = Path()
        arrow.move(to: point(angle, r * 0.72))
        arrow.addLine(to: point(angle + 2.4, r * 0.62))
        arrow.addLine(to: point(angle + Double.pi, r * 0.2))
        arrow.addLine(to: point(angle - 2.4, r * 0.62))
        arrow.closeSubpath()
        context.fill(arrow, with: .color(Color.white))
    }

    /// An ellipse that fades from `color` at the centre to clear at the rim.
    private func softEllipse(_ context: inout GraphicsContext, center: CGPoint, width: CGFloat, height: CGFloat,
                             color: Color) {
        guard width > 0, height > 0 else { return }
        var layer = context
        layer.translateBy(x: center.x, y: center.y)
        layer.scaleBy(x: 1, y: height / width)
        let r = width / 2
        layer.fill(
            Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
            with: .radialGradient(Gradient(colors: [color, color.opacity(0)]),
                                  center: .zero, startRadius: 0, endRadius: r)
        )
    }

    /// A fixed per-cell seed for decoration (never the system RNG).
    private static func seed(_ cell: PathfinderPuzzle.Cell, _ salt: Int) -> UInt64 {
        let mixed = cell.row &* 7919 &+ cell.column &* 104_729 &+ salt &* 1_000_003
        return UInt64(truncatingIfNeeded: mixed)
    }

    private static func noise(_ cell: PathfinderPuzzle.Cell, _ salt: Int) -> Double {
        var rng = SeededRNG(seed: seed(cell, salt))
        return rng.unit()
    }
}

/// Cell geometry on the canvas.
private struct PathfinderGrid {
    let origin: CGPoint
    let s: CGFloat

    func rect(_ cell: PathfinderPuzzle.Cell, inset: CGFloat = 0) -> CGRect {
        CGRect(x: origin.x + CGFloat(cell.column) * s, y: origin.y + CGFloat(cell.row) * s, width: s, height: s)
            .insetBy(dx: inset, dy: inset)
    }

    func center(_ cell: PathfinderPuzzle.Cell) -> CGPoint {
        let r = rect(cell)
        return CGPoint(x: r.midX, y: r.midY)
    }
}

/// Meadow colours, tuned separately for light and dark mode.
private struct PathfinderPalette {
    let board: Color
    let grass: Color
    let grassAlt: Color
    let tuft: Color
    let petal: Color
    let path: Color
    let footprint: Color
    let rockLight: Color
    let rockDark: Color
    let rockHighlight: Color
    let shadow: Color
    let goalTile: Color
    let glow: Color
    let pole: Color

    init(scheme: ColorScheme) {
        if scheme == .dark {
            board = Color(red: 0.10, green: 0.17, blue: 0.10)
            grass = Color(red: 0.24, green: 0.43, blue: 0.22)
            grassAlt = Color(red: 0.21, green: 0.39, blue: 0.20)
            tuft = Color(red: 0.42, green: 0.64, blue: 0.33).opacity(0.55)
            petal = Color(white: 0.85)
            path = Color(red: 0.42, green: 0.33, blue: 0.21).opacity(0.55)
            footprint = Color(red: 0.12, green: 0.08, blue: 0.05).opacity(0.6)
            rockLight = Color(red: 0.64, green: 0.64, blue: 0.66)
            rockDark = Color(red: 0.30, green: 0.31, blue: 0.34)
            rockHighlight = Color.white.opacity(0.16)
            shadow = Color.black.opacity(0.5)
            goalTile = Color(red: 0.42, green: 0.52, blue: 0.20)
            glow = Color.yellow.opacity(0.45)
            pole = Color(white: 0.88)
        } else {
            board = Color(red: 0.34, green: 0.50, blue: 0.26)
            grass = Color(red: 0.56, green: 0.80, blue: 0.42)
            grassAlt = Color(red: 0.51, green: 0.76, blue: 0.38)
            tuft = Color(red: 0.30, green: 0.56, blue: 0.22).opacity(0.7)
            petal = Color.white
            path = Color(red: 0.78, green: 0.64, blue: 0.43).opacity(0.5)
            footprint = Color(red: 0.42, green: 0.29, blue: 0.16).opacity(0.55)
            rockLight = Color(red: 0.80, green: 0.80, blue: 0.78)
            rockDark = Color(red: 0.45, green: 0.46, blue: 0.48)
            rockHighlight = Color.white.opacity(0.35)
            shadow = Color(red: 0.1, green: 0.2, blue: 0.05).opacity(0.35)
            goalTile = Color(red: 0.80, green: 0.88, blue: 0.45)
            glow = Color.yellow.opacity(0.6)
            pole = Color(white: 0.96)
        }
    }
}
