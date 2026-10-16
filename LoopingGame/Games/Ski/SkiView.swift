import SwiftUI

struct SkiView: View {
    let ctx: MiniGameContext
    @State private var model: SkiModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = SkiGenerator.generate(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: SkiModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Ski through the gates") {
            VStack(spacing: 12) {
                gatePips
                Canvas { context, size in draw(in: &context, size: size) }
                    .aspectRatio(SkiTuning.width / SkiTuning.viewHeight, contentMode: .fit)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                SkiSteerSlider(value: model.targetFraction) { model.steer(toFraction: $0) }
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.passedGates) { _, _ in Sound.play(.tick) }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// One pip per gate: green once passed, red if missed.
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
        if index == model.missedGate { return Theme.failure }
        return Theme.surfaceStrong
    }

    private func report(_ outcome: SkiModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if outcome == .lost { Haptics.thud() }
        Task {
            try? await Task.sleep(for: .milliseconds(outcome == .lost ? 450 : 150))
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let tune = SkiTuning.self
        let s = size.width / CGFloat(tune.width)
        let distance = model.distance
        func screen(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: CGFloat(x) * s, y: CGFloat(tune.lookahead - (y - distance)) * s)
        }
        func isVisible(_ y: Double) -> Bool {
            y > distance - tune.skierFromBottom - 1.5 && y < distance + tune.lookahead + 1.5
        }
        func disc(_ c: CGPoint, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }

        // Finish line.
        let finishY = screen(0, model.puzzle.finishY).y
        var finish = Path()
        finish.move(to: CGPoint(x: 0, y: finishY))
        finish.addLine(to: CGPoint(x: size.width, y: finishY))
        context.stroke(finish, with: .color(Theme.success), style: StrokeStyle(lineWidth: max(1.5, 0.04 * s), dash: [8, 6]))

        // Gates: two poles joined by a faint line. Passed gates fade; a missed gate turns red.
        for (index, gate) in model.puzzle.gates.enumerated() where isVisible(gate.y) {
            let missed = model.missedGate == index
            let color = missed ? Theme.failure : Theme.success
            let opacity = index < model.passedGates ? 0.35 : 1
            let left = screen(gate.leftPole, gate.y)
            let right = screen(gate.rightPole, gate.y)
            var line = Path()
            line.move(to: left)
            line.addLine(to: right)
            context.stroke(line, with: .color(color.opacity(0.4 * opacity)), lineWidth: max(1.5, 0.04 * s))
            let pole = 0.09 * s
            context.fill(disc(left, pole), with: .color(color.opacity(opacity)))
            context.fill(disc(right, pole), with: .color(color.opacity(opacity)))
        }

        // Obstacles, drawn at their collision radius.
        var obstacles = Path()
        for obstacle in model.puzzle.obstacles where isVisible(obstacle.y) {
            obstacles.addPath(disc(screen(obstacle.x, obstacle.y), CGFloat(obstacle.radius) * s))
        }
        context.fill(obstacles, with: .color(Theme.ink))
        if let hit = model.hitObstacle {
            let obstacle = model.puzzle.obstacles[hit]
            context.fill(disc(screen(obstacle.x, obstacle.y), CGFloat(obstacle.radius) * s), with: .color(Theme.failure))
        }

        // Skier.
        let skier = screen(model.x, distance)
        let lost = model.outcome == .lost
        context.fill(disc(skier, CGFloat(tune.skierHitRadius) * s * 1.15), with: .color(lost ? Theme.failure : Theme.accent))
    }
}

/// A plain (not spring-loaded) horizontal slider. Its position is the skier's target: dragging
/// the thumb moves it with the finger, and touching elsewhere on the track jumps it there.
private struct SkiSteerSlider: View {
    /// 0...1.
    let value: Double
    let onSteer: (Double) -> Void

    /// Thumb centre minus the touch's start x, so grabbing the thumb off-centre doesn't jump it.
    @State private var grabOffset: CGFloat?

    private let thumb: CGFloat = 48

    var body: some View {
        GeometryReader { proxy in
            let usable = max(proxy.size.width - thumb, 1)
            let thumbX = thumb / 2 + CGFloat(min(max(value, 0), 1)) * usable
            ZStack {
                Capsule()
                    .fill(Theme.surfaceStrong)
                    .frame(height: 12)
                    .padding(.horizontal, thumb / 2 - 6)

                HStack {
                    Image(systemName: "chevron.left")
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.mutedInk.opacity(0.6))
                .padding(.horizontal, 4)

                Circle()
                    .fill(Theme.accent)
                    .overlay(
                        Image(systemName: "figure.skiing.downhill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                    )
                    .frame(width: thumb, height: thumb)
                    .position(x: thumbX, y: proxy.size.height / 2)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if grabOffset == nil {
                            let offset = thumbX - drag.startLocation.x
                            grabOffset = abs(offset) <= thumb / 2 + 8 ? offset : 0
                        }
                        let x = drag.location.x + (grabOffset ?? 0)
                        onSteer(Double(min(max((x - thumb / 2) / usable, 0), 1)))
                    }
                    .onEnded { _ in grabOffset = nil }
            )
        }
        .frame(height: thumb + 8)
    }
}
