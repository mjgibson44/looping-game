import SwiftUI

struct DeerView: View {
    let ctx: MiniGameContext
    @State private var model: DeerModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: DeerModel(puzzle: DeerGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var headline: String {
        if model.tooSoon { return "Too soon" }
        if model.hit { return "Too late" }
        if let reaction = model.reaction { return "\(Int((reaction * 1000).rounded()))ms" }
        return "Brake for the deer"
    }

    var body: some View {
        MiniGameScaffold(headline: headline) {
            VStack(spacing: 12) {
                Canvas { context, size in draw(in: &context, size: size) }
                    .aspectRatio(1.05, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    .miniGamePlayArea()
                    .frame(maxWidth: .infinity)
                    // The road takes what it needs first; the button fills the rest.
                    .layoutPriority(1)
                    .accessibilityHidden(true)
                PressButton(
                    title: "Brake",
                    isEnabled: model.outcome == .playing && model.brakedAt == nil,
                    fillsHeight: true,
                    onPress: { model.brake() }
                )
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.deerVisible) { _, visible in if visible { Sound.play(.whoosh) } }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private func report(_ outcome: DeerModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if model.hit { Haptics.thud() }
        Task {
            try? await Task.sleep(for: .milliseconds(outcome == .lost ? 500 : 150))
            if ctx.rules.scored { ctx.score(model.quality) }
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }

    // MARK: Drawing

    /// Verge grass: a soft green by day, a dark green at night, so the road and the deer stand out.
    private static let grass = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.16, green: 0.27, blue: 0.18, alpha: 1)
            : UIColor(red: 0.72, green: 0.84, blue: 0.66, alpha: 1)
    })
    /// Tarmac: mid grey by day, a darker grey at night.
    private static let road = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.3, alpha: 1) : UIColor(white: 0.55, alpha: 1)
    })
    private static let marking = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.75, alpha: 1) : UIColor(white: 0.97, alpha: 1)
    })

    /// Driver's eye height, in metres.
    private static let eyeHeight = 1.2
    /// Edge-line dashes: this long, every `dashEvery` metres, `edgeInset` in from each side of the road.
    private static let dashLength = 3.0
    private static let dashEvery = 9.0
    private static let edgeInset = 0.35
    private static let farZ = 120.0

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let tune = DeerTuning.self
        let horizon = size.height * 0.34
        let focal = size.width / 2 / CGFloat(tune.viewHalfWidth)
        func point(_ x: Double, _ z: Double, height h: Double = 0) -> CGPoint {
            CGPoint(x: size.width / 2 + focal * CGFloat(x / z),
                    y: horizon + focal * CGFloat((Self.eyeHeight - h) / z))
        }
        // The nearest ground in view, at the bottom edge.
        let nearZ = Double(focal) * Self.eyeHeight / Double(size.height - horizon)

        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.surface))
        context.fill(Path(CGRect(x: 0, y: horizon, width: size.width, height: size.height - horizon)), with: .color(Self.grass))

        var road = Path()
        road.move(to: point(-tune.roadHalfWidth, nearZ))
        road.addLine(to: point(tune.roadHalfWidth, nearZ))
        road.addLine(to: point(tune.roadHalfWidth, Self.farZ))
        road.addLine(to: point(-tune.roadHalfWidth, Self.farZ))
        road.closeSubpath()
        context.fill(road, with: .color(Self.road))

        // Edge-line dashes down both sides, rushing past.
        var dashes = Path()
        let first = Int((model.distance + nearZ) / Self.dashEvery) - 1
        for k in first...(first + Int(Self.farZ / Self.dashEvery) + 1) {
            let start = max(nearZ, Double(k) * Self.dashEvery - model.distance)
            let end = Double(k) * Self.dashEvery + Self.dashLength - model.distance
            guard end > start, start < Self.farZ else { continue }
            let half = 0.08
            for side in [-1.0, 1.0] {
                let x = side * (tune.roadHalfWidth - Self.edgeInset)
                dashes.move(to: point(x - half, start))
                dashes.addLine(to: point(x + half, start))
                dashes.addLine(to: point(x + half, end))
                dashes.addLine(to: point(x - half, end))
                dashes.closeSubpath()
            }
        }
        context.fill(dashes, with: .color(Self.marking))

        if model.deerVisible, !model.deerCleared {
            drawDeer(in: &context, at: point(model.deerX, model.deerZ), scale: focal / CGFloat(model.deerZ))
        }

        // The car's bonnet along the bottom edge.
        let bonnetTop = size.height * 0.9
        let bonnet = Path(roundedRect: CGRect(x: -size.width * 0.1, y: bonnetTop,
                                              width: size.width * 1.2, height: size.height * 0.3),
                          cornerRadius: size.width * 0.25)
        context.fill(bonnet, with: .color(Theme.accent))

        if model.hit {
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.failure.opacity(0.3)))
        }
    }

    /// Seconds per stride of the gallop.
    private static let stride = 0.3

    /// The deer side-on, galloping: a body, a neck and head, long legs and antlers, `scale` points
    /// to the metre.
    private func drawDeer(in context: inout GraphicsContext, at ground: CGPoint, scale: CGFloat) {
        let dir: CGFloat = model.deerFacesRight ? 1 : -1
        // 1 at full stretch, off the ground; 0 with the legs gathered under it.
        let stretch = (1 + cos(2 * Double.pi * model.deerTime / Self.stride)) / 2
        let hop = 0.25 * stretch
        func p(_ x: Double, _ h: Double) -> CGPoint {
            CGPoint(x: ground.x + dir * CGFloat(x) * scale, y: ground.y - CGFloat(h + hop) * scale)
        }
        func lines(_ segments: [((Double, Double), (Double, Double))]) -> Path {
            var path = Path()
            for (from, to) in segments {
                path.move(to: p(from.0, from.1))
                path.addLine(to: p(to.0, to.1))
            }
            return path
        }
        func style(_ width: CGFloat) -> StrokeStyle {
            StrokeStyle(lineWidth: max(1.5, scale * width), lineCap: .round, lineJoin: .round)
        }

        // Stretched, the front legs reach forward and the back legs kick back; gathered, the feet
        // land under the shoulders and hips.
        func leg(hip: (Double, Double), stretched: (Double, Double), gathered: (Double, Double)) -> ((Double, Double), (Double, Double)) {
            (hip, (Double.lerp(gathered.0, stretched.0, stretch), Double.lerp(gathered.1, stretched.1, stretch)))
        }
        let legs = lines([
            leg(hip: (0.5, 0.95), stretched: (0.9, 0.12), gathered: (0.38, 0.0)),
            leg(hip: (0.42, 0.95), stretched: (0.72, 0.02), gathered: (0.26, 0.05)),
            leg(hip: (-0.5, 0.95), stretched: (-0.95, 0.2), gathered: (-0.32, 0.0)),
            leg(hip: (-0.42, 0.95), stretched: (-0.8, 0.08), gathered: (-0.2, 0.05)),
        ])
        let neck = lines([((0.5, 1.12), (0.72, 1.55))])
        let antlers = lines([((0.72, 1.72), (0.6, 2.1)), ((0.66, 1.9), (0.48, 1.98)),
                             ((0.8, 1.72), (0.88, 2.08)), ((0.84, 1.9), (1.0, 1.98))])
        context.stroke(legs, with: .color(Theme.ink), style: style(0.07))
        context.stroke(neck, with: .color(Theme.ink), style: style(0.16))
        context.stroke(antlers, with: .color(Theme.ink), style: style(0.045))

        let body = CGRect(x: min(p(-0.65, 0).x, p(0.65, 0).x), y: p(0, 1.25).y,
                          width: 1.3 * scale, height: 0.42 * scale)
        context.fill(Path(ellipseIn: body), with: .color(Theme.ink))
        let head = p(0.86, 1.62)
        context.fill(Path(ellipseIn: CGRect(x: head.x - 0.18 * scale, y: head.y - 0.1 * scale,
                                            width: 0.36 * scale, height: 0.2 * scale)), with: .color(Theme.ink))
    }
}
