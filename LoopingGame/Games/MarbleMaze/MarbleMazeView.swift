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
                    let unitHeight = Self.canvasHeight(width: 1, puzzle: puzzle)
                    // Leaning back shortens the board on screen, so it can be a little taller.
                    let width = max(1, min(proxy.size.width * 0.94, proxy.size.height / unitHeight))
                    Canvas { context, size in draw(in: &context, size: size) }
                        .frame(width: width, height: width * unitHeight)
                        // The board leans away a little, and the sticks tilt it the way the marble rolls.
                        .rotation3DEffect(.degrees(Self.restLean + tiltY * Self.tiltDegrees), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
                        .rotation3DEffect(.degrees(tiltX * Self.tiltDegrees), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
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
    //
    // The one game drawn with depth (the player asked for it): the board is seen a little from the
    // front, so raised things (walls, the marble, the coin) are lifted up the screen by their height
    // with their front faces showing, and holes are wells you can see down into. Everything still
    // uses the theme's roles; only the light and dark shades of each are new.

    /// How far the board leans away at rest, and how far the sticks tilt it, in degrees.
    private static let restLean = 14.0
    private static let tiltDegrees = 5.0
    /// Wall height and board edge thickness, in cells.
    private static let wallHeight = 0.16
    private static let edgeDepth = 0.14

    private static func shade(light: CGFloat, dark: CGFloat) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(white: traits.userInterfaceStyle == .dark ? dark : light, alpha: 1)
        })
    }
    private static let boardTop = shade(light: 0.94, dark: 0.2)
    private static let boardEdge = shade(light: 0.74, dark: 0.12)
    private static let wallTop = shade(light: 0.45, dark: 0.66)
    private static let wallFace = shade(light: 0.27, dark: 0.44)
    private static let wellWall = shade(light: 0.52, dark: 0.34)
    private static let wellFloor = shade(light: 0.1, dark: 0.02)

    /// Canvas height for a width: the board plus its front edge.
    static func canvasHeight(width: CGFloat, puzzle: MarbleMazePuzzle) -> CGFloat {
        let s = width / CGFloat(Double(puzzle.columns) + margin * 2)
        return CGFloat(Double(puzzle.rows) + margin * 2 + edgeDepth) * s
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let puzzle = model.puzzle
        let s = size.width / CGFloat(Double(puzzle.columns) + Self.margin * 2)
        let inset = CGFloat(Self.margin) * s
        let boardHeight = CGFloat(Double(puzzle.rows) + Self.margin * 2) * s
        /// A floor-level point on the board, lifted by `height` cells.
        func point(_ p: MarbleMazePuzzle.Point, lift height: Double = 0) -> CGPoint {
            CGPoint(x: inset + CGFloat(p.x) * s, y: inset + CGFloat(p.y) * s - CGFloat(height) * s)
        }
        func disc(_ c: CGPoint, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }

        // The board: a top face over a thicker front edge.
        let top = CGRect(x: 0, y: 0, width: size.width, height: boardHeight)
        let edge = Path(roundedRect: top.offsetBy(dx: 0, dy: CGFloat(Self.edgeDepth) * s), cornerRadius: Theme.cornerRadius)
        context.fill(edge, with: .color(Self.boardEdge))
        context.fill(Path(roundedRect: top, cornerRadius: Theme.cornerRadius), with: .color(Self.boardTop))

        // Wells: the far inner wall shows at the top, the dark bottom below it.
        func well(_ center: MarbleMazePuzzle.Point, radius: Double, wall: Color, floor: Color) {
            let c = point(center)
            let r = CGFloat(radius) * s
            let rim = disc(c, r)
            context.fill(rim, with: .color(wall))
            var inside = context
            inside.clip(to: rim)
            inside.fill(disc(CGPoint(x: c.x, y: c.y + r * 0.35), r * 0.95), with: .color(floor))
        }
        let goal = puzzle.goal.center
        context.stroke(disc(point(goal), CGFloat(MarbleMazePuzzle.goalRadius * 1.4) * s),
                       with: .color(Theme.success.opacity(0.6)), lineWidth: max(1.5, s * 0.04))
        well(goal, radius: MarbleMazePuzzle.goalRadius, wall: Theme.success, floor: Theme.success.mix(with: .black, by: 0.55))
        for hole in puzzle.holes {
            well(hole, radius: MarbleMazePuzzle.holeRadius, wall: Self.wellWall, floor: Self.wellFloor)
        }

        // The marble, unless it has dropped into a hole or the goal (then it's drawn in the well).
        var marble = model.position
        var sunk = false
        switch model.outcome {
        case .playing: break
        case .won: marble = goal; sunk = true
        case .lost:
            if let index = model.lostHole { marble = puzzle.holes[index]; sunk = true }
        }
        let marbleColour = model.outcome == .lost ? Theme.failure : Theme.accent

        // Walls in two passes, so the ones in front of the marble are drawn over it.
        let thickness = CGFloat(MarbleMazePuzzle.wallHalfWidth * 2) * s
        let style = StrokeStyle(lineWidth: thickness, lineCap: .round, lineJoin: .round)
        func drawWalls(_ segments: [MarbleMazePuzzle.Segment]) {
            guard !segments.isEmpty else { return }
            func path(lift: Double) -> Path {
                var path = Path()
                for wall in segments {
                    path.move(to: point(wall.a, lift: lift))
                    path.addLine(to: point(wall.b, lift: lift))
                }
                return path
            }
            // Front face: the wall swept from the floor up to its top.
            let steps = 6
            for step in 0..<steps {
                context.stroke(path(lift: Self.wallHeight * Double(step) / Double(steps)), with: .color(Self.wallFace), style: style)
            }
            context.stroke(path(lift: Self.wallHeight), with: .color(Self.wallTop), style: style)
        }
        let walls = model.walls
        let behind = walls.filter { max($0.a.y, $0.b.y) <= marble.y + 0.01 }
        let inFront = walls.filter { max($0.a.y, $0.b.y) > marble.y + 0.01 }

        drawWalls(behind)

        // The bonus coin: a short gold disc standing on the board.
        if let bonus = puzzle.bonus, !model.bonusCollected {
            let r = CGFloat(MarbleMazePuzzle.bonusRadius) * s
            let thick = 0.06
            context.fill(disc(point(bonus), r), with: .color(Theme.warning.mix(with: .black, by: 0.3)))
            let face = point(bonus, lift: thick)
            context.fill(disc(face, r), with: .color(Theme.warning))
            let label = Text("+\(puzzle.bonusSeconds)")
                .font(.system(size: s * 0.2, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.white)
            context.draw(label, at: face)
        }

        let r = CGFloat(MarbleMazePuzzle.marbleRadius) * s
        if sunk {
            // Down in the well: smaller and in shadow.
            var inside = context
            inside.opacity = 0.75
            inside.fill(disc(point(marble), r * 0.7), with: .color(marbleColour.mix(with: .black, by: 0.35)))
        } else {
            // A contact shadow on the board, then the ball resting on it, lit from the top left.
            let floor = point(marble)
            context.fill(Path(ellipseIn: CGRect(x: floor.x - r * 0.95, y: floor.y - r * 0.35, width: r * 1.9, height: r * 0.7)),
                         with: .color(.black.opacity(0.22)))
            let c = point(marble, lift: MarbleMazePuzzle.marbleRadius)
            context.fill(disc(c, r), with: .radialGradient(
                Gradient(colors: [marbleColour.mix(with: .white, by: 0.55), marbleColour, marbleColour.mix(with: .black, by: 0.35)]),
                center: CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.4), startRadius: 0, endRadius: r * 1.5
            ))
        }

        drawWalls(inFront)
    }
}
