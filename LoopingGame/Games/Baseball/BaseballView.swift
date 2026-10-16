import SwiftUI

struct BaseballView: View {
    let ctx: MiniGameContext
    @State private var model: BaseballModel
    @State private var reported = false
    @Environment(\.colorScheme) private var colorScheme

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = BaseballGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: BaseballModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Hit \(model.puzzle.hitsNeeded) pitches") {
            VStack(spacing: 14) {
                scoreboard
                Canvas { context, size in draw(in: &context, size: size) }
                    .aspectRatio(0.8, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    .background(
                        RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                            .fill(Theme.surface)
                            .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                PressButton(
                    title: "Swing",
                    systemImage: "figure.baseball",
                    isEnabled: model.canSwing,
                    onPress: { model.swing() }
                )
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.hits) { _, _ in Haptics.thud() }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private var scoreboard: some View {
        HStack {
            pips(label: "Hits", filled: model.hits, total: model.puzzle.hitsNeeded, color: Theme.success)
            Spacer()
            pips(label: "Strikes", filled: model.strikes, total: model.puzzle.strikesAllowed, color: Theme.failure)
        }
    }

    private func pips(label: String, filled: Int, total: Int, color: Color) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
            ForEach(0..<total, id: \.self) { index in
                Circle()
                    .fill(index < filled ? color : Theme.surfaceStrong)
                    .frame(width: 12, height: 12)
            }
        }
    }

    private func report(_ outcome: BaseballModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        ctx.finish(outcome == .won ? .success : .failure)
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        // Field units are 0...1 in both axes, stretched to the canvas (it is nearly square).
        let frame = BaseballFrame(size: size)
        let palette = BaseballPalette(scheme: colorScheme)

        drawGrass(&context, frame: frame, palette: palette)
        drawInfield(&context, frame: frame, palette: palette)
        drawCatcher(&context, frame: frame, palette: palette)
        drawPitcher(&context, frame: frame, palette: palette)
        drawBatter(&context, frame: frame, palette: palette)
        drawBall(&context, frame: frame, palette: palette)
        drawResult(&context, frame: frame, palette: palette)
    }

    /// Two-tone mown stripes over a soft vertical gradient.
    private func drawGrass(_ context: inout GraphicsContext, frame: BaseballFrame, palette: BaseballPalette) {
        let size = frame.size
        context.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [palette.grassTop, palette.grassBottom]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        let bands = 12
        let bandHeight = size.height / CGFloat(bands)
        var stripes = Path()
        for band in stride(from: 0, to: bands, by: 2) {
            stripes.addRect(CGRect(x: 0, y: CGFloat(band) * bandHeight, width: size.width, height: bandHeight))
        }
        context.fill(stripes, with: .color(palette.stripe))
    }

