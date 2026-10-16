import SwiftUI

struct SpaceshipDefenseView: View {
    let ctx: MiniGameContext
    @State private var model: SpaceshipDefenseModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = SpaceshipDefenseGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: SpaceshipDefenseModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Defend the ship") {
            VStack(spacing: 14) {
                progress
                GeometryReader { proxy in
                    let side = min(proxy.size.width, proxy.size.height)
                    arena(side: side)
                        .frame(width: side, height: side)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                SpaceshipTurnSlider(aim: model.aim) { model.turn(by: $0) }
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in
            model.step(dt: dt)
        }
        .onChange(of: model.destroyed) { _, _ in Haptics.tap() }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// One pip per asteroid; filled pips are destroyed ones.
    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(0..<model.puzzle.count, id: \.self) { index in
                Circle()
                    .fill(index < model.destroyed ? Theme.success : Theme.surfaceStrong)
                    .frame(width: 10, height: 10)
            }
        }
    }

    private func arena(side: CGFloat) -> some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let scale = size.width / 2 - 2
            func point(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: center.x + x * scale, y: center.y + y * scale)
            }
            let disc = Path(ellipseIn: CGRect(x: center.x - scale, y: center.y - scale, width: scale * 2, height: scale * 2))
            context.fill(disc, with: .color(Theme.surface))
            context.stroke(disc, with: .color(Theme.surfaceStrong), lineWidth: 2)
            context.clip(to: disc)

            // Faint aim guide out to the bullet range.
            let heading = model.heading
            var guide = Path()
            guide.move(to: point(cos(heading) * SpaceshipDefensePuzzle.shipRadius, sin(heading) * SpaceshipDefensePuzzle.shipRadius))
            guide.addLine(to: point(cos(heading) * model.puzzle.bulletRange, sin(heading) * model.puzzle.bulletRange))
            context.stroke(guide, with: .color(Theme.accent.opacity(0.22)), style: StrokeStyle(lineWidth: 2, dash: [4, 6]))

            // Asteroids.
            for asteroid in model.asteroids {
                let p = asteroid.position
                var rock = Path()
                let n = asteroid.shape.count
                for i in 0..<n {
                    let a = asteroid.rotation + Double(i) / Double(n) * 2 * .pi
                    let r = asteroid.radius * asteroid.shape[i]
                    let v = point(p.x + cos(a) * r, p.y + sin(a) * r)
                    if i == 0 { rock.move(to: v) } else { rock.addLine(to: v) }
                }
                rock.closeSubpath()
                context.fill(rock, with: .color(Theme.mutedInk.opacity(0.45)))
                context.stroke(rock, with: .color(Theme.mutedInk), lineWidth: 1.5)
            }

            // Bullets.
            let bulletSize = SpaceshipDefensePuzzle.bulletRadius * scale * 1.2
            for bullet in model.bullets {
                let c = point(bullet.x, bullet.y)
                context.fill(
                    Path(ellipseIn: CGRect(x: c.x - bulletSize / 2, y: c.y - bulletSize / 2, width: bulletSize, height: bulletSize)),
                    with: .color(Theme.warning)
                )
            }

            // Explosions: an expanding ring and a fading core.
            for explosion in model.explosions {
                let progress = explosion.age / SpaceshipDefenseModel.explosionDuration
                let c = point(explosion.x, explosion.y)
                let ring = explosion.size * (1 + 1.4 * progress) * scale
                let core = explosion.size * (1 - progress) * scale
                context.stroke(
                    Path(ellipseIn: CGRect(x: c.x - ring, y: c.y - ring, width: ring * 2, height: ring * 2)),
                    with: .color(Theme.warning.opacity(1 - progress)),
                    lineWidth: 3
                )
                context.fill(
                    Path(ellipseIn: CGRect(x: c.x - core, y: c.y - core, width: core * 2, height: core * 2)),
                    with: .color(Theme.warning.opacity(0.6 * (1 - progress)))
                )
            }

            // Ship: a triangle pointing along the heading.
            let nose = SpaceshipDefensePuzzle.shipRadius * 1.25
            let back = SpaceshipDefensePuzzle.shipRadius
            let wing = 2.45  // radians either side of the nose
            var ship = Path()
            ship.move(to: point(cos(heading) * nose, sin(heading) * nose))
            ship.addLine(to: point(cos(heading + wing) * back, sin(heading + wing) * back))
            ship.addLine(to: point(cos(heading) * -back * 0.35, sin(heading) * -back * 0.35))
            ship.addLine(to: point(cos(heading - wing) * back, sin(heading - wing) * back))
            ship.closeSubpath()
            context.fill(ship, with: .color(model.outcome == .lost ? Theme.failure : Theme.accent))
        }
    }

    private func report(_ outcome: SpaceshipDefenseModel.Outcome) {
        guard !reported else { return }
        switch outcome {
        case .playing: return
        case .won: reported = true; ctx.finish(.success)
        case .lost: reported = true; ctx.finish(.failure)
        }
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
                    .fill(Theme.surface)
                    .overlay(Capsule().stroke(Theme.surfaceStrong, lineWidth: 2))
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
