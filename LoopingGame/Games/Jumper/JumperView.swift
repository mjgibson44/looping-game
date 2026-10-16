import SwiftUI

struct JumperView: View {
    let ctx: MiniGameContext
    @State private var model: JumperModel
    @State private var reported = false
    @Environment(\.colorScheme) private var colorScheme
    /// Cosmetic scenery from its own RNG, so it never touches the puzzle's random sequence.
    private let scenery: JumperScenery

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = JumperGenerator.generate(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: JumperModel(puzzle: puzzle))
        scenery = JumperScenery(seed: ctx.seed)
    }

    var body: some View {
        MiniGameScaffold(headline: "Don't get hit") {
            VStack(spacing: 14) {
                progressBar
                Canvas { context, size in draw(in: &context, size: size) }
                    .aspectRatio(JumperTuning.viewWidth / JumperTuning.viewHeight, contentMode: .fit)
                    .background(RoundedRectangle(cornerRadius: Theme.cornerRadius).fill(Theme.surface))
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
                    )
                Spacer(minLength: 0)
                HStack(spacing: 12) {
                    PressButton(
                        title: "Duck",
                        systemImage: "arrow.down",
                        tint: Theme.warning,
                        isEnabled: model.outcome == .playing,
                        onPress: { model.duck() }
                    )
                    PressButton(
                        title: "Jump",
                        systemImage: "arrow.up",
                        isEnabled: model.outcome == .playing,
                        onPress: { model.jump() }
                    )
                }
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private var progressBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surface)
                Capsule()
                    .fill(LinearGradient(colors: [Theme.success.mix(with: .white, by: 0.2), Theme.success],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: proxy.size.width * model.progress)
            }
            .overlay(Capsule().stroke(Theme.mutedInk.opacity(0.15), lineWidth: 1))
        }
        .frame(height: 6)
    }

    private func report(_ outcome: JumperModel.Outcome) {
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
        // An empty canvas would make `s` zero and the rivet count below NaN (an Int conversion trap).
        guard size.width > 0, size.height > 0 else { return }
        let t = JumperTuning.self
        let palette = JumperPalette(scheme: colorScheme)
        let s = size.width / CGFloat(t.viewWidth)
        let groundY = size.height - CGFloat(t.groundDepth) * s
        func screen(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: CGFloat(x) * s, y: groundY - CGFloat(y) * s)
        }
        let scroll = model.scroll

        drawSky(&context, size: size, s: s, palette: palette, scroll: scroll)
        drawHills(&context, size: size, s: s, groundY: groundY, palette: palette, scroll: scroll)
        drawGround(&context, size: size, s: s, groundY: groundY, palette: palette, scroll: scroll)

        // Finish gate: a checkered post.
        let finishX = model.puzzle.finishX - scroll
        if finishX < t.viewWidth + 0.5 {
            drawFinish(&context, at: screen(finishX, 0), top: 0, s: s, palette: palette)
        }

        // Obstacles.
        let top = t.viewHeight - t.groundDepth
        for (index, obstacle) in model.puzzle.obstacles.enumerated() {
            let left = obstacle.x - scroll
            if left > t.viewWidth { break }
            if left + obstacle.width < 0 { continue }
            let isHit = model.hitObstacleIndex == index
            switch obstacle.kind {
            case .low:
                let a = screen(left, t.lowHeight)
                let rect = CGRect(x: a.x, y: a.y, width: CGFloat(obstacle.width) * s, height: CGFloat(t.lowHeight) * s)
                drawCrate(&context, rect: rect, s: s, isHit: isHit, palette: palette)
            case .high:
                let a = screen(left, top)
                let rect = CGRect(x: a.x, y: a.y, width: CGFloat(obstacle.width) * s,
                                  height: CGFloat(top - t.highBottom) * s)
                drawHangingBeam(&context, rect: rect, s: s, isHit: isHit, palette: palette)
            }
        }

        drawPlayer(&context, s: s, groundY: groundY, screen: screen)
    }

    // MARK: Scenery

    private func drawSky(_ context: inout GraphicsContext, size: CGSize, s: CGFloat, palette: JumperPalette,
                         scroll: Double) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
            Gradient(colors: [palette.skyTop, palette.skyBottom]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)
        ))
        if palette.isDark {
            var stars = Path()
            for star in scenery.stars {
                let p = CGPoint(x: CGFloat(star.x) * size.width, y: CGFloat(star.y) * size.height * 0.55)
                let r = CGFloat(star.size)
                stars.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            }
            context.fill(stars, with: .color(Color.white.opacity(0.7)))
        }

        // Sun or moon, fixed in the sky.
        let sun = CGPoint(x: size.width * 0.78, y: 0.75 * s)
        let glow = 1.1 * s
        context.fill(Path(ellipseIn: CGRect(x: sun.x - glow, y: sun.y - glow, width: glow * 2, height: glow * 2)),
                     with: .radialGradient(Gradient(colors: [palette.sunGlow, palette.sunGlow.opacity(0)]),
                                           center: sun, startRadius: 0, endRadius: glow))
        let r = 0.36 * s
        let disc = Path(ellipseIn: CGRect(x: sun.x - r, y: sun.y - r, width: r * 2, height: r * 2))
        context.fill(disc, with: .color(palette.sun))
        if palette.isDark {
            var shade = context
            shade.clip(to: disc)
            shade.fill(Path(ellipseIn: CGRect(x: sun.x - r * 0.5, y: sun.y - r * 1.2, width: r * 2, height: r * 2)),
                       with: .color(palette.skyTop.opacity(0.85)))
        }

        // Clouds: the slowest parallax layer.
        let span = JumperTuning.viewWidth + 3
        for cloud in scenery.clouds {
            let x = Self.wrap(cloud.x - scroll * 0.08, span) - 1.5
            let c = CGPoint(x: CGFloat(x) * s, y: CGFloat(cloud.y) * s)
            let w = CGFloat(cloud.width) * s
            var puff = Path()
            puff.addEllipse(in: CGRect(x: c.x - w * 0.5, y: c.y - w * 0.12, width: w, height: w * 0.28))
            puff.addEllipse(in: CGRect(x: c.x - w * 0.32, y: c.y - w * 0.28, width: w * 0.38, height: w * 0.34))
            puff.addEllipse(in: CGRect(x: c.x - w * 0.06, y: c.y - w * 0.36, width: w * 0.42, height: w * 0.42))
            context.fill(puff, with: .color(palette.cloud))
        }
    }

    /// Distant mountains and nearer hills, each scrolling slower than the ground.
    private func drawHills(_ context: inout GraphicsContext, size: CGSize, s: CGFloat, groundY: CGFloat,
                           palette: JumperPalette, scroll: Double) {
        let layers: [(factor: Double, base: Double, amplitude: Double, frequency: Double, color: Color, phase: Double)] = [
            (0.15, 1.7, 0.55, 0.55, palette.farHill, scenery.hillPhases.0),
            (0.4, 0.75, 0.3, 0.95, palette.nearHill, scenery.hillPhases.1),
        ]
        for layer in layers {
            let offset = scroll * layer.factor
            var hill = Path()
            hill.move(to: CGPoint(x: 0, y: groundY))
            var x = 0.0
            while x <= JumperTuning.viewWidth + 0.25 {
                let world = x + offset
                let wave1 = sin(world * layer.frequency + layer.phase)
                let wave2 = sin(world * layer.frequency * 2.3 + layer.phase * 1.7)
                let h = layer.base + layer.amplitude * (0.7 * wave1 + 0.3 * wave2)
                hill.addLine(to: CGPoint(x: CGFloat(x) * s, y: groundY - CGFloat(h) * s))
                x += 0.25
            }
            hill.addLine(to: CGPoint(x: size.width, y: groundY))
            hill.closeSubpath()
            context.fill(hill, with: .linearGradient(
                Gradient(colors: [layer.color, layer.color.deepened()]),
                startPoint: CGPoint(x: 0, y: groundY - CGFloat(layer.base + layer.amplitude) * s),
                endPoint: CGPoint(x: 0, y: groundY)
            ))
        }
    }

    /// Grass on top of a dirt band, with pebbles and tufts that scroll with the world.
    private func drawGround(_ context: inout GraphicsContext, size: CGSize, s: CGFloat, groundY: CGFloat,
                            palette: JumperPalette, scroll: Double) {
        let dirt = CGRect(x: 0, y: groundY, width: size.width, height: size.height - groundY)
        context.fill(Path(dirt), with: .linearGradient(
            Gradient(colors: [palette.dirt, palette.dirt.deepened()]),
            startPoint: CGPoint(x: 0, y: dirt.minY), endPoint: CGPoint(x: 0, y: dirt.maxY)
        ))

        let tile = 0.55
        let firstTile = Int(floor(scroll / tile)) - 1
        let lastTile = Int(floor((scroll + JumperTuning.viewWidth) / tile)) + 1
        var pebbles = Path()
        var tufts = Path()
        for index in firstTile...lastTile {
            let h1 = Self.hash01(Double(index) * 12.9898 + scenery.groundSalt)
            let h2 = Self.hash01(Double(index) * 78.233 + scenery.groundSalt)
            let worldX = Double(index) * tile + h1 * tile
            let x = CGFloat(worldX - scroll) * s
            let depth = CGFloat(0.17 + 0.25 * h2) * s
            let r = CGFloat(0.025 + 0.03 * h1) * s
            pebbles.addEllipse(in: CGRect(x: x - r * 1.3, y: groundY + depth - r, width: r * 2.6, height: r * 1.8))
            if h2 > 0.35 {
                let tx = CGFloat(worldX + 0.2 - scroll) * s
                let blade = CGFloat(0.09 + 0.06 * h1) * s
                tufts.move(to: CGPoint(x: tx - 2.5, y: groundY + 1))
                tufts.addLine(to: CGPoint(x: tx - 3.5, y: groundY - blade * 0.7))
                tufts.move(to: CGPoint(x: tx, y: groundY + 1))
                tufts.addLine(to: CGPoint(x: tx + 0.5, y: groundY - blade))
                tufts.move(to: CGPoint(x: tx + 2.5, y: groundY + 1))
                tufts.addLine(to: CGPoint(x: tx + 4, y: groundY - blade * 0.65))
            }
        }
        context.fill(pebbles, with: .color(palette.pebble))

        let grassDepth = max(3, 0.1 * s)
        context.fill(Path(CGRect(x: 0, y: groundY, width: size.width, height: grassDepth)), with: .linearGradient(
            Gradient(colors: [palette.grass, palette.grass.deepened()]),
            startPoint: CGPoint(x: 0, y: groundY), endPoint: CGPoint(x: 0, y: groundY + grassDepth)
        ))
        context.stroke(tufts, with: .color(palette.grass), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
    }

    /// A checkered post from the ground to the top of the view, with a pennant.
    private func drawFinish(_ context: inout GraphicsContext, at foot: CGPoint, top: CGFloat, s: CGFloat,
                            palette: JumperPalette) {
        let square = 0.16 * s
        let column = CGRect(x: foot.x - square, y: top, width: square * 2, height: foot.y - top)
        context.fill(Path(column), with: .color(Color.white))
        var dark = Path()
        var row = 0
        var y = foot.y - square
        while y > top - square {
            let x = row.isMultiple(of: 2) ? column.minX : column.minX + square
            dark.addRect(CGRect(x: x, y: y, width: square, height: square))
            y -= square
            row += 1
        }
        var squares = context
        squares.clip(to: Path(column))
        squares.fill(dark, with: .color(Color(white: 0.12)))
        context.stroke(Path(column), with: .color(Color.black.opacity(0.3)), lineWidth: 1)
        // A pennant waving on the game clock.
        let wave = CGFloat(sin(model.time * 7)) * 0.05 * s
        let flagTop = CGPoint(x: column.maxX, y: top + 0.25 * s)
        var flag = Path()
        flag.move(to: flagTop)
        flag.addQuadCurve(to: CGPoint(x: flagTop.x + 0.6 * s, y: flagTop.y + 0.2 * s + wave),
                          control: CGPoint(x: flagTop.x + 0.3 * s, y: flagTop.y - wave))
        flag.addLine(to: CGPoint(x: flagTop.x, y: flagTop.y + 0.4 * s))
        flag.closeSubpath()
        context.fill(flag, with: .color(Theme.success))
    }

    // MARK: Obstacles

    /// A wooden crate with a frame, a diagonal brace and nails.
    private func drawCrate(_ context: inout GraphicsContext, rect: CGRect, s: CGFloat, isHit: Bool,
                           palette: JumperPalette) {
        // Contact shadow.
        context.fill(Path(ellipseIn: CGRect(x: rect.minX - 2, y: rect.maxY - 2, width: rect.width + 4, height: 5)),
                     with: .color(Color.black.opacity(0.22)))
        let light = isHit ? Theme.failure.mix(with: .white, by: 0.2) : palette.crateLight
        let dark = isHit ? Theme.failure.deepened() : palette.crateDark
        let shape = Path(roundedRect: rect, cornerRadius: 3)
        context.fill(shape, with: .linearGradient(
            Gradient(colors: [light, dark]),
            startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
        ))
        let inset = max(3, 0.07 * s)
        let inner = rect.insetBy(dx: inset, dy: inset)
        var planks = Path()
        planks.addRect(inner)
        planks.move(to: CGPoint(x: inner.minX, y: inner.maxY))
        planks.addLine(to: CGPoint(x: inner.maxX, y: inner.minY))
        context.stroke(planks, with: .color(dark.mix(with: .black, by: 0.35)), lineWidth: max(1.5, inset * 0.45))
        var nails = Path()
        let nail: CGFloat = 1.3
        for corner in [CGPoint(x: rect.minX + inset / 2, y: rect.minY + inset / 2),
                       CGPoint(x: rect.maxX - inset / 2, y: rect.minY + inset / 2),
                       CGPoint(x: rect.minX + inset / 2, y: rect.maxY - inset / 2),
                       CGPoint(x: rect.maxX - inset / 2, y: rect.maxY - inset / 2)] {
            nails.addEllipse(in: CGRect(x: corner.x - nail, y: corner.y - nail, width: nail * 2, height: nail * 2))
        }
        context.fill(nails, with: .color(Color(white: 0.85).opacity(0.8)))
        context.stroke(shape, with: .color(Color.black.opacity(0.35)), lineWidth: 1)
    }

    /// A steel girder with a hazard-striped edge, hung from two chains. The girder covers the
    /// bottom of the obstacle, so anything that hits the obstacle visibly hits the girder.
    private func drawHangingBeam(_ context: inout GraphicsContext, rect: CGRect, s: CGFloat, isHit: Bool,
                                 palette: JumperPalette) {
        let beamHeight = min(rect.height, 0.75 * s)
        let beam = CGRect(x: rect.minX, y: rect.maxY - beamHeight, width: rect.width, height: beamHeight)

        // Chains.
        var links = Path()
        let linkHeight = 0.16 * s
        let linkWidth = 0.08 * s
        for x in [rect.minX + rect.width * 0.22, rect.maxX - rect.width * 0.22] {
            var y = beam.minY - linkHeight * 0.9
            var index = 0
            while y > rect.minY - linkHeight {
                let w = index.isMultiple(of: 2) ? linkWidth : linkWidth * 0.45
                links.addEllipse(in: CGRect(x: x - w / 2, y: y, width: w, height: linkHeight))
                y -= linkHeight * 0.8
                index += 1
            }
        }
        context.stroke(links, with: .color(palette.chain), lineWidth: 1.6)

        let light = isHit ? Theme.failure.mix(with: .white, by: 0.2) : palette.steelLight
        let dark = isHit ? Theme.failure.deepened() : palette.steelDark
        let shape = Path(roundedRect: beam, cornerRadius: 3)
        context.fill(shape, with: .linearGradient(
            Gradient(colors: [light, dark]),
            startPoint: CGPoint(x: beam.minX, y: beam.minY), endPoint: CGPoint(x: beam.minX, y: beam.maxY)
        ))

        // Hazard stripes along the bottom edge.
        let band = CGRect(x: beam.minX, y: beam.maxY - beamHeight * 0.32, width: beam.width, height: beamHeight * 0.32)
        var stripes = Path()
        let pitch = max(6, 0.22 * s)
        var x = band.minX - band.height
        while x < band.maxX {
            stripes.move(to: CGPoint(x: x, y: band.maxY))
            stripes.addLine(to: CGPoint(x: x + pitch / 2, y: band.maxY))
            stripes.addLine(to: CGPoint(x: x + pitch / 2 + band.height, y: band.minY))
            stripes.addLine(to: CGPoint(x: x + band.height, y: band.minY))
            stripes.closeSubpath()
            x += pitch
        }
        var bandLayer = context
        bandLayer.clip(to: shape)
        bandLayer.fill(Path(band), with: .color(Color.yellow))
        bandLayer.fill(stripes, with: .color(Color(white: 0.12)))

        // Rivets along the top.
        var rivets = Path()
        let rivet: CGFloat = 1.4
        let count = max(2, Int(beam.width / (0.28 * s)))
        for k in 0..<count {
            let rx = beam.minX + beam.width * (CGFloat(k) + 0.5) / CGFloat(count)
            rivets.addEllipse(in: CGRect(x: rx - rivet, y: beam.minY + 0.1 * s - rivet, width: rivet * 2, height: rivet * 2))
        }
        context.fill(rivets, with: .color(Color.white.opacity(0.55)))
        context.stroke(shape, with: .color(Color.black.opacity(0.4)), lineWidth: 1)
    }

    // MARK: Player

    /// A round little runner with a headband, an eye, swinging legs and a shadow. It fills the
    /// same rectangle the plain block did.
    private func drawPlayer(_ context: inout GraphicsContext, s: CGFloat, groundY: CGFloat,
                            screen: (Double, Double) -> CGPoint) {
        let t = JumperTuning.self
        let height = model.playerVisualHeight
        let bottom = model.playerBottom
        let origin = screen(t.playerX - t.playerWidth / 2, bottom + height)
        let rect = CGRect(x: origin.x, y: origin.y, width: CGFloat(t.playerWidth) * s, height: CGFloat(height) * s)
        let time = model.time
        let lost = model.outcome == .lost
        let grounded = bottom <= 0.001
        let running = grounded && !model.isDucking && model.outcome == .playing

        // Shadow, shrinking as the runner rises.
        let lift = CGFloat(1 / (1 + bottom * 1.2))
        let shadowWidth = rect.width * 1.1 * lift
        context.fill(Path(ellipseIn: CGRect(x: rect.midX - shadowWidth / 2, y: groundY - 2.5,
                                            width: shadowWidth, height: 5)),
                     with: .color(Color.black.opacity(0.25 * Double(lift))))

        // Dust kicked up behind while running.
        if running {
            for i in 0..<3 {
                let phase = time * 3 + Double(i) / 3
                let age = CGFloat(phase - floor(phase))
                let r = (0.04 + 0.06 * age) * s
                let p = CGPoint(x: rect.minX - age * 0.55 * s, y: groundY - 0.05 * s - age * 0.12 * s)
                context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                             with: .color(Color(white: 0.9).opacity(Double(0.55 * (1 - age)))))
            }
        }

        let color: Color = lost ? Theme.failure : Theme.accent
        let legLength = rect.height * (model.isDucking ? 0.2 : 0.26)
        let torso = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - legLength * 0.7)

        // Legs and shoes.
        let hipY = torso.maxY - 0.05 * s
        let footY = rect.maxY - 0.04 * s
        let swing: CGFloat = running ? CGFloat(sin(time * 18)) * 0.13 * s : 0
        let spread: CGFloat = grounded ? (model.isDucking ? 0.16 * s : 0.06 * s) : 0.1 * s
        let tuck: CGFloat = grounded ? 0 : 0.06 * s
        var legs = Path()
        var shoes = Path()
        for side: CGFloat in [-1, 1] {
            let hip = CGPoint(x: rect.midX + side * 0.08 * s, y: hipY)
            let foot = CGPoint(x: rect.midX + side * spread + side * swing, y: footY - tuck)
            legs.move(to: hip)
            legs.addLine(to: foot)
            shoes.addEllipse(in: CGRect(x: foot.x - 0.06 * s, y: foot.y - 0.04 * s, width: 0.15 * s, height: 0.08 * s))
        }
        context.stroke(legs, with: .color(color.deepened().deepened()), style: StrokeStyle(lineWidth: max(2, 0.07 * s), lineCap: .round))
        context.fill(shoes, with: .color(Color(white: 0.15)))

        // Headband tails, streaming behind.
        let bandY = torso.minY + 0.12 * s
        let flutter = CGFloat(sin(time * 16)) * 0.05 * s
        var tails = Path()
        tails.move(to: CGPoint(x: torso.minX + 0.08 * s, y: bandY))
        tails.addQuadCurve(to: CGPoint(x: torso.minX - 0.32 * s, y: bandY - 0.02 * s + flutter),
                           control: CGPoint(x: torso.minX - 0.12 * s, y: bandY - 0.06 * s))
        tails.move(to: CGPoint(x: torso.minX + 0.08 * s, y: bandY + 0.03 * s))
        tails.addQuadCurve(to: CGPoint(x: torso.minX - 0.26 * s, y: bandY + 0.1 * s - flutter),
                           control: CGPoint(x: torso.minX - 0.1 * s, y: bandY + 0.06 * s))
        context.stroke(tails, with: .color(Theme.warning), style: StrokeStyle(lineWidth: max(2, 0.05 * s), lineCap: .round))

        // Body.
        let bodyShape = Path(roundedRect: torso, cornerRadius: min(torso.width, torso.height) * 0.45)
        context.fill(bodyShape, with: .linearGradient(
            Gradient(colors: [color.mix(with: .white, by: 0.15), color.deepened()]),
            startPoint: CGPoint(x: torso.minX, y: torso.minY), endPoint: CGPoint(x: torso.maxX, y: torso.maxY)
        ))
        var inside = context
        inside.clip(to: bodyShape)
        // Belly, and the headband across the forehead.
        inside.fill(Path(ellipseIn: CGRect(x: torso.midX - torso.width * 0.15, y: torso.midY - torso.height * 0.05,
                                           width: torso.width * 0.6, height: torso.height * 0.5)),
                    with: .color(Color.white.opacity(0.22)))
        inside.fill(Path(CGRect(x: torso.minX, y: bandY - 0.035 * s, width: torso.width, height: 0.07 * s)),
                    with: .color(Theme.warning))
        context.stroke(bodyShape, with: .color(Color.black.opacity(0.25)), lineWidth: 1)

        // Arm, swinging against the legs.
        let shoulder = CGPoint(x: torso.midX + 0.04 * s, y: torso.midY)
        let hand = CGPoint(x: shoulder.x + 0.12 * s - swing * 0.6, y: shoulder.y + (grounded ? 0.12 * s : -0.06 * s))
        var arm = Path()
        arm.move(to: shoulder)
        arm.addLine(to: hand)
        context.stroke(arm, with: .color(color.deepened().deepened()), style: StrokeStyle(lineWidth: max(2, 0.06 * s), lineCap: .round))

        // Eye, facing right (a cross once hit).
        let eyeCenter = CGPoint(x: torso.maxX - 0.17 * s, y: bandY + 0.13 * s)
        let eyeR = 0.075 * s
        if lost {
            var cross = Path()
            cross.move(to: CGPoint(x: eyeCenter.x - eyeR, y: eyeCenter.y - eyeR))
            cross.addLine(to: CGPoint(x: eyeCenter.x + eyeR, y: eyeCenter.y + eyeR))
            cross.move(to: CGPoint(x: eyeCenter.x + eyeR, y: eyeCenter.y - eyeR))
            cross.addLine(to: CGPoint(x: eyeCenter.x - eyeR, y: eyeCenter.y + eyeR))
            context.stroke(cross, with: .color(Color.white), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        } else {
            context.fill(Path(ellipseIn: CGRect(x: eyeCenter.x - eyeR, y: eyeCenter.y - eyeR * 1.15,
                                                width: eyeR * 2, height: eyeR * 2.3)),
                         with: .color(Color.white))
            let pupil = eyeR * 0.55
            context.fill(Path(ellipseIn: CGRect(x: eyeCenter.x + eyeR * 0.1 - pupil, y: eyeCenter.y - pupil,
                                                width: pupil * 2, height: pupil * 2)),
                         with: .color(Color(white: 0.1)))
        }
    }

    // MARK: Helpers

    /// `value` wrapped into 0..<span.
    private static func wrap(_ value: Double, _ span: Double) -> Double {
        let m = value.truncatingRemainder(dividingBy: span)
        return m < 0 ? m + span : m
    }

    /// A fixed hash to 0..<1, for decoration only.
    private static func hash01(_ value: Double) -> Double {
        let h = sin(value) * 43758.5453
        return h - floor(h)
    }
}