    /// Dirt base paths around an infield-grass diamond, chalk foul lines, bases, the mound and home.
    private func drawInfield(_ context: inout GraphicsContext, frame: BaseballFrame, palette: BaseballPalette) {
        let unit = frame.unit
        let plateY = BaseballPuzzle.plateY
        let dirtShading = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [palette.dirtLight, palette.dirtDark]),
            startPoint: frame.point(0.5, 0), endPoint: frame.point(0.5, 1)
        )

        // Infield dirt: a diamond with home plate at the bottom corner.
        context.fill(frame.diamond(center: (0.5, 0.5), halfWidth: 0.47, halfHeight: 0.47), with: dirtShading)
        // Infield grass inside the base paths, striped like the outfield.
        let infield = frame.diamond(center: (0.5, 0.47), halfWidth: 0.33, halfHeight: 0.33)
        context.fill(infield, with: .color(palette.grassTop))
        var striped = context
        striped.clip(to: infield)
        let bandHeight = frame.size.height / 12
        var stripes = Path()
        for band in stride(from: 1, to: 12, by: 2) {
            stripes.addRect(CGRect(x: 0, y: CGFloat(band) * bandHeight, width: frame.size.width, height: bandHeight))
        }
        striped.fill(stripes, with: .color(palette.stripe))

        // A dirt circle around home plate.
        let homeRadius = unit * 0.17
        let homeCenter = frame.point(0.5, plateY)
        context.fill(Path(ellipseIn: CGRect(x: homeCenter.x - homeRadius, y: homeCenter.y - homeRadius,
                                            width: homeRadius * 2, height: homeRadius * 2)),
                     with: .radialGradient(Gradient(colors: [palette.dirtLight, palette.dirtDark]),
                                           center: homeCenter, startRadius: 0, endRadius: homeRadius))

        // Foul lines from home out past first and third.
        let chalk = StrokeStyle(lineWidth: max(1.5, unit * 0.008), lineCap: .round)
        for side in [-1.0, 1.0] {
            var line = Path()
            line.move(to: frame.point(0.5, plateY))
            line.addLine(to: frame.point(0.5 + side * 0.5, plateY - 0.5))
            context.stroke(line, with: .color(palette.chalk), style: chalk)
        }

        // Bases: first, second and third.
        for base in [(0.9, plateY - 0.4), (0.5, 0.06), (0.1, plateY - 0.4)] {
            let c = frame.point(base.0, base.1)
            let half = unit * 0.026
            softEllipse(&context, center: CGPoint(x: c.x + half * 0.2, y: c.y + half * 0.5),
                        width: half * 3.2, height: half * 2, color: palette.shadow)
            var bag = Path()
            bag.move(to: CGPoint(x: c.x, y: c.y - half))
            bag.addLine(to: CGPoint(x: c.x + half, y: c.y))
            bag.addLine(to: CGPoint(x: c.x, y: c.y + half))
            bag.addLine(to: CGPoint(x: c.x - half, y: c.y))
            bag.closeSubpath()
            context.fill(bag, with: .color(palette.base))
            context.stroke(bag, with: .color(palette.baseEdge), lineWidth: 1)
        }

        // Mound and rubber.
        let release = BaseballPuzzle.releasePoint
        let mound = frame.point(release.x, release.y)
        let moundRadius = unit * 0.08
        context.fill(Path(ellipseIn: CGRect(x: mound.x - moundRadius, y: mound.y - moundRadius,
                                            width: moundRadius * 2, height: moundRadius * 2)),
                     with: .radialGradient(Gradient(colors: [palette.dirtLight.mix(with: .white, by: 0.12), palette.dirtDark]),
                                           center: CGPoint(x: mound.x - moundRadius * 0.25, y: mound.y - moundRadius * 0.25),
                                           startRadius: 0, endRadius: moundRadius * 1.2))
        let rubber = CGRect(x: mound.x - unit * 0.035, y: mound.y - unit * 0.008, width: unit * 0.07, height: unit * 0.016)
        context.fill(Path(rubber), with: .color(palette.base))

        // Batter's boxes and the plate.
        for side in [-1.0, 1.0] {
            let rect = CGRect(x: frame.point(0.5 + side * 0.1, 0).x - unit * 0.06, y: frame.point(0, plateY).y - unit * 0.1,
                              width: unit * 0.12, height: unit * 0.2)
            context.stroke(Path(rect), with: .color(palette.chalk), lineWidth: 2)
        }
        let plate = frame.point(0.5, plateY)
        let w = unit * 0.045
        var home = Path()
        home.move(to: CGPoint(x: plate.x - w, y: plate.y - w))
        home.addLine(to: CGPoint(x: plate.x + w, y: plate.y - w))
        home.addLine(to: CGPoint(x: plate.x + w, y: plate.y))
        home.addLine(to: CGPoint(x: plate.x, y: plate.y + w))
        home.addLine(to: CGPoint(x: plate.x - w, y: plate.y))
        home.closeSubpath()
        context.fill(home, with: .color(palette.base))
        context.stroke(home, with: .color(palette.baseEdge), lineWidth: 1)
    }

    /// A crouched catcher behind the plate: mask, shoulders and an open mitt.
    private func drawCatcher(_ context: inout GraphicsContext, frame: BaseballFrame, palette: BaseballPalette) {
        let unit = frame.unit
        let c = frame.point(0.5, 0.975)
        softEllipse(&context, center: CGPoint(x: c.x + unit * 0.01, y: c.y + unit * 0.015),
                    width: unit * 0.17, height: unit * 0.09, color: palette.shadow)
        let shoulders = CGRect(x: c.x - unit * 0.065, y: c.y - unit * 0.03, width: unit * 0.13, height: unit * 0.06)
        context.fill(Path(ellipseIn: shoulders), with: .linearGradient(
            Gradient(colors: [palette.catcherGear, palette.catcherGear.deepened()]),
            startPoint: CGPoint(x: shoulders.midX, y: shoulders.minY), endPoint: CGPoint(x: shoulders.midX, y: shoulders.maxY)))
        let head = unit * 0.03
        let mask = CGRect(x: c.x - head, y: c.y - head * 1.4, width: head * 2, height: head * 2)
        context.fill(Path(ellipseIn: mask), with: .color(palette.cap))
        // The mask's cage.
        var cage = Path()
        cage.move(to: CGPoint(x: mask.minX + head * 0.4, y: mask.minY + head * 0.5))
        cage.addLine(to: CGPoint(x: mask.maxX - head * 0.4, y: mask.minY + head * 0.5))
        cage.move(to: CGPoint(x: mask.minX + head * 0.4, y: mask.minY + head * 0.9))
        cage.addLine(to: CGPoint(x: mask.maxX - head * 0.4, y: mask.minY + head * 0.9))
        context.stroke(cage, with: .color(Color.white.opacity(0.55)), lineWidth: 1)
        // Mitt, held up as a target.
        let mittRadius = unit * 0.026
        let mitt = CGPoint(x: c.x + unit * 0.04, y: c.y - unit * 0.05)
        let mittRect = CGRect(x: mitt.x - mittRadius, y: mitt.y - mittRadius, width: mittRadius * 2, height: mittRadius * 2)
        context.fill(Path(ellipseIn: mittRect), with: .color(palette.glove))
        context.fill(Path(ellipseIn: mittRect.insetBy(dx: mittRadius * 0.4, dy: mittRadius * 0.4)),
                     with: .color(palette.glove.deepened()))
    }

    /// Top-down pitcher: shoulders, a cap with its brim toward the plate, a glove and a throwing
    /// arm that swings back through the windup and follows through after the release.
    private func drawPitcher(_ context: inout GraphicsContext, frame: BaseballFrame, palette: BaseballPalette) {
        let unit = frame.unit
        let release = BaseballPuzzle.releasePoint
        let windup = model.pitch.windup
        let lean = model.isWindingUp ? sin(min(model.pitchTime / windup, 1) * Double.pi) * 0.025 : 0
        let c = frame.point(release.x, release.y - 0.045 - lean)

        softEllipse(&context, center: CGPoint(x: c.x + unit * 0.012, y: c.y + unit * 0.025),
                    width: unit * 0.15, height: unit * 0.09, color: palette.shadow)

        // Throwing arm: from straight back (up the screen) round to the release, then across.
        let armAngle: Double
        if model.pitchTime < windup {
            let w = min(max(model.pitchTime / windup, 0), 1)
            armAngle = -Double.pi / 2 + Double.pi * w * w
        } else {
            let follow = min((model.pitchTime - windup) / 0.25, 1)
            armAngle = Double.pi / 2 + 0.9 * follow
        }
        let shoulder = CGPoint(x: c.x + unit * 0.04, y: c.y)
        let armLength = unit * 0.055
        let hand = CGPoint(x: shoulder.x + CGFloat(cos(armAngle)) * armLength,
                           y: shoulder.y + CGFloat(sin(armAngle)) * armLength)
        var arm = Path()
        arm.move(to: shoulder)
        arm.addLine(to: hand)
        context.stroke(arm, with: .color(palette.jersey.deepened()),
                       style: StrokeStyle(lineWidth: unit * 0.02, lineCap: .round))
        let handRadius = unit * 0.012
        context.fill(Path(ellipseIn: CGRect(x: hand.x - handRadius, y: hand.y - handRadius,
                                            width: handRadius * 2, height: handRadius * 2)), with: .color(palette.skin))
        if model.isWindingUp {
            // The ball, still in the hand.
            let r = unit * 0.011
            context.fill(Path(ellipseIn: CGRect(x: hand.x - r, y: hand.y - r, width: r * 2, height: r * 2)),
                         with: .color(.white))
        }

        let body = CGRect(x: c.x - unit * 0.05, y: c.y - unit * 0.028, width: unit * 0.1, height: unit * 0.056)
        context.fill(Path(ellipseIn: body), with: .linearGradient(
            Gradient(colors: [palette.jersey.mix(with: .white, by: 0.15), palette.jersey.deepened()]),
            startPoint: CGPoint(x: body.minX, y: body.minY), endPoint: CGPoint(x: body.maxX, y: body.maxY)))

        // Glove on the other side.
        let gloveRadius = unit * 0.022
        let glove = CGPoint(x: c.x - unit * 0.05, y: c.y + unit * 0.012)
        context.fill(Path(ellipseIn: CGRect(x: glove.x - gloveRadius, y: glove.y - gloveRadius,
                                            width: gloveRadius * 2, height: gloveRadius * 2)), with: .color(palette.glove))

        // Cap, with the brim toward the batter.
        let head = unit * 0.03
        let brim = CGRect(x: c.x - head * 0.75, y: c.y + head * 0.35, width: head * 1.5, height: head * 0.9)
        context.fill(Path(ellipseIn: brim), with: .color(palette.cap.deepened()))
        let cap = CGRect(x: c.x - head, y: c.y - head, width: head * 2, height: head * 2)
        context.fill(Path(ellipseIn: cap), with: .radialGradient(
            Gradient(colors: [palette.cap.mix(with: .white, by: 0.3), palette.cap]),
            center: CGPoint(x: cap.midX - head * 0.35, y: cap.midY - head * 0.35), startRadius: 0, endRadius: head * 1.6))
    }

    /// Top-down batter: uniform, helmet with its bill toward the plate, arms to the hands, and a
    /// tapered wooden bat that pivots at the hands.
    private func drawBatter(_ context: inout GraphicsContext, frame: BaseballFrame, palette: BaseballPalette) {
        let unit = frame.unit
        let pivot = BaseballModel.batPivot
        let hands = frame.point(pivot.x, pivot.y)
        let c = frame.point(pivot.x - 0.06, pivot.y + 0.02)

        softEllipse(&context, center: CGPoint(x: c.x + unit * 0.015, y: c.y + unit * 0.03),
                    width: unit * 0.17, height: unit * 0.11, color: palette.shadow)

        // Shoulders: the uniform, a little shaded.
        let body = CGRect(x: c.x - unit * 0.04, y: c.y - unit * 0.065, width: unit * 0.08, height: unit * 0.13)
        context.fill(Path(ellipseIn: body), with: .linearGradient(
            Gradient(colors: [palette.uniform, palette.uniformShade]),
            startPoint: CGPoint(x: body.minX, y: body.minY), endPoint: CGPoint(x: body.maxX, y: body.maxY)))
        context.stroke(Path(ellipseIn: body), with: .color(palette.uniformShade.deepened().opacity(0.6)), lineWidth: 1)

        // Arms from both shoulders to the hands.
        var arms = Path()
        arms.move(to: CGPoint(x: c.x + unit * 0.01, y: c.y - unit * 0.05))
        arms.addLine(to: hands)
        arms.move(to: CGPoint(x: c.x + unit * 0.01, y: c.y + unit * 0.05))
        arms.addLine(to: hands)
        context.stroke(arms, with: .color(palette.uniformShade),
                       style: StrokeStyle(lineWidth: unit * 0.018, lineCap: .round, lineJoin: .round))

        drawBat(&context, frame: frame, palette: palette)

        // Hands on the handle.
        let handRadius = unit * 0.014
        context.fill(Path(ellipseIn: CGRect(x: hands.x - handRadius, y: hands.y - handRadius,
                                            width: handRadius * 2, height: handRadius * 2)), with: .color(palette.skin))

        // Helmet, with the bill facing the plate.
        let head = unit * 0.036
        let bill = CGRect(x: c.x + head * 0.3, y: c.y - head * 0.7, width: head * 1.1, height: head * 1.4)
        context.fill(Path(ellipseIn: bill), with: .color(palette.helmet.deepened()))
        let helmet = CGRect(x: c.x - head, y: c.y - head, width: head * 2, height: head * 2)
        context.fill(Path(ellipseIn: helmet), with: .radialGradient(
            Gradient(colors: [palette.helmet.mix(with: .white, by: 0.35), palette.helmet, palette.helmet.deepened()]),
            center: CGPoint(x: helmet.midX - head * 0.35, y: helmet.midY - head * 0.35), startRadius: 0, endRadius: head * 1.7))
        let shine = CGRect(x: helmet.minX + head * 0.45, y: helmet.minY + head * 0.35, width: head * 0.5, height: head * 0.35)
        context.fill(Path(ellipseIn: shine), with: .color(Color.white.opacity(0.55)))
    }

    private func drawBat(_ context: inout GraphicsContext, frame: BaseballFrame, palette: BaseballPalette) {
        let unit = frame.unit
        let pivot = BaseballModel.batPivot
        let angle = model.batAngle
        let base = frame.point(pivot.x, pivot.y)
        let tip = frame.point(pivot.x + cos(angle) * BaseballModel.batLength, pivot.y + sin(angle) * BaseballModel.batLength)
        let dx = tip.x - base.x, dy = tip.y - base.y
        let length = max(hypot(dx, dy), 1)
        let ux = dx / length, uy = dy / length
        let px = -uy, py = ux
        let handle = unit * 0.006
        let barrel = unit * 0.013
        let start = CGPoint(x: base.x - ux * unit * 0.012, y: base.y - uy * unit * 0.012)
        let neck = CGPoint(x: base.x + ux * length * 0.45, y: base.y + uy * length * 0.45)

        var bat = Path()
        bat.move(to: CGPoint(x: start.x + px * handle, y: start.y + py * handle))
        bat.addLine(to: CGPoint(x: neck.x + px * handle * 1.2, y: neck.y + py * handle * 1.2))
        bat.addLine(to: CGPoint(x: tip.x + px * barrel, y: tip.y + py * barrel))
        bat.addLine(to: CGPoint(x: tip.x - px * barrel, y: tip.y - py * barrel))
        bat.addLine(to: CGPoint(x: neck.x - px * handle * 1.2, y: neck.y - py * handle * 1.2))
        bat.addLine(to: CGPoint(x: start.x - px * handle, y: start.y - py * handle))
        bat.closeSubpath()
        bat.addEllipse(in: CGRect(x: tip.x - barrel, y: tip.y - barrel, width: barrel * 2, height: barrel * 2))

        // A soft shadow on the ground, then the wood, lit along one edge.
        var shadow = context
        shadow.translateBy(x: unit * 0.01, y: unit * 0.018)
        shadow.fill(bat, with: .color(palette.shadow))
        context.fill(bat, with: .linearGradient(
            Gradient(colors: [palette.batLight, palette.batDark]),
            startPoint: CGPoint(x: tip.x + px * barrel, y: tip.y + py * barrel),
            endPoint: CGPoint(x: tip.x - px * barrel, y: tip.y - py * barrel)))
        // The knob at the end of the handle.
        let knob = unit * 0.01
        context.fill(Path(ellipseIn: CGRect(x: start.x - knob, y: start.y - knob, width: knob * 2, height: knob * 2)),
                     with: .color(palette.batDark))
    }

    /// The ball: a fading trail of ghosts behind a pitch, a streak behind a hit, a soft ground
    /// shadow, and red seams that spin as it flies.
    private func drawBall(_ context: inout GraphicsContext, frame: BaseballFrame, palette: BaseballPalette) {
        let unit = frame.unit
        let ballRadius = unit * 0.022
        let drift = model.pitch.drift

        if let ball = model.pitchedBall, let progress = model.ballProgress {
            for k in 1...5 {
                let earlier = progress - Double(k) * 0.035
                guard earlier >= 0 else { break }
                let ghost = BaseballModel.pitchPosition(earlier, drift: drift)
                let r = ballRadius * CGFloat(1 - 0.12 * Double(k))
                context.fill(frame.circle(ghost.x, ghost.y, r), with: .color(Color.white.opacity(0.32 * (1 - Double(k) / 6))))
            }
            let ground = frame.point(ball.x + 0.008, ball.y + 0.01)
            softEllipse(&context, center: ground, width: ballRadius * 2.6, height: ballRadius * 2.2, color: palette.shadow)
            drawBallBody(&context, center: frame.point(ball.x, ball.y), radius: ballRadius, spin: progress * 14)
        } else if let ball = model.battedBall {
            let contact = BaseballModel.pitchPosition(1, drift: drift)
            let t = model.resultTime
            let rise = 0.05 * sin(min(t / 0.5, 1) * Double.pi / 2)
            let head = frame.point(ball.x, ball.y - rise)
            let tailFraction = max(0, 1 - 0.16 / max(hypot(ball.x - contact.x, ball.y - contact.y), 0.0001))
            let tail = frame.point(contact.x + (ball.x - contact.x) * tailFraction,
                                   contact.y + (ball.y - contact.y) * tailFraction - rise * 0.5)
            let r = ballRadius * CGFloat(1 + rise * 6)

            // Contact sparks for the first instant.
            if t < 0.3 {
                drawContactBurst(&context, center: frame.point(contact.x, contact.y), radius: ballRadius, progress: t / 0.3)
            }
            let ground = frame.point(ball.x + 0.008, ball.y + 0.01)
            softEllipse(&context, center: ground, width: ballRadius * 2.6, height: ballRadius * 2.2,
                        color: palette.shadow.opacity(1 - rise * 8))
            var streak = Path()
            streak.move(to: tail)
            streak.addLine(to: head)
            context.stroke(streak, with: .linearGradient(
                Gradient(colors: [Color.white.opacity(0), Color.white.opacity(0.7)]), startPoint: tail, endPoint: head),
                style: StrokeStyle(lineWidth: r * 1.5, lineCap: .round))
            drawBallBody(&context, center: head, radius: r, spin: t * 30)
        }
    }

    private func drawBallBody(_ context: inout GraphicsContext, center c: CGPoint, radius r: CGFloat, spin: Double) {
        let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        context.fill(disc, with: .radialGradient(
            Gradient(colors: [Color.white, Color(white: 0.84)]),
            center: CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.35), startRadius: 0, endRadius: r * 1.5))
        var seams = context
        seams.translateBy(x: c.x, y: c.y)
        seams.rotate(by: .radians(spin))
        var path = Path()
        path.addArc(center: CGPoint(x: -r * 1.25, y: 0), radius: r * 0.85,
                    startAngle: .degrees(-50), endAngle: .degrees(50), clockwise: false)
        path.move(to: CGPoint(x: r * 1.25 + r * 0.85 * CGFloat(cos(Double.pi * 130 / 180)),
                              y: r * 0.85 * CGFloat(sin(Double.pi * 130 / 180))))
        path.addArc(center: CGPoint(x: r * 1.25, y: 0), radius: r * 0.85,
                    startAngle: .degrees(130), endAngle: .degrees(230), clockwise: false)
        seams.stroke(path, with: .color(Theme.failure.opacity(0.85)), lineWidth: max(1, r * 0.14))
        context.stroke(disc, with: .color(Color.black.opacity(0.15)), lineWidth: 0.75)
    }

    /// A quick star of rays where the bat met the ball.
    private func drawContactBurst(_ context: inout GraphicsContext, center c: CGPoint, radius r: CGFloat, progress: Double) {
        let t = CGFloat(min(max(progress, 0), 1))
        var rays = Path()
        let count = 10
        for k in 0..<count {
            let angle = Double(k) / Double(count) * 2 * Double.pi
            let inner = r * (1.2 + 1.5 * t)
            let outer = r * (2 + 2.5 * t)
            let dx = CGFloat(cos(angle)), dy = CGFloat(sin(angle))
            rays.move(to: CGPoint(x: c.x + dx * inner, y: c.y + dy * inner))
            rays.addLine(to: CGPoint(x: c.x + dx * outer, y: c.y + dy * outer))
        }
        context.stroke(rays, with: .color(Color.yellow.opacity(Double(1 - t))),
                       style: StrokeStyle(lineWidth: max(1.5, r * 0.25), lineCap: .round))
    }

    /// A word on how the pitch went, on a pill that pops in.
    private func drawResult(_ context: inout GraphicsContext, frame: BaseballFrame, palette: BaseballPalette) {
        guard let result = model.result else { return }
        let word: String
        let color: Color
        switch result {
        case .hit(let timing): word = abs(timing) < 0.3 ? "Crushed it!" : "Hit!"; color = Theme.success
        case .strike: word = "Strike \(model.strikes)"; color = Theme.failure
        }
        let unit = frame.unit
        let text = Text(word).font(.system(size: unit * 0.08, weight: .heavy, design: .rounded)).foregroundStyle(color)
        let resolved = context.resolve(text)
        let textSize = resolved.measure(in: frame.size)
        let c = frame.point(0.5, 0.5)
        let padX = unit * 0.05, padY = unit * 0.02
        let pill = CGRect(x: c.x - textSize.width / 2 - padX, y: c.y - textSize.height / 2 - padY,
                          width: textSize.width + padX * 2, height: textSize.height + padY * 2)
        let appear = min(model.resultTime / 0.15, 1)
        let pop = CGFloat(1 + 0.25 * (1 - appear) * (1 - appear))
        var layer = context
        layer.translateBy(x: c.x, y: c.y)
        layer.scaleBy(x: pop, y: pop)
        layer.translateBy(x: -c.x, y: -c.y)
        let shape = Path(roundedRect: pill, cornerRadius: pill.height / 2)
        layer.fill(shape, with: .color(palette.pill))
        layer.stroke(shape, with: .color(color.opacity(0.5)), lineWidth: 1.5)
        layer.draw(resolved, at: c)
    }

    /// An ellipse that fades from `color` at the centre to clear at the rim.
    private func softEllipse(_ context: inout GraphicsContext, center: CGPoint, width: CGFloat, height: CGFloat,
                             color: Color) {
        guard width > 0, height > 0 else { return }
        var layer = context
        layer.translateBy(x: center.x, y: center.y)
        layer.scaleBy(x: 1, y: height / width)
        let r = width / 2
        layer.fill(
            Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
            with: .radialGradient(Gradient(colors: [color, color.opacity(0)]),
                                  center: .zero, startRadius: 0, endRadius: r)
        )
    }
}

