import SwiftUI

struct IceColdBeerView: View {
    let ctx: MiniGameContext
    @State private var model: IceColdBeerModel
    @State private var leftStick = 0.0
    @State private var rightStick = 0.0
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = IceColdBeerGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: IceColdBeerModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Sink the lit hole") {
            VStack(spacing: 12) {
                GeometryReader { proxy in
                    let aspect = IceColdBeerPuzzle.width / IceColdBeerPuzzle.height
                    let width = min(proxy.size.width, proxy.size.height * aspect)
                    board
                        .frame(width: width, height: width / aspect)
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
    }

    private var board: some View {
        Canvas { context, size in
            let sx = size.width / IceColdBeerPuzzle.width
            let sy = size.height / IceColdBeerPuzzle.height
            func point(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: x * sx, y: size.height - y * sy)
            }
            func circle(_ x: Double, _ y: Double, _ r: Double) -> Path {
                let c = point(x, y)
                let rr = r * sx
                return Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2))
            }

            let frame = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: Theme.cornerRadius)
            context.fill(frame, with: .color(Theme.surface))
            context.stroke(frame, with: .color(Theme.surfaceStrong), lineWidth: 2)
            context.clip(to: frame)

            // Holes.
            let holeR = IceColdBeerPuzzle.holeRadius
            for hole in model.puzzle.holes {
                context.fill(circle(hole.x, hole.y, holeR), with: .color(.black.opacity(0.78)))
            }

            // The lit target with a gentle pulse.
            let target = model.puzzle.target
            let pulse = 0.5 + 0.5 * sin(model.time * 5)
            context.fill(circle(target.x, target.y, holeR * (1.5 + 0.15 * pulse)), with: .color(Theme.warning.opacity(0.18 + 0.12 * pulse)))
            context.fill(circle(target.x, target.y, holeR), with: .color(Theme.warning))

            // The bar, with a block on each rail.
            var bar = Path()
            bar.move(to: point(0, model.leftY))
            bar.addLine(to: point(IceColdBeerPuzzle.width, model.rightY))
            context.stroke(bar, with: .color(Theme.mutedInk), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            for (x, y) in [(0.0, model.leftY), (IceColdBeerPuzzle.width, model.rightY)] {
                let c = point(x, y)
                context.fill(
                    Path(roundedRect: CGRect(x: c.x - 6, y: c.y - 9, width: 12, height: 18), cornerRadius: 3),
                    with: .color(Theme.ink.opacity(0.7))
                )
            }

            // Ball (sinks into the hole it fell into).
            var ballPoint = model.ball
            var ballScale = 1.0
            var ballOpacity = 1.0
            if model.outcome == .won {
                ballPoint = target
                ballScale = 0.7
            } else if case .hole(let index) = model.loss {
                ballPoint = model.puzzle.holes[index]
                ballScale = 0.7
                ballOpacity = 0.5
            }
            let r = IceColdBeerPuzzle.ballRadius * ballScale
            context.fill(circle(ballPoint.x, ballPoint.y, r), with: .color(Color(.systemGray).opacity(ballOpacity)))
            context.fill(
                circle(ballPoint.x - r * 0.3, ballPoint.y + r * 0.3, r * 0.35),
                with: .color(.white.opacity(0.7 * ballOpacity))
            )
        }
    }

    private func report(_ outcome: IceColdBeerModel.Outcome) {
        guard !reported else { return }
        switch outcome {
        case .playing: return
        case .won: reported = true; ctx.finish(.success)
        case .lost: reported = true; ctx.finish(.failure)
        }
    }
}
