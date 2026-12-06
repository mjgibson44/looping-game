import SwiftUI

struct FlutterView: View {
    let ctx: MiniGameContext
    @State private var model: FlutterModel
    @State private var reported = false
    @State private var bonusReported = false
    /// A finger is down on the board (one flap per touch).
    @State private var touching = false
    @Environment(\.colorScheme) private var colorScheme

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = FlutterGenerator.generate(difficulty: ctx.difficulty, rng: &rng, bonuses: ctx.rules.bonuses)
        _model = State(initialValue: FlutterModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Fly through the gaps") {
            VStack(spacing: 12) {
                VStack(spacing: 12) {
                    gatePips
                    Canvas { context, size in draw(in: &context, size: size) }
                        .aspectRatio(FlutterTuning.viewWidth / (FlutterTuning.viewHeight + FlutterTuning.groundDepth),
                                     contentMode: .fit)
                        // Out to the screen's sides.
                        .clipped()
                        .miniGameEdgeToEdge()
                        .contentShape(Rectangle())
                        // Tapping the board flaps too, on touch-down.
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { _ in
                                    guard !touching else { return }
                                    touching = true
                                    flap()
                                }
                                .onEnded { _ in touching = false }
                        )
                }
                .miniGamePlayArea()
                .frame(maxWidth: .infinity)
                // The board takes what it needs first; the button fills the rest.
                .layoutPriority(1)
                PressButton(
                    title: "Flap",
                    systemImage: "arrow.up",
                    isEnabled: model.outcome == .playing,
                    fillsHeight: true,
                    onPress: { model.flap() }
                )
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.passedGates) { _, _ in Sound.play(.tick) }
        .onChange(of: model.bonusEarned) { _, earned in
            guard earned, !bonusReported else { return }
            bonusReported = true
            ctx.bonus(TimeInterval(FlutterTuning.bonusSeconds))
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private func flap() {
        guard model.outcome == .playing else { return }
        model.flap()
        Haptics.tap()
    }

    /// One pip per gate: green once passed, red where the bird crashed.
    private var gatePips: some View {
        HStack(spacing: 6) {
            ForEach(0..<model.puzzle.gates.count, id: \.self) { index in
                Capsule()
                    .fill(pipColor(index))
                    .frame(width: 16, height: 8)
            }
            Image(systemName: "flag.checkered")
                .font(.caption.weight(.bold))
                .foregroundStyle(model.outcome == .won ? Theme.success : Theme.mutedInk)
        }
    }

    private func pipColor(_ index: Int) -> Color {
        if index < model.passedGates { return Theme.success }
        if model.outcome == .lost, index == model.passedGates { return Theme.failure }
        return Theme.surfaceStrong
    }

    private func report(_ outcome: FlutterModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if outcome == .lost { Haptics.thud() }
        Task {
            try? await Task.sleep(for: .milliseconds(outcome == .lost ? 450 : 150))
            if ctx.rules.scored { ctx.score(model.quality) }
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let t = FlutterTuning.self
        let s = size.width / CGFloat(t.viewWidth)
        let floorY = size.height - CGFloat(t.groundDepth) * s
        func screen(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: CGFloat(x) * s, y: floorY - CGFloat(y) * s)
        }
        let scroll = model.scroll
        let time = model.time

        // Gates: a pipe from the ceiling and one from the floor around each gap.
        // Passed gates fade; the one that was hit turns red.
        for (index, gate) in model.puzzle.gates.enumerated() {
            let left = gate.minX - scroll
            if left > t.viewWidth { break }
            if left + t.pipeWidth < 0 { continue }
            let width = CGFloat(t.pipeWidth) * s
            let topEdge = screen(left, gate.gapTop(at: time))
            let bottomEdge = screen(left, gate.gapBottom(at: time))
            var pipes = Path()
            pipes.addPath(Path(roundedRect: CGRect(x: topEdge.x, y: -s, width: width, height: topEdge.y + s),
                               cornerRadius: s * 0.1))
            pipes.addPath(Path(roundedRect: CGRect(x: bottomEdge.x, y: bottomEdge.y, width: width,
                                                   height: floorY - bottomEdge.y),
                               cornerRadius: s * 0.1))
            let color = model.hitGate == index ? Theme.failure : Theme.ink
            context.fill(pipes, with: .color(color.opacity(index < model.passedGates ? 0.35 : 0.85)))
            // Points duel: a dot at the centre of the gap to aim for.
            if ctx.rules.scored {
                let c = screen(gate.x - scroll, gate.gapCenter(at: time))
                let r = CGFloat(t.aimDotRadius) * s
                context.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                             with: .color(Theme.mutedInk.opacity(index < model.passedGates ? 0.25 : 0.6)))
            }
        }

        // No ground drawn: the floor pipes stand on the paper.

        // The bonus diamond, tucked against a pipe's lip.
        if !model.bonusEarned, let bonus = model.puzzle.bonusPosition(at: time), bonus.x - scroll < t.viewWidth + 0.5 {
            let c = screen(bonus.x - scroll, bonus.y)
            let r = CGFloat(t.bonusRadius) * s * 1.25
            var diamond = Path()
            diamond.move(to: CGPoint(x: c.x, y: c.y - r))
            diamond.addLine(to: CGPoint(x: c.x + r, y: c.y))
            diamond.addLine(to: CGPoint(x: c.x, y: c.y + r))
            diamond.addLine(to: CGPoint(x: c.x - r, y: c.y))
            diamond.closeSubpath()
            context.fill(diamond, with: .color(Theme.warning))
            let label = Text("+\(t.bonusSeconds)")
                .font(.system(size: r * 0.8, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.background)
            context.draw(label, at: c)
        }

        drawBird(at: screen(t.birdX, model.y), s: s, in: &context)
    }

    private static let logoBounds = BrandMark.hand.boundingRect.union(BrandMark.cuff.boundingRect)
    private static let sparks = BrandMark.sparks(length: 1)

    /// The bird: the logo's thumbs-up hand and cuff, in the logo's colours, with a flapping wing on its
    /// back, tilted with its climb or dive. When it crashes the logo's sparks fly off the thumb.
    private func drawBird(at c: CGPoint, s: CGFloat, in context: inout GraphicsContext) {
        let t = FlutterTuning.self
        let (handColor, cuffColor, sparkColor) = BrandMark.colors(dark: colorScheme == .dark)
        let tilt = atan2(model.vy, model.puzzle.speed * 2)
        var k = context
        k.translateBy(x: c.x, y: c.y)
        // Half the old round bird's tilt, so the thumb still reads as a thumbs up in a dive.
        k.rotate(by: .radians(-min(max(tilt, -0.7), 0.5) * 0.5))
        // The logo about as tall as the old round bird was wide, a little taller, centred on the bird.
        let r = CGFloat(t.birdRadius) * s
        let bounds = Self.logoBounds
        let scale = r * 2.3 / bounds.height
        k.scaleBy(x: scale, y: scale)
        k.translateBy(x: -bounds.midX, y: -bounds.midY)

        // A wing from the back of the hand: it beats while flying and holds still after a crash.
        // Swept up with the wing at +0.9 rad, down at -0.35.
        let beat = model.outcome == .playing ? sin(model.time * 2 * .pi * 4) : 0.6
        let angle = 0.275 + 0.625 * beat
        let root = CGPoint(x: 36, y: 50)
        // Pointing back from the root: a curved leading edge out to the tip, then three feather tips
        // scalloped along the trailing edge.
        var wing = Path()
        wing.move(to: CGPoint(x: 0, y: -6))
        wing.addCurve(to: CGPoint(x: -74, y: -16), control1: CGPoint(x: -20, y: -30), control2: CGPoint(x: -56, y: -34))
        wing.addQuadCurve(to: CGPoint(x: -54, y: 2), control: CGPoint(x: -70, y: 4))
        wing.addQuadCurve(to: CGPoint(x: -34, y: 8), control: CGPoint(x: -48, y: 16))
        wing.addQuadCurve(to: CGPoint(x: -14, y: 8), control: CGPoint(x: -26, y: 20))
        wing.addQuadCurve(to: CGPoint(x: 0, y: 6), control: CGPoint(x: -6, y: 14))
        wing.closeSubpath()
        let placed = wing.applying(CGAffineTransform(translationX: root.x, y: root.y).rotated(by: angle))
        // The far wing, behind the hand, a beat behind and fainter.
        let far = wing.applying(CGAffineTransform(translationX: root.x + 10, y: root.y - 4).rotated(by: angle * 0.8 + 0.2))
        k.fill(far, with: .color(cuffColor.opacity(0.5)))
        k.fill(BrandMark.hand, with: .color(handColor))
        k.fill(BrandMark.cuff, with: .color(cuffColor))
        k.fill(placed, with: .color(cuffColor))
        if model.outcome == .lost {
            k.stroke(Self.sparks, with: .color(sparkColor), style: StrokeStyle(lineWidth: 5.2, lineCap: .round))
        }
    }
}
