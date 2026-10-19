import SwiftUI

struct MarbleMazeView: View {
    let ctx: MiniGameContext
    @State private var model: MarbleMazeModel
    @State private var tiltX = 0.0
    @State private var tiltY = 0.0
    @State private var reported = false
    @State private var bonusPaid = false

    /// Free space around the maze inside the board, in cells.
    private static let margin = 0.2

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = MarbleMazeGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: MarbleMazeModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Roll to the goal") {
            VStack(spacing: 12) {
                GeometryReader { proxy in
                    let puzzle = model.puzzle
                    let aspect = CGFloat(Double(puzzle.columns) + Self.margin * 2) / CGFloat(Double(puzzle.rows) + Self.margin * 2)
                    let width = min(proxy.size.width, proxy.size.height * aspect)
                    Canvas { context, size in draw(in: &context, size: size) }
                        .frame(width: max(width, 1), height: max(width, 1) / aspect)
                        .miniGamePlayArea()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                HStack(alignment: .center) {
                    HorizontalJoystick(value: $tiltX, width: 150, height: 58)
                    Spacer()
                    VerticalJoystick(value: $tiltY, height: 150, width: 58)
                }
                .padding(.horizontal, 4)
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in
            model.step(dt: dt, tiltX: tiltX, tiltY: tiltY)
        }
        .onChange(of: model.bonusCollected) { _, collected in
            guard collected, !bonusPaid else { return }
            bonusPaid = true
            ctx.bonus(TimeInterval(model.puzzle.bonusSeconds))
        }
        .onChange(of: model.bumps) { _, _ in Haptics.tap() }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private func report(_ outcome: MarbleMazeModel.Outcome) {
        guard !reported else { return }
        switch outcome {
        case .playing: return
        case .won: reported = true; ctx.finish(.success)
        case .lost: reported = true; ctx.finish(.failure)
        }
    }

    // MARK: - Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let puzzle = model.puzzle
        let s = size.width / CGFloat(Double(puzzle.columns) + Self.margin * 2)
        let inset = CGFloat(Self.margin) * s
        func point(_ p: MarbleMazePuzzle.Point) -> CGPoint {
            CGPoint(x: inset + CGFloat(p.x) * s, y: inset + CGFloat(p.y) * s)
        }
        func disc(_ p: MarbleMazePuzzle.Point, _ r: Double) -> Path {
            let c = point(p)
            let rr = CGFloat(r) * s
            return Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2))
        }
        let line = max(1.5, s * 0.04)

        let board = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: Theme.cornerRadius)
        context.fill(board, with: .color(Theme.surface))

        // The goal: a filled hole with one concentric ring.
        let goal = puzzle.goal.center
        context.stroke(disc(goal, MarbleMazePuzzle.goalRadius * 1.4), with: .color(Theme.success.opacity(0.6)), lineWidth: line)
        context.fill(disc(goal, MarbleMazePuzzle.goalRadius), with: .color(Theme.success))

        // Holes to avoid.
        for hole in puzzle.holes {
            context.fill(disc(hole, MarbleMazePuzzle.holeRadius), with: .color(Theme.ink))
        }

        // The bonus coin, until it's picked up.
        if let bonus = puzzle.bonus, !model.bonusCollected {
            context.fill(disc(bonus, MarbleMazePuzzle.bonusRadius), with: .color(Theme.warning))
            let label = Text("+\(puzzle.bonusSeconds)")
                .font(.system(size: s * 0.2, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.white)
            context.draw(label, at: point(bonus))
        }

        // Walls.
        var walls = Path()
        for wall in model.walls {
            walls.move(to: point(wall.a))
            walls.addLine(to: point(wall.b))
        }
        context.stroke(
            walls, with: .color(Theme.ink),
            style: StrokeStyle(lineWidth: CGFloat(MarbleMazePuzzle.wallHalfWidth * 2) * s, lineCap: .round, lineJoin: .round)
        )

        // The marble (sinks into the hole it fell into, or the goal).
        var marble = model.position
        var scale = 1.0
        var colour = Theme.accent
        switch model.outcome {
        case .playing: break
        case .won:
            marble = goal
            scale = 0.7
        case .lost:
            colour = Theme.failure
            if let index = model.lostHole {
                marble = puzzle.holes[index]
                scale = 0.7
            }
        }
        context.fill(disc(marble, MarbleMazePuzzle.marbleRadius * scale), with: .color(colour))
    }
}
