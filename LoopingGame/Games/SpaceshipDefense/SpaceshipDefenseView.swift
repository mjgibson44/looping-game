import SwiftUI

struct SpaceshipDefenseView: View {
    let ctx: MiniGameContext
    @State private var model: SpaceshipDefenseModel
    @State private var reported = false
    /// Cosmetic scenery (stars, nebulae, planet, craters). Built from its own RNG, so it never
    /// touches the puzzle's random sequence.
    private let decor: SpaceshipDecor

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = SpaceshipDefenseGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: SpaceshipDefenseModel(puzzle: puzzle))
        decor = SpaceshipDecor(seed: ctx.seed, asteroidCount: puzzle.count)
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
                let done = index < model.destroyed
                Circle()
                    .fill(done ? AnyShapeStyle(Theme.success.deepGradient) : AnyShapeStyle(Theme.surfaceStrong))
                    .overlay(Circle().strokeBorder(.white.opacity(done ? 0.35 : 0), lineWidth: 1))
                    .frame(width: 10, height: 10)
                    .shadow(color: done ? Theme.success.opacity(0.5) : .clear, radius: 3)
            }
        }
    }

    private func arena(side: CGFloat) -> some View {
        Canvas { context, size in draw(in: &context, size: size) }
            // A static glow behind the disc (kept off the Canvas so it isn't re-blurred every frame).
            .background(
                Circle()
                    .fill(Color(red: 0.05, green: 0.06, blue: 0.16))
                    .padding(2)
                    .shadow(color: Color.indigo.opacity(0.45), radius: 12)
            )
    }

    private func report(_ outcome: SpaceshipDefenseModel.Outcome) {
        guard !reported else { return }
        switch outcome {
        case .playing: return
        case .won: reported = true; ctx.finish(.success)
        case .lost: reported = true; ctx.finish(.failure)
        }
    }

    // MARK: - Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let scale: CGFloat = size.width / 2 - 2
        let time = model.time
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: center.x + CGFloat(x) * scale, y: center.y + CGFloat(y) * scale)
        }
        let discRect = CGRect(x: center.x - scale, y: center.y - scale, width: scale * 2, height: scale * 2)
        let disc = Path(ellipseIn: discRect)

        var space = context
        space.clip(to: disc)
        drawBackdrop(&space, center: center, scale: scale, time: time)

        // Faint aim guide out to the bullet range.
        let heading = model.heading
        let shipRadius = SpaceshipDefensePuzzle.shipRadius
        let range = model.puzzle.bulletRange
        var guide = Path()
        guide.move(to: point(cos(heading) * shipRadius * 1.4, sin(heading) * shipRadius * 1.4))
        guide.addLine(to: point(cos(heading) * range, sin(heading) * range))
        space.stroke(guide, with: .color(Color.cyan.opacity(0.28)), style: StrokeStyle(lineWidth: 2, dash: [4, 6]))

        for asteroid in model.asteroids {
            drawAsteroid(&space, asteroid, at: point(asteroid.position.x, asteroid.position.y), scale: scale)
        }
        for bullet in model.bullets {
            drawBullet(&space, bullet, at: point(bullet.x, bullet.y), scale: scale)
        }
        for explosion in model.explosions {
            drawExplosion(&space, explosion, at: point(explosion.x, explosion.y), scale: scale)
        }
        drawShip(&space, at: center, heading: heading, scale: scale, time: time)

        // Vignette, then a glowing rim.
        space.fill(disc, with: .radialGradient(
            Gradient(stops: [
                .init(color: .clear, location: 0.7),
                .init(color: .black.opacity(0.4), location: 1),
            ]),
            center: center, startRadius: 0, endRadius: scale
        ))
        context.stroke(disc, with: .linearGradient(
            Gradient(colors: [Color.cyan.opacity(0.85), Color.indigo, Color.purple.opacity(0.85)]),
            startPoint: CGPoint(x: discRect.minX, y: discRect.minY),
            endPoint: CGPoint(x: discRect.maxX, y: discRect.maxY)
        ), lineWidth: 3)
    }

    /// Deep space: a gradient, two soft nebulae, a ringed planet half off the edge and twinkling stars.
    private func drawBackdrop(_ context: inout GraphicsContext, center: CGPoint, scale: CGFloat, time: Double) {
        let full = CGRect(x: center.x - scale, y: center.y - scale, width: scale * 2, height: scale * 2)
        context.fill(Path(full), with: .radialGradient(
            Gradient(colors: [Color(red: 0.11, green: 0.12, blue: 0.30), Color(red: 0.03, green: 0.03, blue: 0.10)]),
            center: center, startRadius: 0, endRadius: scale
        ))

        for nebula in decor.nebulae {
            let c = CGPoint(x: center.x + CGFloat(nebula.x) * scale, y: center.y + CGFloat(nebula.y) * scale)
            let r = CGFloat(nebula.radius) * scale
            let tint = Color(hue: nebula.hue, saturation: 0.7, brightness: 0.85)
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                with: .radialGradient(Gradient(colors: [tint.opacity(0.28), tint.opacity(0)]),
                                      center: c, startRadius: 0, endRadius: r)
            )
        }

        drawPlanet(&context, center: center, scale: scale)

        // Stars turn very slowly round the ship; each group twinkles on its own phase.
        let drift = time * 0.012
        for group in 0..<SpaceshipDecor.starGroups {
            let phase = Double(group) * 1.7
            let brightness = 0.55 + 0.45 * sin(time * (1.3 + 0.35 * Double(group)) + phase)
            var path = Path()
            for star in decor.stars where star.group == group {
                let a = star.angle + drift
                let x = center.x + CGFloat(cos(a) * star.distance) * scale
                let y = center.y + CGFloat(sin(a) * star.distance) * scale
                let r = CGFloat(star.size) * scale
                path.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            }
            context.fill(path, with: .color(Color.white.opacity(brightness)))
        }
        // A few bright stars get a soft halo and a sparkle.
        for (index, star) in decor.stars.enumerated() where star.size > 0.009 {
            let a = star.angle + drift
            let c = CGPoint(x: center.x + CGFloat(cos(a) * star.distance) * scale,
                            y: center.y + CGFloat(sin(a) * star.distance) * scale)
            let twinkle = 0.5 + 0.5 * sin(time * 2.1 + Double(index))
            let halo = CGFloat(star.size) * scale * CGFloat(3.5 + 1.5 * twinkle)
            let tint = Color(red: 0.75, green: 0.85, blue: 1.0)
            context.fill(
                Path(ellipseIn: CGRect(x: c.x - halo, y: c.y - halo, width: halo * 2, height: halo * 2)),
                with: .radialGradient(Gradient(colors: [tint.opacity(0.5 * twinkle), tint.opacity(0)]),
                                      center: c, startRadius: 0, endRadius: halo)
            )
            var sparkle = Path()
            sparkle.move(to: CGPoint(x: c.x - halo, y: c.y))
            sparkle.addLine(to: CGPoint(x: c.x + halo, y: c.y))
            sparkle.move(to: CGPoint(x: c.x, y: c.y - halo))
            sparkle.addLine(to: CGPoint(x: c.x, y: c.y + halo))
            context.stroke(sparkle, with: .color(tint.opacity(0.55 * twinkle)), lineWidth: 0.6)
        }
    }

    private func drawPlanet(_ context: inout GraphicsContext, center: CGPoint, scale: CGFloat) {
        let planet = decor.planet
        let c = CGPoint(x: center.x + CGFloat(cos(planet.angle) * planet.distance) * scale,
                        y: center.y + CGFloat(sin(planet.angle) * planet.distance) * scale)
        let r = CGFloat(planet.radius) * scale
        let planetColor = Color(hue: planet.hue, saturation: 0.5, brightness: 0.8)
        let ringColor = Color(hue: planet.hue + 0.08, saturation: 0.3, brightness: 0.95)

        var ringLayer = context
        ringLayer.translateBy(x: c.x, y: c.y)
        ringLayer.rotate(by: .radians(planet.ringTilt))
        ringLayer.scaleBy(x: 1, y: 0.28)
        let ringRadius = r * 1.65
        var back = Path()
        back.addArc(center: .zero, radius: ringRadius, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        ringLayer.stroke(back, with: .color(ringColor.opacity(0.35)), lineWidth: r * 0.32)

        // Lit from the ship's side of the disc.
        let toward = CGPoint(x: (center.x - c.x), y: (center.y - c.y))
        let length = max(CGFloat(hypot(Double(toward.x), Double(toward.y))), 1)
        let light = CGPoint(x: c.x + toward.x / length * r * 0.45, y: c.y + toward.y / length * r * 0.45)
        var planetLayer = context
        planetLayer.opacity = 0.75
        planetLayer.fill(
            Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
            with: .radialGradient(Gradient(colors: [planetColor.mix(with: .white, by: 0.25), planetColor, planetColor.mix(with: .black, by: 0.75)]),
                                  center: light, startRadius: 0, endRadius: r * 1.5)
        )
        // Soft cloud bands.
        var bands = Path()
        for k in 0..<3 {
            let y = c.y + r * (CGFloat(k) * 0.38 - 0.42)
            bands.addEllipse(in: CGRect(x: c.x - r * 0.85, y: y, width: r * 1.7, height: r * 0.12))
        }
        var bandLayer = planetLayer
        bandLayer.clip(to: Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)))
        bandLayer.fill(bands, with: .color(Color.white.opacity(0.12)))

        var front = Path()
        front.addArc(center: .zero, radius: ringRadius, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
        ringLayer.stroke(front, with: .color(ringColor.opacity(0.55)), lineWidth: r * 0.32)
    }

    /// A lumpy rock lit from the top left, with craters that turn with it and a faint dust trail.
    private func drawAsteroid(_ context: inout GraphicsContext, _ asteroid: SpaceshipDefenseModel.Asteroid,
                              at c: CGPoint, scale: CGFloat) {
        let n = asteroid.shape.count
        guard n > 2 else { return }
        let radius = CGFloat(asteroid.radius) * scale
        let palette = SpaceshipDecor.rock

        // Dust trail pointing back out the way it came.
        let distance = max(asteroid.distance, 0.0001)
        let outward = CGPoint(x: CGFloat(asteroid.position.x / distance), y: CGFloat(asteroid.position.y / distance))
        let tailEnd = CGPoint(x: c.x + outward.x * radius * 3.2, y: c.y + outward.y * radius * 3.2)
        var tail = Path()
        tail.move(to: c)
        tail.addLine(to: tailEnd)
        context.stroke(tail, with: .linearGradient(
            Gradient(colors: [palette.light.opacity(0.28), palette.light.opacity(0)]),
            startPoint: c, endPoint: tailEnd
        ), style: StrokeStyle(lineWidth: radius * 1.3, lineCap: .round))

        // Smooth outline through the midpoints of the lumpy polygon.
        var vertices: [CGPoint] = []
        vertices.reserveCapacity(n)
        for i in 0..<n {
            let a = asteroid.rotation + Double(i) / Double(n) * 2 * .pi
            let r = radius * CGFloat(asteroid.shape[i])
            vertices.append(CGPoint(x: c.x + CGFloat(cos(a)) * r, y: c.y + CGFloat(sin(a)) * r))
        }
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        var rock = Path()
        rock.move(to: mid(vertices[n - 1], vertices[0]))
        for i in 0..<n {
            rock.addQuadCurve(to: mid(vertices[i], vertices[(i + 1) % n]), control: vertices[i])
        }
        rock.closeSubpath()
        let lightCenter = CGPoint(x: c.x - radius * 0.4, y: c.y - radius * 0.45)
        context.fill(rock, with: .radialGradient(
            Gradient(colors: [palette.light, palette.mid, palette.dark]),
            center: lightCenter, startRadius: 0, endRadius: radius * 1.6
        ))

        // Craters: a dark bowl with its lit inner wall on the far side.
        if asteroid.id < decor.craters.count {
            for crater in decor.craters[asteroid.id] {
                let a = crater.angle + asteroid.rotation
                let d = CGFloat(crater.distance) * radius
                let p = CGPoint(x: c.x + CGFloat(cos(a)) * d, y: c.y + CGFloat(sin(a)) * d)
                let cr = CGFloat(crater.size) * radius
                context.fill(Path(ellipseIn: CGRect(x: p.x - cr, y: p.y - cr, width: cr * 2, height: cr * 2)),
                             with: .color(palette.dark.opacity(0.85)))
                let inner = cr * 0.72
                let q = CGPoint(x: p.x + cr * 0.22, y: p.y + cr * 0.22)
                context.fill(Path(ellipseIn: CGRect(x: q.x - inner, y: q.y - inner, width: inner * 2, height: inner * 2)),
                             with: .color(palette.mid.opacity(0.9)))
            }
        }
        context.stroke(rock, with: .color(palette.outline), lineWidth: 1)
    }

    /// A hot round with a soft glow and a short trail.
    private func drawBullet(_ context: inout GraphicsContext, _ bullet: SpaceshipDefenseModel.Bullet,
                            at c: CGPoint, scale: CGFloat) {
        let r = CGFloat(SpaceshipDefensePuzzle.bulletRadius) * scale * 0.6
        let tailLength = scale * 0.11
        let tailEnd = CGPoint(x: c.x - CGFloat(bullet.dx) * tailLength, y: c.y - CGFloat(bullet.dy) * tailLength)
        var trail = Path()
        trail.move(to: c)
        trail.addLine(to: tailEnd)
        context.stroke(trail, with: .linearGradient(
            Gradient(colors: [Theme.warning.opacity(0.9), Theme.warning.opacity(0)]),
            startPoint: c, endPoint: tailEnd
        ), style: StrokeStyle(lineWidth: r * 1.4, lineCap: .round))

        let glow = r * 3.2
        context.fill(
            Path(ellipseIn: CGRect(x: c.x - glow, y: c.y - glow, width: glow * 2, height: glow * 2)),
            with: .radialGradient(Gradient(colors: [Color.yellow.opacity(0.55), Theme.warning.opacity(0)]),
                                  center: c, startRadius: 0, endRadius: glow)
        )
        context.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                     with: .color(Color(red: 1, green: 0.97, blue: 0.8)))
    }

    /// A white-hot flash, an expanding shock ring and tumbling debris.
    private func drawExplosion(_ context: inout GraphicsContext, _ explosion: SpaceshipDefenseModel.Explosion,
                               at c: CGPoint, scale: CGFloat) {
        let progress = min(max(explosion.age / SpaceshipDefenseModel.explosionDuration, 0), 1)
        let fade = 1 - progress
        let size = CGFloat(explosion.size) * scale
        let isShip = explosion.x == 0 && explosion.y == 0

        let flash = size * CGFloat(1.1 + 1.5 * progress)
        context.fill(
            Path(ellipseIn: CGRect(x: c.x - flash, y: c.y - flash, width: flash * 2, height: flash * 2)),
            with: .radialGradient(
                Gradient(colors: [
                    Color.white.opacity(0.95 * fade),
                    Color.yellow.opacity(0.8 * fade),
                    Theme.warning.opacity(0.45 * fade),
                    Theme.warning.opacity(0),
                ]),
                center: c, startRadius: 0, endRadius: flash
            )
        )
        let ring = size * CGFloat(1 + 1.6 * progress)
        context.stroke(
            Path(ellipseIn: CGRect(x: c.x - ring, y: c.y - ring, width: ring * 2, height: ring * 2)),
            with: .color(Color(red: 1, green: 0.75, blue: 0.4).opacity(fade)),
            lineWidth: CGFloat(0.5 + 2.5 * fade)
        )

        // Debris: deterministic per explosion position.
        let seed = SpaceshipDecor.hash01(explosion.x * 127.1 + explosion.y * 311.7)
        let pieces = isShip ? 10 : 7
        let chunkColor: Color = isShip ? Color(red: 0.75, green: 0.78, blue: 0.86) : SpaceshipDecor.rock.mid
        var chunks = Path()
        var sparks = Path()
        for k in 0..<pieces {
            let j = SpaceshipDecor.hash01(Double(k) * 12.9898 + seed * 78.233)
            let spread: Double = Double(k) / Double(pieces) * 2 * Double.pi
            let angle: Double = seed * 2 * Double.pi + spread + (j - 0.5) * 0.6
            let direction = CGPoint(x: CGFloat(cos(angle)), y: CGFloat(sin(angle)))
            let reach = size * CGFloat((0.3 + 2.0 * progress) * (0.75 + 0.5 * j))
            let p = CGPoint(x: c.x + direction.x * reach, y: c.y + direction.y * reach)
            let chunk = size * CGFloat(0.22 * (1 - 0.5 * progress) * (0.7 + 0.6 * j))
            let spin = angle + progress * 6 * (j - 0.5)
            var quad: [CGPoint] = []
            for corner in 0..<4 {
                let ca = spin + Double(corner) * .pi / 2
                let cr = chunk * CGFloat(corner % 2 == 0 ? 1.0 : 0.7)
                quad.append(CGPoint(x: p.x + CGFloat(cos(ca)) * cr, y: p.y + CGFloat(sin(ca)) * cr))
            }
            chunks.addLines(quad)
            chunks.closeSubpath()
            // A spark streak ahead of every other chunk.
            if k % 2 == 0 {
                let sparkReach = reach * 1.35
                let s0 = CGPoint(x: c.x + direction.x * sparkReach * 0.8, y: c.y + direction.y * sparkReach * 0.8)
                let s1 = CGPoint(x: c.x + direction.x * sparkReach, y: c.y + direction.y * sparkReach)
                sparks.move(to: s0)
                sparks.addLine(to: s1)
            }
        }
        var debris = context
        debris.opacity = fade
        debris.fill(chunks, with: .color(chunkColor))
        debris.stroke(chunks, with: .color(SpaceshipDecor.rock.outline), lineWidth: 0.6)
        debris.stroke(sparks, with: .color(Color.yellow), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
    }

    /// The ship in its own frame: +x is the nose. Swept wings with nav lights, a shaded hull,
    /// a glass canopy and a flickering engine flame.
    private func drawShip(_ context: inout GraphicsContext, at center: CGPoint, heading: Double, scale: CGFloat,
                          time: Double) {
        let u = CGFloat(SpaceshipDefensePuzzle.shipRadius) * scale
        let lost = model.outcome == .lost
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * u, y: y * u) }

        // Shield glow, in screen space.
        if !lost {
            let shield = u * 1.7
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - shield, y: center.y - shield, width: shield * 2, height: shield * 2)),
                with: .radialGradient(Gradient(colors: [Color.cyan.opacity(0.22), Color.cyan.opacity(0)]),
                                      center: center, startRadius: u * 0.6, endRadius: shield)
            )
        }

        var k = context
        k.translateBy(x: center.x, y: center.y)
        k.rotate(by: .radians(heading))

        // Engine flame.
        if !lost {
            let flicker = 0.85 + 0.1 * sin(time * 53) + 0.06 * sin(time * 31 + 1.3)
            let length = 0.8 * CGFloat(flicker)
            let base: CGFloat = -0.66
            var flame = Path()
            flame.move(to: p(base, -0.17))
            flame.addQuadCurve(to: p(base - length, 0), control: p(base - length * 0.45, -0.22))
            flame.addQuadCurve(to: p(base, 0.17), control: p(base - length * 0.45, 0.22))
            flame.closeSubpath()
            k.fill(flame, with: .linearGradient(
                Gradient(colors: [Color.white, Color.yellow, Theme.warning, Theme.warning.opacity(0)]),
                startPoint: p(base, 0), endPoint: p(base - length, 0)
            ))
        }

        let hullLight = lost ? Color(red: 1, green: 0.7, blue: 0.68) : Color(red: 0.95, green: 0.96, blue: 1.0)
        let hullMid = lost ? Theme.failure : Color(red: 0.72, green: 0.76, blue: 0.86)
        let hullDark = lost ? Theme.failure.deepened() : Color(red: 0.42, green: 0.47, blue: 0.6)
        let wingColor = lost ? Theme.failure : Theme.accent
        let outline = Color.black.opacity(0.4)

        // Wings.
        for side: CGFloat in [-1, 1] {
            var wing = Path()
            wing.move(to: p(0.3, 0.16 * side))
            wing.addLine(to: p(-0.42, 0.86 * side))
            wing.addLine(to: p(-0.7, 0.86 * side))
            wing.addLine(to: p(-0.56, 0.2 * side))
            wing.closeSubpath()
            k.fill(wing, with: .linearGradient(
                Gradient(colors: [wingColor.mix(with: .white, by: 0.2), wingColor.deepened()]),
                startPoint: p(0, 0.2 * side), endPoint: p(0, 0.86 * side)
            ))
            k.stroke(wing, with: .color(outline), lineWidth: 0.75)
        }
        // Blinking nav lights on the wing tips: red to port, green to starboard.
        let blink = sin(time * 5) > 0.2 || lost
        for (side, color) in [(CGFloat(-1), Color.red), (CGFloat(1), Color.green)] {
            let light = p(-0.58, 0.84 * side)
            let r = u * (blink ? 0.11 : 0.08)
            k.fill(Path(ellipseIn: CGRect(x: light.x - r, y: light.y - r, width: r * 2, height: r * 2)),
                   with: .color(color.opacity(blink ? 1 : 0.45)))
        }

        // Nozzle, then the fuselage over it.
        k.fill(Path(roundedRect: CGRect(x: -0.76 * u, y: -0.18 * u, width: 0.2 * u, height: 0.36 * u),
                    cornerRadius: 0.06 * u),
               with: .color(Color(white: 0.25)))
        var hull = Path()
        hull.move(to: p(1.38, 0))
        hull.addQuadCurve(to: p(0.25, -0.31), control: p(0.95, -0.31))
        hull.addLine(to: p(-0.6, -0.26))
        hull.addQuadCurve(to: p(-0.6, 0.26), control: p(-0.72, 0))
        hull.addLine(to: p(0.25, 0.31))
        hull.addQuadCurve(to: p(1.38, 0), control: p(0.95, 0.31))
        hull.closeSubpath()
        k.fill(hull, with: .linearGradient(
            Gradient(colors: [hullLight, hullMid, hullDark]),
            startPoint: p(0, -0.31), endPoint: p(0, 0.31)
        ))
        // Racing stripe down the spine.
        k.fill(Path(roundedRect: CGRect(x: -0.52 * u, y: -0.05 * u, width: 0.72 * u, height: 0.1 * u),
                    cornerRadius: 0.05 * u),
               with: .color(wingColor.opacity(0.9)))
        k.stroke(hull, with: .color(outline), lineWidth: 0.75)

        // Canopy with a glint.
        let canopy = CGRect(x: 0.28 * u, y: -0.16 * u, width: 0.62 * u, height: 0.32 * u)
        k.fill(Path(ellipseIn: canopy), with: .linearGradient(
            Gradient(colors: [Color(red: 0.6, green: 0.92, blue: 1.0), Color(red: 0.1, green: 0.3, blue: 0.65)]),
            startPoint: CGPoint(x: canopy.midX, y: canopy.minY), endPoint: CGPoint(x: canopy.midX, y: canopy.maxY)
        ))
        k.stroke(Path(ellipseIn: canopy), with: .color(Color(red: 0.08, green: 0.16, blue: 0.32).opacity(0.7)),
                 lineWidth: 0.6)
        k.fill(Path(ellipseIn: CGRect(x: 0.45 * u, y: -0.12 * u, width: 0.26 * u, height: 0.08 * u)),
               with: .color(Color.white.opacity(0.75)))
    }
}