/// Maps field units (0...1 in both axes) to the canvas.
private struct BaseballFrame {
    let size: CGSize

    var unit: CGFloat { min(size.width, size.height) }

    func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: CGFloat(x) * size.width, y: CGFloat(y) * size.height)
    }

    func circle(_ x: Double, _ y: Double, _ r: CGFloat) -> Path {
        let c = point(x, y)
        return Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
    }

    func diamond(center: (Double, Double), halfWidth: Double, halfHeight: Double) -> Path {
        var path = Path()
        path.move(to: point(center.0, center.1 + halfHeight))
        path.addLine(to: point(center.0 + halfWidth, center.1))
        path.addLine(to: point(center.0, center.1 - halfHeight))
        path.addLine(to: point(center.0 - halfWidth, center.1))
        path.closeSubpath()
        return path
    }
}

/// Ballpark colours, tuned separately for light and dark mode.
private struct BaseballPalette {
    let grassTop: Color
    let grassBottom: Color
    let stripe: Color
    let dirtLight: Color
    let dirtDark: Color
    let chalk: Color
    let base: Color
    let baseEdge: Color
    let shadow: Color
    let pill: Color
    let jersey: Color
    let cap = Color(red: 0.11, green: 0.17, blue: 0.36)
    let catcherGear = Color(red: 0.22, green: 0.24, blue: 0.30)
    let skin = Color(red: 0.92, green: 0.73, blue: 0.57)
    let glove = Color(red: 0.58, green: 0.35, blue: 0.17)
    let uniform = Color(red: 0.97, green: 0.97, blue: 0.98)
    let uniformShade = Color(red: 0.76, green: 0.78, blue: 0.83)
    let helmet = Color(red: 0.86, green: 0.16, blue: 0.2)
    let batLight = Color(red: 0.93, green: 0.76, blue: 0.52)
    let batDark = Color(red: 0.63, green: 0.43, blue: 0.24)

