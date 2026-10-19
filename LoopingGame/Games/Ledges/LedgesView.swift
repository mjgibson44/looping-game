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
                    Canvas { context, size in draw(in: &context, size: size) }
                        .background(Theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                }
                .miniGamePlayArea()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 10) {
                    PressButton(title: "Down", systemImage: "arrow.down", isEnabled: isPlaying) { move(-1) }
                    PressButton(title: "Up", systemImage: "arrow.up", isEnabled: isPlaying) { move(1) }
                }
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

    /// Columns visible across the board, and where you stand (in columns from the left edge).
    private static let visibleColumns = 3.6
    private static let playerColumns = 0.9

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let puzzle = model.puzzle
        let columnWidth = size.width / Self.visibleColumns
        let playerX = columnWidth * Self.playerColumns
        let floor = size.height
        let top = size.height * 0.16
        let levelHeight = (floor - top) / CGFloat(puzzle.levels)
        let line = max(1.5, columnWidth * 0.02)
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

        // Columns: the one you ride in the accent colour, the rest in a neutral tone.
        let gap = columnWidth * 0.06
        for index in puzzle.heights.indices {
            let left = index == 0 ? -columnWidth * 3 : x(puzzle.edgeTime(after: index - 1))
            let right = index == model.lastColumn ? size.width + columnWidth : x(puzzle.edgeTime(after: index))
            guard right > 0, left < size.width else { continue }
            let rect = CGRect(x: left + gap / 2, y: y(model.drawnHeight(of: index)),
                              width: right - left - gap, height: floor)
            let shape = Path(roundedRect: rect, cornerRadius: min(10, rect.width / 4))
            let isYours = index == model.column
            let crashed = model.crashedEdge.map { $0 + 1 == index } ?? false
            let fill = crashed ? Theme.failure.opacity(0.55)
                : isYours ? Theme.accent.opacity(0.45)
                : Theme.mutedInk.opacity(index < model.column ? 0.18 : 0.38)
            context.fill(shape, with: .color(fill))
        }

        drawRunner(in: &context, footX: playerX, footY: y(model.drawnHeight(of: model.column)),
                   height: levelHeight * 0.7, line: line)
    }

    /// A side-on stick figure standing on your platform, red if it crashed.
    private func drawRunner(in context: inout GraphicsContext, footX: CGFloat, footY: CGFloat, height: CGFloat, line: CGFloat) {
        let colour = model.outcome == .lost ? Theme.failure : Theme.accent
        let h = height
        let head = h * 0.16
        let hip = CGPoint(x: footX, y: footY - h * 0.42)
        let neck = CGPoint(x: footX, y: footY - h * 0.78)
        var body = Path()
        body.move(to: neck)
        body.addLine(to: hip)
        // Legs mid-stride, arms swinging.
        let stride = sin(model.time * 14) * 0.18
        body.move(to: hip)
        body.addLine(to: CGPoint(x: footX + h * stride, y: footY))
        body.move(to: hip)
        body.addLine(to: CGPoint(x: footX - h * stride, y: footY))
        let shoulder = CGPoint(x: footX, y: footY - h * 0.7)
        body.move(to: shoulder)
        body.addLine(to: CGPoint(x: footX + h * 0.2, y: footY - h * 0.5))
        body.move(to: shoulder)
        body.addLine(to: CGPoint(x: footX - h * 0.18, y: footY - h * 0.52))
        context.stroke(body, with: .color(colour), style: StrokeStyle(lineWidth: max(line * 1.6, 3), lineCap: .round))
        context.fill(Path(ellipseIn: CGRect(x: footX - head, y: neck.y - head * 2, width: head * 2, height: head * 2)),
                     with: .color(colour))
    }
}
