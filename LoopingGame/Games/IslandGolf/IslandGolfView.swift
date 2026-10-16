import SwiftUI

struct IslandGolfView: View {
    let ctx: MiniGameContext
    @State private var model: IslandGolfModel
    @State private var reported = false
    @Environment(\.colorScheme) private var colorScheme

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = IslandGolfGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: IslandGolfModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Hit the green") {
            VStack(spacing: 12) {
                info
                Canvas { context, size in draw(in: &context, size: size) }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    .background(
                        RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                            .fill(Theme.surface)
                            .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                IslandGolfMeter(model: model)
                    .frame(height: 40)
                controls
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.phase) { _, phase in
            if phase == .done, model.shot?.landsOnGreen != true { Haptics.thud() }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private var info: some View {
        let puzzle = model.puzzle
        return HStack {
            Text("\(puzzle.club.name) · \(Int(puzzle.pinDistance.rounded())) yd")
                .font(.headline)
            Spacer()
            if puzzle.windSpeed > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "location.north.fill")
                        .rotationEffect(.degrees(puzzle.windDirection))
                    Text("\(Int(puzzle.windSpeed)) mph")
                }
                .font(.headline)
                .foregroundStyle(Theme.accent)
            } else {
                Text("Calm")
                    .font(.headline)
                    .foregroundStyle(Theme.mutedInk)
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            PressButton(title: "", systemImage: "arrow.left", tint: Theme.mutedInk, isEnabled: model.canAim,
                        onPress: { model.nudgeAim(by: -1) })
                .frame(width: 72)
                .accessibilityLabel("Aim left")
            PressButton(title: model.swingLabel, systemImage: "figure.golf", isEnabled: model.canSwing,
                        onPress: { model.tapSwing() })
            PressButton(title: "", systemImage: "arrow.right", tint: Theme.mutedInk, isEnabled: model.canAim,
                        onPress: { model.nudgeAim(by: 1) })
                .frame(width: 72)
                .accessibilityLabel("Aim right")
        }
    }