    init(scheme: ColorScheme) {
        jersey = Theme.accent
        if scheme == .dark {
            grassTop = Color(red: 0.18, green: 0.42, blue: 0.22)
            grassBottom = Color(red: 0.13, green: 0.33, blue: 0.17)
            stripe = Color.white.opacity(0.05)
            dirtLight = Color(red: 0.58, green: 0.43, blue: 0.29)
            dirtDark = Color(red: 0.46, green: 0.33, blue: 0.22)
            chalk = Color.white.opacity(0.75)
            base = Color(white: 0.92)
            baseEdge = Color.black.opacity(0.3)
            shadow = Color.black.opacity(0.45)
            pill = Color(white: 0.1).opacity(0.85)
        } else {
            grassTop = Color(red: 0.42, green: 0.71, blue: 0.36)
            grassBottom = Color(red: 0.33, green: 0.61, blue: 0.29)
            stripe = Color.white.opacity(0.09)
            dirtLight = Color(red: 0.88, green: 0.70, blue: 0.50)
            dirtDark = Color(red: 0.78, green: 0.58, blue: 0.39)
            chalk = Color.white.opacity(0.9)
            base = Color.white
            baseEdge = Color.black.opacity(0.15)
            shadow = Color(red: 0.1, green: 0.2, blue: 0.05).opacity(0.3)
            pill = Color.white.opacity(0.9)
        }
    }
}