// MARK: - Scenery

/// Seeded, purely cosmetic scenery for one round.
private struct SpaceshipDecor {
    struct Star {
        let angle: Double
        let distance: Double
        let size: Double
        let group: Int
    }

    struct Crater {
        let angle: Double
        /// Fraction of the asteroid's radius from its centre.
        let distance: Double
        /// Fraction of the asteroid's radius.
        let size: Double
    }

    struct Nebula {
        let x: Double
        let y: Double
        let radius: Double
        let hue: Double
    }

    struct Planet {
        let angle: Double
        let distance: Double
        let radius: Double
        let hue: Double
        let ringTilt: Double
    }

    struct RockPalette {
        let light: Color
        let mid: Color
        let dark: Color
        let outline: Color
    }

    static let starGroups = 4
    static let rock = RockPalette(
        light: Color(red: 0.74, green: 0.67, blue: 0.6),
        mid: Color(red: 0.5, green: 0.44, blue: 0.4),
        dark: Color(red: 0.26, green: 0.22, blue: 0.21),
        outline: Color(red: 0.16, green: 0.13, blue: 0.13)
    )

    let stars: [Star]
    /// Indexed by asteroid id (its spawn index).
    let craters: [[Crater]]
    let nebulae: [Nebula]
    let planet: Planet