// MARK: - Scenery and palette

/// Seeded positions for the cosmetic scenery.
private struct JumperScenery {
    struct Cloud {
        /// World x before parallax.
        let x: Double
        /// Screen units from the top of the view.
        let y: Double
        let width: Double
    }

    struct Star {
        let x: Double
        let y: Double
        let size: Double
    }

    let clouds: [Cloud]
    let stars: [Star]
    let hillPhases: (Double, Double)
    /// Offsets the ground pattern so each round's pebbles differ.
    let groundSalt: Double

    init(seed: UInt64) {
        var rng = SeededRNG(seed: seed ^ 0x3C6E_F372_FE94_F82B)
        var clouds: [Cloud] = []
        for k in 0..<3 {
            clouds.append(Cloud(x: Double(k) * 4 + rng.unit() * 2,
                                y: 0.45 + rng.unit() * 0.9,
                                width: 1.1 + rng.unit() * 0.8))
        }
        self.clouds = clouds
        stars = (0..<20).map { _ in Star(x: rng.unit(), y: rng.unit(), size: 0.5 + rng.unit() * 0.7) }
        hillPhases = (rng.unit() * 2 * .pi, rng.unit() * 2 * .pi)
        groundSalt = rng.unit() * 100
    }
}

private struct JumperPalette {
    let isDark: Bool
    let skyTop: Color
    let skyBottom: Color
    let sun: Color
    let sunGlow: Color
    let cloud: Color
    let farHill: Color
    let nearHill: Color
    let grass: Color
    let dirt: Color
    let pebble: Color
    let crateLight: Color
    let crateDark: Color
    let steelLight: Color
    let steelDark: Color
    let chain: Color

