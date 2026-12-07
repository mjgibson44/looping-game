import SwiftUI

struct LedgesView: View {
    let ctx: MiniGameContext
    @State private var model: LedgesModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: LedgesModel(puzzle: LedgesGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var isPlaying: Bool { model.outcome == .playing }

    var body: some View {
        MiniGameScaffold(headline: "Line up the ledges") {
            VStack(spacing: 12) {
                VStack(spacing: 12) {
                    edgePips
                    // No card: the scene runs out to the screen's sides.
                    Canvas { context, size in draw(in: &context, size: size) }
                        .clipped()
                        .miniGameEdgeToEdge()
                }
                .miniGamePlayArea()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 10) {
                    PressButton(title: "Down", systemImage: "arrow.down", isEnabled: isPlaying, fillsHeight: true, iconOnly: true) { move(-1) }
                    PressButton(title: "Up", systemImage: "arrow.up", isEnabled: isPlaying, fillsHeight: true, iconOnly: true) { move(1) }
                }
                .frame(height: PressButton.controlRowHeight)
            }
        }
        .gameLoop(running: isPlaying) { dt in model.step(dt: dt) }
        .onChange(of: model.edgesCrossed) { _, _ in Sound.play(.tick) }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private func move(_ direction: Int) {
        if model.move(direction) { Haptics.tap() }
    }

    /// One pip per edge: green once crossed, red where you crashed.
    private var edgePips: some View {
        HStack(spacing: 6) {
            ForEach(0..<model.lastColumn, id: \.self) { index in
                Capsule()
                    .fill(index < model.edgesCrossed ? Theme.success : index == model.crashedEdge ? Theme.failure : Theme.surfaceStrong)
                    .frame(width: 14, height: 8)
            }
            Image(systemName: "flag.checkered")
                .font(.caption.weight(.bold))
                .foregroundStyle(model.outcome == .won ? Theme.success : Theme.mutedInk)
        }
    }

    private func report(_ outcome: LedgesModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if outcome == .lost { Haptics.thud() }
        Task {
            try? await Task.sleep(for: .milliseconds(outcome == .lost ? 450 : 150))
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }

    // MARK: - Drawing

    /// Columns visible across the board, and where the car's front bumper is (in columns from the
    /// left edge): the moment an edge reaches it is the moment the heights must match. A course with
    /// a fork shows a little more, so the dead end comes into view 1.5 columns before you must choose.
    static func visibleColumns(for puzzle: LedgesPuzzle) -> Double { puzzle.fork == nil ? 2.4 : 3.0 }
    private static let playerColumns = 0.5

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let puzzle = model.puzzle
        let columnWidth = size.width / Self.visibleColumns(for: puzzle)
        let playerX = columnWidth * Self.playerColumns
        let floor = size.height
        let top = size.height * 0.16
        let levelHeight = (floor - top) / CGFloat(puzzle.levels)
        /// Screen x of an edge that reaches you at `time`.
        func x(_ time: Double) -> CGFloat { playerX + CGFloat((time - model.time) / puzzle.columnTime) * columnWidth }
        /// Screen y of a column's top at a (possibly fractional) level.
        func y(_ level: Double) -> CGFloat { floor - CGFloat(level + 1) * levelHeight * 0.92 }

        // Faint guides at each level, so heights are easy to compare.
        var guides = Path()
        for level in 0..<puzzle.levels {
            guides.move(to: CGPoint(x: 0, y: y(Double(level))))
            guides.addLine(to: CGPoint(x: size.width, y: y(Double(level))))
        }
        context.stroke(guides, with: .color(Theme.mutedInk.opacity(0.18)), style: StrokeStyle(lineWidth: 1, dash: [4, 5]))

        // At a fork the high lane's columns float as slabs, their undersides well clear of a car on the
        // low lane, so the two lanes read apart.
        let fork = puzzle.fork
        let slabBottom = fork.map { y(Double($0.upperBottom) - 1.5) } ?? floor

        // Columns, flush against each other: the one you ride in the accent colour, the rest neutral.
        for index in puzzle.heights.indices {
            let left = index == 0 ? -columnWidth * 3 : x(puzzle.edgeTime(after: index - 1))
            let right = index == model.lastColumn ? size.width + columnWidth : x(puzzle.edgeTime(after: index))
            guard right > 0, left < size.width else { continue }
            let crashedHere = model.crashedEdge.map { $0 + 1 == index } ?? false
            guard let fork, fork.contains(index) else {
                drawColumn(index, dead: false, left: left, right: right, top: y(model.drawnHeight(of: index)),
                           bottom: floor, crashed: crashedHere, in: &context)
                continue
            }
            // Both lanes. A crash at the split itself (a height in neither lane) marks both.
            for dead in [false, true] {
                let upper = fork.isUpper(dead: dead)
                let bottom = upper ? slabBottom : floor
                if dead, index == fork.wallColumn {
                    // The dead end: a wall filling the lane.
                    let wall = CGRect(x: left, y: upper ? -1 : slabBottom, width: right - left,
                                      height: upper ? slabBottom + 1 : floor - slabBottom)
                    context.fill(Path(wall), with: .color(crashedHere && model.onDeadEnd ? Theme.failure : Theme.ink))
                    continue
                }
                let crashed = crashedHere && (dead == model.onDeadEnd || index == fork.column)
                drawColumn(index, dead: dead, left: left, right: right, top: y(model.drawnHeight(of: index, dead: dead)),
                           bottom: bottom, crashed: crashed, in: &context)
            }
        }

        drawCar(in: &context, frontX: playerX, groundY: y(model.drawnHeight(of: model.column, dead: model.onDeadEnd)),
                height: min(levelHeight * 0.75, columnWidth * 0.25))
    }

    private func drawColumn(_ index: Int, dead: Bool, left: CGFloat, right: CGFloat, top: CGFloat, bottom: CGFloat,
                            crashed: Bool, in context: inout GraphicsContext) {
        let inLanes = model.puzzle.fork?.contains(index) == true
        let isYours = index == model.column && (inLanes ? dead == model.onDeadEnd : true)
        let fill = crashed ? Theme.failure.opacity(0.55)
            : isYours ? Theme.accent.opacity(0.45)
            : Theme.mutedInk.opacity(index < model.column ? 0.18 : 0.38)
        context.fill(Path(CGRect(x: left, y: top, width: right - left, height: max(0, bottom - top))), with: .color(fill))
    }

    /// A flat side-on car driving right along your platform, its front bumper at `frontX`: a body,
    /// a cabin with a window, and two wheels that spin. It turns red if it crashes.
    private func drawCar(in context: inout GraphicsContext, frontX: CGFloat, groundY: CGFloat, height h: CGFloat) {
        let colour = model.outcome == .lost ? Theme.failure : Theme.accent
        let length = h * 1.6
        let back = frontX - length
        let wheel = h * 0.21
        let wheelY = groundY - wheel

        let body = CGRect(x: back, y: groundY - h * 0.62, width: length, height: h * 0.62 - wheel * 0.7)
        context.fill(Path(roundedRect: body, cornerRadius: h * 0.16), with: .color(colour))
        let cabin = CGRect(x: back + length * 0.24, y: groundY - h, width: length * 0.5, height: h * 0.45)
        context.fill(Path(roundedRect: cabin, cornerRadius: h * 0.18), with: .color(colour))
        let window = cabin.insetBy(dx: h * 0.08, dy: h * 0.08).offsetBy(dx: 0, dy: h * 0.02)
        context.fill(Path(roundedRect: window, cornerRadius: h * 0.1), with: .color(Theme.background))

        // Wheels, with one spoke so you can see them turn.
        let spin = model.outcome == .playing ? model.time * 18 : 0
        for x in [back + length * 0.24, frontX - length * 0.22] {
            let centre = CGPoint(x: x, y: wheelY)
            context.fill(Path(ellipseIn: CGRect(x: x - wheel, y: wheelY - wheel, width: wheel * 2, height: wheel * 2)),
                         with: .color(Theme.ink))
            var spoke = Path()
            spoke.move(to: CGPoint(x: centre.x - cos(spin) * wheel * 0.6, y: centre.y - sin(spin) * wheel * 0.6))
            spoke.addLine(to: CGPoint(x: centre.x + cos(spin) * wheel * 0.6, y: centre.y + sin(spin) * wheel * 0.6))
            context.stroke(spoke, with: .color(Theme.background), style: StrokeStyle(lineWidth: max(1.5, wheel * 0.25), lineCap: .round))
        }
    }
}