    init(seed: UInt64, asteroidCount: Int) {
        var rng = SeededRNG(seed: seed ^ 0x5EED_DEC0_57A2_F1E1)
        var stars: [Star] = []
        for index in 0..<80 {
            let distance = rng.unit().squareRoot()
            let angle = rng.unit() * 2 * .pi
            let big = rng.chance(0.08)
            let size = big ? 0.0095 + 0.003 * rng.unit() : 0.0035 + 0.0045 * rng.unit()
            stars.append(Star(angle: angle, distance: distance, size: size, group: index % Self.starGroups))
        }
        self.stars = stars

        var craters: [[Crater]] = []
        for _ in 0..<max(asteroidCount, 0) {
            let count = 2 + Int(rng.unit() * 2.99)
            var set: [Crater] = []
            for _ in 0..<count {
                set.append(Crater(angle: rng.unit() * 2 * .pi,
                                  distance: 0.15 + 0.4 * rng.unit(),
                                  size: 0.16 + 0.14 * rng.unit()))
            }
            craters.append(set)
        }
        self.craters = craters

        let nebulaHues: [Double] = [0.78, 0.52, 0.9]
        var nebulae: [Nebula] = []
        for k in 0..<2 {
            let a = rng.unit() * 2 * .pi
            let d = 0.35 + 0.35 * rng.unit()
            nebulae.append(Nebula(x: cos(a) * d, y: sin(a) * d, radius: 0.55 + 0.25 * rng.unit(),
                                  hue: nebulaHues[(k + Int(rng.unit() * 3)) % nebulaHues.count]))
        }
        self.nebulae = nebulae

        let planetHues: [Double] = [0.06, 0.55, 0.12, 0.85]
        planet = Planet(angle: rng.unit() * 2 * .pi, distance: 0.96, radius: 0.2 + 0.05 * rng.unit(),
                        hue: planetHues[Int(rng.unit() * 3.99)], ringTilt: (rng.unit() - 0.5) * 0.8)
    }

    /// A fixed hash to 0..<1, for decoration only.
    static func hash01(_ value: Double) -> Double {
        let s = sin(value) * 43758.5453
        return s - floor(s)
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
                    .fill(LinearGradient(colors: [Theme.surfaceStrong, Theme.surface], startPoint: .top, endPoint: .bottom))
                    .overlay(Capsule().stroke(Theme.mutedInk.opacity(0.25), lineWidth: 1))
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
                    .fill(Theme.accent.deepGradient)
                    .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 1.5))
                    .overlay(
                        Image(systemName: "location.north.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .rotationEffect(.degrees(aim * 360))
                    )
                    .shadow(color: .black.opacity(0.22), radius: 5, y: 3)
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