    init(scheme: ColorScheme) {
        isDark = scheme == .dark
        crateLight = Color(red: 0.82, green: 0.6, blue: 0.36)
        crateDark = Color(red: 0.58, green: 0.38, blue: 0.2)
        if isDark {
            skyTop = Color(red: 0.06, green: 0.08, blue: 0.2)
            skyBottom = Color(red: 0.24, green: 0.22, blue: 0.4)
            sun = Color(red: 0.95, green: 0.94, blue: 0.85)
            sunGlow = Color(red: 0.8, green: 0.85, blue: 1).opacity(0.25)
            cloud = Color(red: 0.55, green: 0.58, blue: 0.75).opacity(0.3)
            farHill = Color(red: 0.17, green: 0.2, blue: 0.34)
            nearHill = Color(red: 0.13, green: 0.25, blue: 0.26)
            grass = Color(red: 0.22, green: 0.45, blue: 0.28)
            dirt = Color(red: 0.32, green: 0.23, blue: 0.18)
            pebble = Color(red: 0.45, green: 0.36, blue: 0.3)
            steelLight = Color(red: 0.55, green: 0.58, blue: 0.65)
            steelDark = Color(red: 0.3, green: 0.32, blue: 0.38)
            chain = Color(red: 0.7, green: 0.72, blue: 0.78)
        } else {
            skyTop = Color(red: 0.45, green: 0.72, blue: 0.98)
            skyBottom = Color(red: 0.88, green: 0.95, blue: 1)
            sun = Color(red: 1, green: 0.88, blue: 0.4)
            sunGlow = Color(red: 1, green: 0.85, blue: 0.4).opacity(0.5)
            cloud = Color.white.opacity(0.9)
            farHill = Color(red: 0.62, green: 0.74, blue: 0.82)
            nearHill = Color(red: 0.5, green: 0.74, blue: 0.5)
            grass = Color(red: 0.32, green: 0.66, blue: 0.3)
            dirt = Color(red: 0.6, green: 0.44, blue: 0.3)
            pebble = Color(red: 0.48, green: 0.34, blue: 0.24)
            steelLight = Color(red: 0.6, green: 0.63, blue: 0.7)
            steelDark = Color(red: 0.36, green: 0.38, blue: 0.45)
            chain = Color(red: 0.35, green: 0.37, blue: 0.42)
        }
    }
}
