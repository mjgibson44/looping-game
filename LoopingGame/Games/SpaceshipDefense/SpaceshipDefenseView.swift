import SwiftUI

struct SpaceshipDefenseView: View {
    let ctx: MiniGameContext
    @State private var model: SpaceshipDefenseModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        if ctx.rules.infinite {
            _model = State(initialValue: SpaceshipDefenseModel(endlessSeed: ctx.seed))
        } else {
            var rng = ctx.makeRNG()
            let puzzle = SpaceshipDefenseGenerator.make(difficulty: ctx.difficulty, rng: &rng, bonuses: ctx.rules.bonuses)
            _model = State(initialValue: SpaceshipDefenseModel(puzzle: puzzle))
        }
    }

    var body: some View {
        MiniGameScaffold(headline: "Defend the ship") {
            VStack(spacing: 14) {
                VStack(spacing: 14) {
                    progress
                        .miniGamePlayArea()
                    Canvas { context, size in draw(in: &context, size: size) }
                        .aspectRatio(1, contentMode: .fit)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                SpaceshipTurnSlider(aim: model.aim) { model.turn(by: $0) }
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in
            model.step(dt: dt)
        }
        .onChange(of: model.destroyed) { _, destroyed in
            Haptics.tap()
            if model.isEndless { ctx.progress(destroyed) }
        }
        .onChange(of: model.bonusEarned) { _, earned in
            if earned, ctx.rules.bonuses { ctx.bonus(SpaceshipDefensePuzzle.bonusSeconds) }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// One pip per asteroid; filled pips are destroyed ones. Infinite has no end, so it counts them.
    @ViewBuilder private var progress: some View {
        if model.isEndless {
            Text("\(model.destroyed)")
                .font(.system(.headline, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Theme.mutedInk)
                .contentTransition(.numericText())
        } else {
            pips
        }
    }

    private var pips: some View {
        HStack(spacing: 6) {
            ForEach(0..<model.puzzle.count, id: \.self) { index in
                Circle()
                    .fill(index < model.destroyed ? Theme.success : Theme.surfaceStrong)
                    .frame(width: 10, height: 10)
            }
        }
    }

    private func report(_ outcome: SpaceshipDefenseModel.Outcome) {
        guard !reported else { return }
        switch outcome {
        case .playing: return
        case .won, .lost:
            reported = true
            if ctx.rules.scored { ctx.score(model.quality) }
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }

    // MARK: - Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let scale = size.width / 2
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: center.x + CGFloat(x) * scale, y: center.y + CGFloat(y) * scale)
        }
        func disc(_ c: CGPoint, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }
        let line = max(1.5, scale * 0.008)

        // The play area is the disc the asteroids cross; they slide in from beyond its edge.
        let field = disc(center, scale)
        context.fill(field, with: .color(Theme.surface))
        context.clip(to: field)

        // Aim guide out to the bullet range.
        let heading = model.heading
        let shipRadius = SpaceshipDefensePuzzle.shipRadius
        let range = model.puzzle.bulletRange
        var guide = Path()
        guide.move(to: point(cos(heading) * shipRadius * 1.6, sin(heading) * shipRadius * 1.6))
        guide.addLine(to: point(cos(heading) * range, sin(heading) * range))
        context.stroke(guide, with: .color(Theme.mutedInk.opacity(0.5)), style: StrokeStyle(lineWidth: line, dash: [4, 6]))

        // Asteroids: a lumpy polygon round the collision radius.
        for asteroid in model.asteroids {
            let p = asteroid.position
            let n = asteroid.shape.count
            var rock = Path()
            for i in 0..<n {
                let a = asteroid.rotation + Double(i) / Double(n) * 2 * .pi
                let r = asteroid.radius * asteroid.shape[i]
                let v = point(p.x + cos(a) * r, p.y + sin(a) * r)
                if i == 0 { rock.move(to: v) } else { rock.addLine(to: v) }
            }
            rock.closeSubpath()
            context.fill(rock, with: .color(Theme.ink))
        }

        // The bonus rock: small, in the bonus colour, drifting across a top corner.
        if let p = model.bonusPosition, let bonus = model.puzzle.bonus {
            let n = bonus.shape.count
            let spin = (model.bonusAge ?? 0) * 1.5 * bonus.direction
            var rock = Path()
            for i in 0..<n {
                let a = spin + Double(i) / Double(n) * 2 * .pi
                let r = SpaceshipDefensePuzzle.bonusRadius * bonus.shape[i]
                let v = point(p.x + cos(a) * r, p.y + sin(a) * r)
                if i == 0 { rock.move(to: v) } else { rock.addLine(to: v) }
            }
            rock.closeSubpath()
            context.fill(rock, with: .color(Theme.warning))
        }

        // Bullets, at their collision radius.
        let bulletR = CGFloat(SpaceshipDefensePuzzle.bulletRadius) * scale
        for bullet in model.bullets {
            context.fill(disc(point(bullet.x, bullet.y), bulletR), with: .color(Theme.accent))
        }

        // Explosions: one ring that grows and fades. The ship's own is the failure colour.
        for explosion in model.explosions {
            let progress = min(max(explosion.age / SpaceshipDefenseModel.explosionDuration, 0), 1)
            let isShip = explosion.x == 0 && explosion.y == 0
            let r = CGFloat(explosion.size * (1 + 0.8 * progress)) * scale
            let color = isShip ? Theme.failure : explosion.bonus ? Theme.warning : Theme.ink
            context.stroke(disc(point(explosion.x, explosion.y), r),
                           with: .color(color.opacity(1 - progress)),
                           lineWidth: line)
            if explosion.bonus {
                let label = Text("+\(Int(SpaceshipDefensePuzzle.bonusSeconds))")
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.warning.opacity(1 - progress))
                context.draw(label, at: point(explosion.x * 0.86, explosion.y * 0.86))
            }
        }

        // Ship: an arrowhead inside its collision radius, nose where the bullets leave.
        let wing = 2.45  // radians either side of the nose
        var ship = Path()
        ship.move(to: point(cos(heading) * shipRadius, sin(heading) * shipRadius))
        ship.addLine(to: point(cos(heading + wing) * shipRadius, sin(heading + wing) * shipRadius))
        ship.addLine(to: point(cos(heading) * -shipRadius * 0.35, sin(heading) * -shipRadius * 0.35))
        ship.addLine(to: point(cos(heading - wing) * shipRadius, sin(heading - wing) * shipRadius))
        ship.closeSubpath()
        context.fill(ship, with: .color(model.outcome == .lost ? Theme.failure : Theme.accent))
    }
}

/// A spring-loaded turn control. Dragging the thumb sideways spins the ship (one track width is a
/// full turn) and letting go springs the thumb back to the middle while the ship keeps its heading,
/// so the ship can be spun round endlessly with repeated swipes. The thumb shows the ship's heading.
private struct SpaceshipTurnSlider: View {
    let aim: Double
    let onTurn: (Double) -> Void

    @State private var offset: CGFloat = 0
    @State private var lastX: CGFloat?

    private let thumb: CGFloat = 44

    var body: some View {
        GeometryReader { proxy in
            let usable = max(proxy.size.width - thumb, 1)
            let centre = proxy.size.width / 2
            ZStack {
                Capsule()
                    .fill(Theme.surfaceStrong)
                    .frame(height: 14)
                    .padding(.horizontal, thumb / 2 - 7)

                HStack {
                    Image(systemName: "arrow.counterclockwise")
                    Spacer()
                    Image(systemName: "arrow.clockwise")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
                .padding(.horizontal, 2)
                .offset(y: thumb / 2 + 12)

                Circle()
                    .fill(Theme.accent)
                    .overlay(
                        Image(systemName: "location.north.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .rotationEffect(.degrees(aim * 360))
                    )
                    .frame(width: thumb, height: thumb)
                    .offset(x: offset)
            }
            .frame(width: proxy.size.width, height: thumb)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let x = drag.location.x
                        if let lastX { onTurn(Double((x - lastX) / usable)) }
                        lastX = x
                        offset = min(max(drag.translation.width, -usable / 2), usable / 2)
                    }
                    .onEnded { _ in
                        lastX = nil
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { offset = 0 }
                    }
            )
            .position(x: centre, y: thumb / 2)
        }
        .frame(height: thumb + 24)
    }
}