    private func report(_ outcome: IslandGolfModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        ctx.finish(outcome == .won ? .success : .failure)
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let puzzle = model.puzzle
        // Frame the hole: a little behind the tee up to a little past the back of the green.
        let bottom = -12.0
        let top = puzzle.greenCenter.y + puzzle.greenRadius * 1.25 + 8
        let frame = GolfFrame(size: size, scale: size.height / CGFloat(top - bottom),
                              centerX: puzzle.greenCenter.x / 2, bottom: bottom)
        let palette = IslandGolfPalette(scheme: colorScheme)

        drawWater(&context, size: size, palette: palette)
        drawTee(&context, frame: frame, palette: palette)
        drawGreen(&context, frame: frame, palette: palette)
        drawPin(&context, frame: frame, palette: palette)

        // Aim line out to the pin's distance while lining up.
        if [.aiming, .backswing, .downswing].contains(model.phase) {
            let tee = frame.point(.init(x: 0, y: 0))
            let a = model.aim * Double.pi / 180
            let reach = puzzle.pinDistance
            let end = frame.point(.init(x: sin(a) * reach, y: cos(a) * reach))
            var line = Path()
            line.move(to: tee)
            line.addLine(to: end)
            context.stroke(line, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 6]))
            context.stroke(Path(ellipseIn: CGRect(x: end.x - 7, y: end.y - 7, width: 14, height: 14)),
                           with: .color(.white), lineWidth: 2)
            context.fill(Path(ellipseIn: CGRect(x: end.x - 2, y: end.y - 2, width: 4, height: 4)), with: .color(.white))
        }

        drawBall(&context, frame: frame, palette: palette)

        if model.phase == .done, let shot = model.shot {
            let word = shot.restsOnGreen ? "On the green!" : shot.whiff ? "Mishit" : shot.landsOnGreen ? "Rolled off" : "Splash!"
            let color = shot.restsOnGreen ? Theme.success : Theme.failure
            drawBanner(&context, word: word, color: color, at: CGPoint(x: size.width / 2, y: size.height * 0.62),
                       size: size, palette: palette)
        }
    }

    /// Deep-to-light water with ripples that bob and drift with the wind, on the game clock.
    private func drawWater(_ context: inout GraphicsContext, size: CGSize, palette: IslandGolfPalette) {
        context.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [palette.waterTop, palette.waterBottom]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        let t = model.time
        let wind = model.puzzle.windVector
        let driftX = 5 + wind.x * 1.2
        let driftY = -wind.y * 1.2
        let wrapWidth = Double(size.width) + 60
        let wrapHeight = Double(size.height) + 20
        // A fixed seed: the same pattern every round, never the system RNG.
        var rng = SeededRNG(seed: 0x1A5_1A4D)
        let style = StrokeStyle(lineWidth: 1.5, lineCap: .round)
        for _ in 0..<18 {
            let u = rng.unit(), v = rng.unit()
            let phase = rng.unit() * 2 * Double.pi
            let length = 12 + 14 * rng.unit()
            let x = Self.wrap(u * wrapWidth + driftX * t, wrapWidth) - 30
            let y = Self.wrap(v * wrapHeight + driftY * t, wrapHeight) - 10
            let bob = sin(t * 1.7 + phase)
            let alpha = palette.rippleAlpha * (0.45 + 0.55 * (0.5 + 0.5 * bob))
            var ripple = Path()
            ripple.move(to: CGPoint(x: x - length / 2, y: y))
            ripple.addQuadCurve(to: CGPoint(x: x + length / 2, y: y), control: CGPoint(x: x, y: y - 4 - 1.5 * bob))
            context.stroke(ripple, with: .color(Color.white.opacity(alpha)), style: style)
        }
    }

    private static func wrap(_ value: Double, _ modulus: Double) -> Double {
        let r = value.truncatingRemainder(dividingBy: modulus)
        return r < 0 ? r + modulus : r
    }

    /// The tee box on its own little pad, with a marker either side.
    private func drawTee(_ context: inout GraphicsContext, frame: GolfFrame, palette: IslandGolfPalette) {
        let s = frame.scale
        let tee = frame.point(.init(x: 0, y: 0))
        let teeRect = CGRect(x: tee.x - 5 * s, y: tee.y - 3 * s, width: 10 * s, height: 6 * s)
        let pad = teeRect.insetBy(dx: -4, dy: -4)
        context.fill(Path(roundedRect: pad.insetBy(dx: -6, dy: -6), cornerRadius: 3 * s + 10),
                     with: .color(palette.shallow))
        context.fill(Path(roundedRect: pad, cornerRadius: 2 * s + 4), with: .color(palette.sandDark))
        context.fill(Path(roundedRect: teeRect, cornerRadius: 2 * s),
                     with: .linearGradient(Gradient(colors: [palette.greenLight, palette.greenDark]),
                                           startPoint: CGPoint(x: teeRect.midX, y: teeRect.minY),
                                           endPoint: CGPoint(x: teeRect.midX, y: teeRect.maxY)))
        let marker: CGFloat = 2.5
        for side in [CGFloat(-1), CGFloat(1)] {
            let c = CGPoint(x: tee.x + side * 3.6 * s, y: tee.y - 1.2 * s)
            context.fill(Path(ellipseIn: CGRect(x: c.x - marker, y: c.y - marker, width: marker * 2, height: marker * 2)),
                         with: .color(palette.teeMarker))
        }
    }

    /// The green's outline pushed out (or pulled in) by a number of points.
    private func greenOutline(frame: GolfFrame, extraPoints: CGFloat) -> Path {
        let puzzle = model.puzzle
        let extra = Double(extraPoints / frame.scale)
        var path = Path()
        let samples = 72
        for i in 0..<samples {
            let angle = Double(i) / Double(samples) * 2 * Double.pi
            let r = max(0.5, puzzle.greenRadius(at: angle) + extra)
            let p = frame.point(.init(x: puzzle.greenCenter.x + cos(angle) * r, y: puzzle.greenCenter.y + sin(angle) * r))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }

    /// Shallows, a sandy shore, a darker fringe, then the putting surface with mown stripes. The
    /// fringe sits inside the green's edge, so everything that looks green is on the green.
    private func drawGreen(_ context: inout GraphicsContext, frame: GolfFrame, palette: IslandGolfPalette) {
        let puzzle = model.puzzle
        let center = frame.point(puzzle.greenCenter)
        let radius = CGFloat(puzzle.greenRadius * 1.3) * frame.scale

        context.fill(greenOutline(frame: frame, extraPoints: 11), with: .color(palette.shallow))
        context.fill(greenOutline(frame: frame, extraPoints: 3.5),
                     with: .radialGradient(Gradient(colors: [palette.sandLight, palette.sandDark]),
                                           center: center, startRadius: radius * 0.6, endRadius: radius))
        let green = greenOutline(frame: frame, extraPoints: 0)
        context.fill(green, with: .color(palette.fringe))
        let surface = greenOutline(frame: frame, extraPoints: -2.5)
        context.fill(surface, with: .radialGradient(Gradient(colors: [palette.greenLight, palette.greenDark]),
                                                    center: CGPoint(x: center.x - radius * 0.25, y: center.y - radius * 0.3),
                                                    startRadius: 0, endRadius: radius * 1.1))

        // Mown stripes, on a slight diagonal.
        var stripes = context
        stripes.clip(to: surface)
        stripes.translateBy(x: center.x, y: center.y)
        stripes.rotate(by: .degrees(-28))
        let band: CGFloat = 5
        let count = Int((radius / band).rounded(.up)) + 1
        var bands = Path()
        for k in stride(from: -count, through: count, by: 2) {
            bands.addRect(CGRect(x: -radius, y: CGFloat(k) * band, width: radius * 2, height: band))
        }
        stripes.fill(bands, with: .color(palette.stripe))

        context.stroke(green, with: .color(palette.fringe.deepened().opacity(0.5)), lineWidth: 1)
    }

    /// The cup, a pole with a soft shadow on the green, and a flag that flutters with the wind.
    private func drawPin(_ context: inout GraphicsContext, frame: GolfFrame, palette: IslandGolfPalette) {
        let puzzle = model.puzzle
        let cup = frame.point(puzzle.pin)
        let poleHeight: CGFloat = 22

        // Pole shadow, cast down and to the right.
        var shadow = Path()
        shadow.move(to: cup)
        shadow.addLine(to: CGPoint(x: cup.x + 12, y: cup.y + 6))
        context.stroke(shadow, with: .color(Color.black.opacity(0.18)), style: StrokeStyle(lineWidth: 2, lineCap: .round))

        context.fill(Path(ellipseIn: CGRect(x: cup.x - 3.5, y: cup.y - 2.2, width: 7, height: 4.4)),
                     with: .color(Color.black.opacity(0.6)))
        context.stroke(Path(ellipseIn: CGRect(x: cup.x - 3.5, y: cup.y - 2.2, width: 7, height: 4.4)),
                       with: .color(Color.white.opacity(0.5)), lineWidth: 0.75)

        var pole = Path()
        pole.move(to: cup)
        pole.addLine(to: CGPoint(x: cup.x, y: cup.y - poleHeight))
        context.stroke(pole, with: .color(palette.pole), style: StrokeStyle(lineWidth: 1.75, lineCap: .round))

        // The flag streams away from the wind's sideways push (right in calm air).
        let direction: CGFloat = puzzle.windVector.x < -0.01 ? -1 : 1
        let strength = puzzle.windSpeed > 0 ? min(1, puzzle.windSpeed / 10) : 0
        let amplitude = CGFloat(0.6 + 1.8 * strength)
        let t = model.time * (4 + 4 * strength)
        let wave = CGFloat(sin(t))
        let wave2 = CGFloat(sin(t + 1.3))
        let topLeft = CGPoint(x: cup.x, y: cup.y - poleHeight)
        let bottomLeft = CGPoint(x: cup.x, y: cup.y - poleHeight + 9)
        let length = CGFloat(12 + 3 * strength)
        let tip = CGPoint(x: cup.x + direction * length, y: cup.y - poleHeight + 4.5 + wave * amplitude)
        var flag = Path()
        flag.move(to: topLeft)
        flag.addQuadCurve(to: tip, control: CGPoint(x: cup.x + direction * length * 0.5, y: topLeft.y + wave2 * amplitude))
        flag.addQuadCurve(to: bottomLeft, control: CGPoint(x: cup.x + direction * length * 0.5,
                                                           y: bottomLeft.y + wave2 * amplitude))
        flag.closeSubpath()
        context.fill(flag, with: .linearGradient(Gradient(colors: [Theme.failure, Theme.failure.deepened()]),
                                                 startPoint: topLeft, endPoint: tip))
        let knob: CGFloat = 1.8
        context.fill(Path(ellipseIn: CGRect(x: cup.x - knob, y: topLeft.y - knob, width: knob * 2, height: knob * 2)),
                     with: .color(palette.pole))
    }

    /// The flight position along the shot's curve, matching `IslandGolfModel.ball`.
    private static func flightPoint(_ shot: IslandGolfModel.Shot, at t: Double) -> (position: IslandGolfPuzzle.Point, height: Double) {
        let u = 1 - t
        let x = 2 * u * t * shot.control.x + t * t * shot.end.x
        let y = 2 * u * t * shot.control.y + t * t * shot.end.y
        return (IslandGolfPuzzle.Point(x: x, y: y), shot.peak * sin(Double.pi * t))
    }

    /// Ball, with a soft shadow that shrinks away as it climbs, a fading flight trail, a roll
    /// line on the green and a splash when it finds the water.
    private func drawBall(_ context: inout GraphicsContext, frame: GolfFrame, palette: IslandGolfPalette) {
        let ball = model.ball
        let ground = frame.point(ball.position)
        let lift = CGFloat(ball.height) * frame.scale * 0.7
        let ballRadius = CGFloat(4 + 2.5 * (ball.height / 26))
        let shot = model.shot

        let splashed = model.phase == .done && shot?.restsOnGreen != true
        if splashed {
            drawSplash(&context, at: ground, progress: min(model.phaseTime / IslandGolfModel.resultPause, 1), palette: palette)
            return
        }

        // The ball mark and the roll out across the green.
        if let shot, shot.landsOnGreen, model.phase == .rolling || model.phase == .done {
            let landing = frame.point(shot.end)
            context.fill(Path(ellipseIn: CGRect(x: landing.x - 2.5, y: landing.y - 1.5, width: 5, height: 3)),
                         with: .color(palette.fringe.deepened().opacity(0.6)))
            var roll = Path()
            roll.move(to: landing)
            roll.addLine(to: ground)
            context.stroke(roll, with: .color(Color.white.opacity(0.35)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }

        // Flight trail: the last stretch of the curve, fading toward its tail.
        if let shot, model.phase == .flying {
            let t = min(model.phaseTime / model.flightDuration, 1)
            var trail = Path()
            var tailPoint: CGPoint?
            for k in stride(from: 10, through: 0, by: -1) {
                let tk = max(0, t - Double(k) * 0.018)
                let sample = Self.flightPoint(shot, at: tk)
                let g = frame.point(sample.position)
                let p = CGPoint(x: g.x, y: g.y - CGFloat(sample.height) * frame.scale * 0.7)
                if tailPoint == nil { trail.move(to: p); tailPoint = p } else { trail.addLine(to: p) }
            }
            if let tailPoint {
                let head = CGPoint(x: ground.x, y: ground.y - lift)
                context.stroke(trail, with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0), Color.white.opacity(0.6)]), startPoint: tailPoint, endPoint: head),
                    style: StrokeStyle(lineWidth: ballRadius * 1.1, lineCap: .round, lineJoin: .round))
            }
        }

        let shadowFade = max(0.25, 1 - ball.height / 35)
        let shadowWidth = CGFloat(9 + ball.height * 0.25)
        softEllipse(&context, center: CGPoint(x: ground.x + lift * 0.12, y: ground.y + 1),
                    width: shadowWidth, height: shadowWidth * 0.6, color: Color.black.opacity(0.38 * shadowFade))

        let c = CGPoint(x: ground.x, y: ground.y - lift)
        let shape = Path(ellipseIn: CGRect(x: c.x - ballRadius, y: c.y - ballRadius, width: ballRadius * 2, height: ballRadius * 2))
        context.fill(shape, with: .radialGradient(Gradient(colors: [Color.white, Color(white: 0.82)]),
                                                  center: CGPoint(x: c.x - ballRadius * 0.35, y: c.y - ballRadius * 0.35),
                                                  startRadius: 0, endRadius: ballRadius * 1.5))
        context.stroke(shape, with: .color(.black.opacity(0.3)), lineWidth: 1)
    }

    /// Foam, two spreading rings and a spray of droplets that rise and fall.
    private func drawSplash(_ context: inout GraphicsContext, at c: CGPoint, progress: Double, palette: IslandGolfPalette) {
        let p = CGFloat(min(max(progress, 0), 1))
        let fade = Double(1 - p)
        let foam = 4 + 7 * p
        context.fill(Path(ellipseIn: CGRect(x: c.x - foam, y: c.y - foam * 0.6, width: foam * 2, height: foam * 1.2)),
                     with: .color(palette.foam.opacity(0.55 * fade)))
        for k in 0..<2 {
            let r = (6 + 14 * p) * (1 - 0.35 * CGFloat(k))
            context.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r * 0.6, width: r * 2, height: r * 1.2)),
                           with: .color(Color.white.opacity(fade)), lineWidth: 2)
        }
        var drops = Path()
        let count = 9
        for k in 0..<count {
            let angle = Double(k) / Double(count) * 2 * Double.pi + 0.35
            let reach = CGFloat(0.7 + 0.15 * Double(k % 3))
            let spread = (4 + 16 * p) * reach
            let arc = 4 * p * (1 - p)
            let jump = CGFloat(0.6 + 0.1 * Double((k * 7) % 5))
            let height = 26 * arc * jump
            let x = c.x + CGFloat(cos(angle)) * spread
            let y = c.y + CGFloat(sin(angle)) * spread * 0.6 - height
            let size = 1.2 + 1.3 * (1 - p)
            drops.addEllipse(in: CGRect(x: x - size, y: y - size, width: size * 2, height: size * 2))
        }
        context.fill(drops, with: .color(palette.foam.opacity(fade)))
    }

    /// The result word on a pill, so it reads over water or grass.
    private func drawBanner(_ context: inout GraphicsContext, word: String, color: Color, at c: CGPoint, size: CGSize,
                            palette: IslandGolfPalette) {
        let text = Text(word).font(.system(size: 28, weight: .heavy, design: .rounded)).foregroundStyle(color)
        let resolved = context.resolve(text)
        let textSize = resolved.measure(in: size)
        let pill = CGRect(x: c.x - textSize.width / 2 - 16, y: c.y - textSize.height / 2 - 6,
                          width: textSize.width + 32, height: textSize.height + 12)
        let appear = min(model.phaseTime / 0.15, 1)
        let pop = CGFloat(1 + 0.2 * (1 - appear) * (1 - appear))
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

/// Maps hole yards (tee at the origin, +y up the hole) to the canvas.
private struct GolfFrame {
    let size: CGSize
    let scale: CGFloat
    let centerX: Double
    let bottom: Double

    func point(_ p: IslandGolfPuzzle.Point) -> CGPoint {
        CGPoint(x: size.width / 2 + CGFloat(p.x - centerX) * scale, y: size.height - CGFloat(p.y - bottom) * scale)
    }
}

/// Lake and course colours, tuned separately for light and dark mode.
private struct IslandGolfPalette {
    let waterTop: Color
    let waterBottom: Color
    let rippleAlpha: Double
    let shallow: Color
    let sandLight: Color
    let sandDark: Color
    let fringe: Color
    let greenLight: Color
    let greenDark: Color
    let stripe: Color
    let pole: Color
    let teeMarker: Color
    let foam: Color
    let pill: Color

    init(scheme: ColorScheme) {
        if scheme == .dark {
            waterTop = Color(red: 0.08, green: 0.22, blue: 0.36)
            waterBottom = Color(red: 0.05, green: 0.14, blue: 0.27)
            rippleAlpha = 0.22
            shallow = Color(red: 0.22, green: 0.50, blue: 0.58).opacity(0.55)
            sandLight = Color(red: 0.76, green: 0.68, blue: 0.50)
            sandDark = Color(red: 0.62, green: 0.54, blue: 0.38)
            fringe = Color(red: 0.16, green: 0.44, blue: 0.21)
            greenLight = Color(red: 0.36, green: 0.68, blue: 0.34)
            greenDark = Color(red: 0.25, green: 0.55, blue: 0.26)
            stripe = Color.white.opacity(0.07)
            pole = Color(white: 0.88)
            teeMarker = Color(red: 0.95, green: 0.35, blue: 0.3)
            foam = Color(red: 0.82, green: 0.92, blue: 0.98)
            pill = Color(white: 0.1).opacity(0.85)
        } else {
            waterTop = Color(red: 0.36, green: 0.68, blue: 0.88)
            waterBottom = Color(red: 0.20, green: 0.51, blue: 0.78)
            rippleAlpha = 0.4
            shallow = Color(red: 0.62, green: 0.90, blue: 0.92).opacity(0.6)
            sandLight = Color(red: 0.97, green: 0.90, blue: 0.70)
            sandDark = Color(red: 0.88, green: 0.77, blue: 0.54)
            fringe = Color(red: 0.24, green: 0.58, blue: 0.27)
            greenLight = Color(red: 0.52, green: 0.84, blue: 0.44)
            greenDark = Color(red: 0.35, green: 0.70, blue: 0.33)
            stripe = Color.white.opacity(0.11)
            pole = Color(white: 0.97)
            teeMarker = Color(red: 0.9, green: 0.2, blue: 0.2)
            foam = Color.white
            pill = Color.white.opacity(0.9)
        }
    }
}

/// retro-golf's power meter, flattened: the marker slides along a track, the white line is the
/// sweet spot and the flag marks the power that reaches the pin in calm air.
private struct IslandGolfMeter: View {
    let model: IslandGolfModel

    var body: some View {
        Canvas { context, size in
            let trackHeight: CGFloat = 16
            let track = CGRect(x: 0, y: 10, width: size.width, height: trackHeight)
            func x(_ fraction: Double) -> CGFloat { fraction * size.width }

            let trackShape = Path(roundedRect: track, cornerRadius: 5)
            context.fill(trackShape, with: .linearGradient(Gradient(colors: [Theme.surfaceStrong, Theme.surface]),
                                                           startPoint: CGPoint(x: 0, y: track.minY),
                                                           endPoint: CGPoint(x: 0, y: track.maxY)))
            context.stroke(trackShape, with: .color(Theme.mutedInk.opacity(0.2)), lineWidth: 1)

            // Power built so far (or locked).
            let sweet = IslandGolfModel.sweetSpot
            let left: Double?
            switch model.phase {
            case .backswing: left = min(model.marker, sweet)
            case .downswing, .flying, .rolling, .done: left = model.backswingMark
            case .aiming: left = nil
            }
            if let left, left < sweet {
                let fill = CGRect(x: x(left), y: track.minY, width: x(sweet) - x(left), height: track.height)
                context.fill(Path(roundedRect: fill, cornerRadius: min(3, fill.width / 2)),
                             with: .linearGradient(Gradient(colors: [Theme.accent.opacity(0.75), Theme.accent.opacity(0.3)]),
                                                   startPoint: CGPoint(x: fill.minX, y: 0), endPoint: CGPoint(x: fill.maxX, y: 0)))
            }

            // Pin flag.
            let pinX = x(model.pinMarker)
            var pole = Path()
            pole.move(to: CGPoint(x: pinX, y: track.maxY))
            pole.addLine(to: CGPoint(x: pinX, y: 0))
            context.stroke(pole, with: .color(Theme.failure), lineWidth: 2)
            var flag = Path()
            flag.move(to: CGPoint(x: pinX, y: 0))
            flag.addLine(to: CGPoint(x: pinX + 9, y: 3.5))
            flag.addLine(to: CGPoint(x: pinX, y: 7))
            flag.closeSubpath()
            context.fill(flag, with: .color(Theme.failure))

            // Sweet spot.
            context.fill(Path(CGRect(x: x(sweet) - 1.5, y: track.minY - 3, width: 3, height: track.height + 6)),
                         with: .color(Theme.ink))

            // Locked power.
            if let mark = model.backswingMark {
                context.fill(Path(CGRect(x: x(mark) - 1.5, y: track.minY, width: 3, height: track.height)),
                             with: .color(Theme.warning))
            }

            // Marker.
            let mx = x(model.marker)
            var marker = Path()
            marker.move(to: CGPoint(x: mx, y: track.maxY + 1))
            marker.addLine(to: CGPoint(x: mx + 7, y: track.maxY + 12))
            marker.addLine(to: CGPoint(x: mx - 7, y: track.maxY + 12))
            marker.closeSubpath()
            context.fill(marker, with: .color(Theme.ink))
        }
    }
}
