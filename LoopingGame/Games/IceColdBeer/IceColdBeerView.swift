import SwiftUI

struct IceColdBeerView: View {
    let ctx: MiniGameContext
    @State private var model: IceColdBeerModel
    @State private var leftStick = 0.0
    @State private var rightStick = 0.0
    @State private var reported = false

    /// Height of the fire's flame tips above its solid band, in board units.
    private static let flameHeight = 0.04
    /// Flame tips across the board.
    private static let flameCount = 10

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        let puzzle: IceColdBeerPuzzle
        if ctx.rules.infinite {
            puzzle = IceColdBeerGenerator.board(seed: ctx.seed, index: 0, tier: ctx.tier(at: 0), withBonus: false)
        } else {
            var rng = ctx.makeRNG()
            puzzle = IceColdBeerGenerator.make(difficulty: ctx.difficulty, rng: &rng, withBonus: ctx.rules.bonuses)
        }
        _model = State(initialValue: IceColdBeerModel(puzzle: puzzle, rules: ctx.rules, tier: ctx.tier, seed: ctx.seed))
    }

    var body: some View {
        MiniGameScaffold(headline: "Sink the lit hole") {
            VStack(spacing: 12) {
                GeometryReader { proxy in
                    let aspect = CGFloat(IceColdBeerPuzzle.width / IceColdBeerPuzzle.height)
                    let width = min(proxy.size.width, proxy.size.height * aspect)
                    Canvas { context, size in draw(in: &context, size: size) }
                        .frame(width: max(width, 1), height: max(width, 1) / aspect)
                        .miniGamePlayArea()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                HStack(alignment: .center) {
                    VerticalJoystick(value: $leftStick, height: 140, width: 56)
                    Spacer()
                    VerticalJoystick(value: $rightStick, height: 140, width: 56)
                }
                .padding(.horizontal, 8)
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in
            model.step(dt: dt, left: leftStick, right: rightStick)
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
        .onChange(of: model.bonusCollected) { _, collected in
            if collected, ctx.rules.bonuses { ctx.bonus(IceColdBeerPuzzle.bonusSeconds) }
        }
        .onChange(of: model.score) { _, score in
            guard ctx.rules.infinite else { return }
            Haptics.success(.pop)
            ctx.progress(score)
        }
    }

    private func report(_ outcome: IceColdBeerModel.Outcome) {
        guard !reported else { return }
        switch outcome {
        case .playing: return
        case .won: reported = true; ctx.finish(ctx.rules.infinite ? .failure : .success)
        case .lost: reported = true; ctx.finish(.failure)
        }
    }

    // MARK: - Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let sx = size.width / CGFloat(IceColdBeerPuzzle.width)
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: CGFloat(x) * sx, y: size.height - CGFloat(y) * sx)
        }
        func disc(_ x: Double, _ y: Double, _ r: Double) -> Path {
            let c = point(x, y)
            let rr = CGFloat(r) * sx
            return Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2))
        }
        let line = max(1.5, sx * 0.006)

        let field = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: Theme.cornerRadius)
        context.fill(field, with: .color(Theme.surface))
        context.clip(to: field)

        // Holes to avoid.
        let holeR = IceColdBeerPuzzle.holeRadius
        for hole in model.puzzle.holes {
            context.fill(disc(hole.x, hole.y, holeR), with: .color(Theme.ink))
        }

        // The bonus hole, until it's been collected (never offered without bonuses).
        if ctx.rules.bonuses, let bonus = model.puzzle.bonus, !model.bonusCollected {
            context.fill(disc(bonus.x, bonus.y, holeR), with: .color(Theme.warning))
            let label = Text("+\(Int(IceColdBeerPuzzle.bonusSeconds))")
                .font(.system(size: CGFloat(holeR) * sx * 0.95, weight: .heavy, design: .rounded))
                .foregroundStyle(.black)
            context.draw(label, at: point(bonus.x, bonus.y))
        }

        // The lit hole: a filled target with one concentric ring.
        let target = model.puzzle.target
        context.stroke(disc(target.x, target.y, holeR * 1.45), with: .color(Theme.success.opacity(0.6)), lineWidth: line)
        context.fill(disc(target.x, target.y, holeR), with: .color(Theme.success))

        // Fire rising from the bottom: a flat band with a row of flame tips reaching `fireY`.
        if model.hasFire {
            context.fill(flames(tipY: model.fireY, height: Self.flameHeight, offset: 0, point: point),
                         with: .color(Theme.failure))
            context.fill(flames(tipY: model.fireY - Self.flameHeight * 1.8, height: Self.flameHeight * 0.8, offset: 0.5, point: point),
                         with: .color(Theme.warning))
        }

        // The bar, end to end.
        var bar = Path()
        bar.move(to: point(0, model.leftY))
        bar.addLine(to: point(IceColdBeerPuzzle.width, model.rightY))
        context.stroke(bar, with: .color(Theme.mutedInk), style: StrokeStyle(lineWidth: 5, lineCap: .round))

        // Ball (sinks into the hole it fell into).
        var ballPoint = model.ball
        var ballScale = 1.0
        var ballColor = Theme.accent
        if model.outcome == .won || model.sinking > 0 {
            ballPoint = target
            ballScale = 0.7
        } else if model.outcome == .lost {
            ballColor = Theme.failure
            if case .hole(let index) = model.loss {
                ballPoint = model.puzzle.holes[index]
                ballScale = 0.7
            }
        }
        context.fill(disc(ballPoint.x, ballPoint.y, IceColdBeerPuzzle.ballRadius * ballScale), with: .color(ballColor))
    }

    /// A flat band from below the board up to a zigzag of `flameCount` triangular tips, whose points
    /// reach `tipY`. `offset` shifts the tips sideways by a fraction of a tip.
    private func flames(tipY: Double, height: Double, offset: Double, point: (Double, Double) -> CGPoint) -> Path {
        var path = Path()
        let base = tipY - height
        let tip = IceColdBeerPuzzle.width / Double(Self.flameCount)
        let shift = offset * tip
        path.move(to: point(-tip, -0.2))
        path.addLine(to: point(-tip, base))
        for i in -1...Self.flameCount {
            let x = Double(i) * tip + shift
            path.addLine(to: point(x + tip / 2, tipY))
            path.addLine(to: point(x + tip, base))
        }
        path.addLine(to: point(IceColdBeerPuzzle.width + tip * 2, -0.2))
        path.closeSubpath()
        return path
    }
}
