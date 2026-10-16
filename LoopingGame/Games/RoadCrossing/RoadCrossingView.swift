import SwiftUI

struct RoadCrossingView: View {
    let ctx: MiniGameContext
    @State private var model: RoadCrossingModel
    @State private var reported = false
    @Environment(\.colorScheme) private var colorScheme

    /// Vehicle paint. Avoids yellow and orange so nothing looks like the chick.
    private static let carColors: [Color] = [.red, .purple, .teal, .pink, .indigo, .blue, .mint, .brown]

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = RoadCrossingGenerator.generate(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: RoadCrossingModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Get across") {
            VStack(spacing: 14) {
                Canvas { context, size in draw(in: &context, size: size) }
                    .aspectRatio(RoadCrossingTuning.width / Double(model.puzzle.rowCount), contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                            .strokeBorder(.white.opacity(0.25), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                PressButton(
                    title: "Hop",
                    systemImage: "arrow.up",
                    isEnabled: model.outcome == .playing,
                    onPress: { model.hop() }
                )
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private func report(_ outcome: RoadCrossingModel.Outcome) {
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
        let tune = RoadCrossingTuning.self
        let puzzle = model.puzzle
        let palette = RoadCrossingPalette(scheme: colorScheme)
        let s = size.width / CGFloat(tune.width)
        let rows = puzzle.rowCount
        func rowTop(_ row: Double) -> CGFloat { CGFloat(Double(rows) - 1 - row) * s }

        // Ground: grass on the safe rows, asphalt on the traffic lanes.
        for (index, lane) in puzzle.lanes.enumerated() {
            let band = CGRect(x: 0, y: rowTop(Double(index)), width: size.width, height: s)
            if lane.isSafe {
                drawGrass(&context, band: band, row: index, isGoal: index == puzzle.goalRow, palette: palette, s: s)
            } else {
                drawAsphalt(&context, band: band, row: index, palette: palette, s: s)
            }
        }

        // Kerbs and road markings along every row edge.
        for index in 0..<(rows - 1) {
            drawBoundary(&context, below: puzzle.lanes[index], above: puzzle.lanes[index + 1],
                         y: rowTop(Double(index)), width: size.width, palette: palette, s: s)
        }

        // Traffic. The body rect is exactly the old drawn car, so it still matches the hitbox.
        for (index, lane) in puzzle.lanes.enumerated() where !lane.isSafe {
            let y = rowTop(Double(index))
            for (carIndex, car) in lane.cars.enumerated() {
                let color = Self.carColors[(index * 3 + carIndex) % Self.carColors.count]
                let x = lane.carX(car, at: model.time)
                for k in -1...0 {
                    let left = x + Double(k) * lane.period
                    guard left < tune.width, left + car.length > 0 else { continue }
                    let rect = CGRect(x: CGFloat(left) * s + 1, y: y + s * 0.15,
                                      width: CGFloat(car.length) * s - 2, height: s * 0.7)
                    drawVehicle(&context, body: rect, color: color, facingRight: lane.speed > 0,
                                isTruck: car.length >= 1.75, palette: palette, s: s)
                }
            }
        }

        // Goal flag, with a little shadow on the grass.
        let flagPoint = CGPoint(x: size.width - s * 0.5, y: rowTop(Double(puzzle.goalRow)) + s / 2)
        softEllipse(&context, center: CGPoint(x: flagPoint.x + s * 0.06, y: flagPoint.y + s * 0.3),
                    width: s * 0.6, height: s * 0.2, color: palette.shadow)
        var flag = context.resolve(Image(systemName: "flag.checkered"))
        flag.shading = .color(palette.flag)
        context.draw(flag, at: flagPoint)

        // Player.
        let center = CGPoint(x: CGFloat(tune.playerX) * s, y: rowTop(model.visualRow) + s / 2)
        drawChick(&context, center: center, s: s, palette: palette)
    }

    // MARK: Ground

    private func drawGrass(_ context: inout GraphicsContext, band: CGRect, row: Int, isGoal: Bool,
                           palette: RoadCrossingPalette, s: CGFloat) {
        context.fill(Path(band), with: .linearGradient(
            Gradient(colors: [palette.grassTop, palette.grassBottom]),
            startPoint: CGPoint(x: 0, y: band.minY), endPoint: CGPoint(x: 0, y: band.maxY)))

        // Mowing stripes.
        var stripes = Path()
        let stripe = s * 0.5
        var x: CGFloat = 0
        while x < band.width {
            stripes.addRect(CGRect(x: x, y: band.minY, width: stripe, height: band.height))
            x += stripe * 2
        }
        context.fill(stripes, with: .color(palette.grassStripe))

        // Grass tufts, scattered from the round's seed.
        var tufts = Path()
        let tuftCount = 9
        let blade = s * 0.13
        for i in 0..<tuftCount {
            let slot = band.width / CGFloat(tuftCount)
            let tx = (CGFloat(i) + 0.15 + 0.7 * decor(row, i * 2)) * slot
            let ty = band.minY + s * (0.38 + 0.42 * decor(row, i * 2 + 1))
            let base = CGPoint(x: tx, y: ty)
            tufts.move(to: base)
            tufts.addLine(to: CGPoint(x: tx - blade * 0.45, y: ty - blade * 0.8))
            tufts.move(to: base)
            tufts.addLine(to: CGPoint(x: tx, y: ty - blade))
            tufts.move(to: base)
            tufts.addLine(to: CGPoint(x: tx + blade * 0.45, y: ty - blade * 0.8))
        }
        context.stroke(tufts, with: .color(palette.tuft),
                       style: StrokeStyle(lineWidth: max(1, s * 0.035), lineCap: .round))

        // Flowers on the goal row.
        guard isGoal else { return }
        var petals = Path()
        var hearts = Path()
        let flowerCount = 6
        let petal = s * 0.07
        for i in 0..<flowerCount {
            let slot = (band.width - s) / CGFloat(flowerCount)
            let fx = (CGFloat(i) + 0.2 + 0.6 * decor(row + 100, i * 2)) * slot
            let fy = band.minY + s * (0.3 + 0.45 * decor(row + 100, i * 2 + 1))
            for (dx, dy) in [(-1.0, 0.0), (1.0, 0.0), (0.0, -1.0), (0.0, 1.0)] {
                let px = fx + CGFloat(dx) * petal
                let py = fy + CGFloat(dy) * petal
                petals.addEllipse(in: CGRect(x: px - petal, y: py - petal, width: petal * 2, height: petal * 2))
            }
            hearts.addEllipse(in: CGRect(x: fx - petal * 0.8, y: fy - petal * 0.8, width: petal * 1.6, height: petal * 1.6))
        }
        context.fill(petals, with: .color(palette.petal))
        context.fill(hearts, with: .color(.yellow))
    }

    private func drawAsphalt(_ context: inout GraphicsContext, band: CGRect, row: Int,
                             palette: RoadCrossingPalette, s: CGFloat) {
        context.fill(Path(band), with: .linearGradient(
            Gradient(colors: [palette.asphaltEdge, palette.asphalt, palette.asphaltEdge]),
            startPoint: CGPoint(x: 0, y: band.minY), endPoint: CGPoint(x: 0, y: band.maxY)))

        // Faint tyre-worn strips where the wheels run.
        var wear = Path()
        wear.addRect(CGRect(x: 0, y: band.minY + s * 0.17, width: band.width, height: s * 0.1))
        wear.addRect(CGRect(x: 0, y: band.minY + s * 0.73, width: band.width, height: s * 0.1))
        context.fill(wear, with: .color(palette.wear))

        // Speckled grit.
        var grit = Path()
        let count = 14
        for i in 0..<count {
            let gx = decor(row + 50, i * 2) * band.width
            let gy = band.minY + s * (0.1 + 0.8 * decor(row + 50, i * 2 + 1))
            let r = s * (0.018 + 0.02 * decor(row + 80, i))
            grit.addEllipse(in: CGRect(x: gx - r, y: gy - r, width: r * 2, height: r * 2))
        }
        context.fill(grit, with: .color(palette.grit))
    }

    /// The edge between two rows at height `y`: a kerb where grass meets road, lane lines between lanes.
    private func drawBoundary(_ context: inout GraphicsContext, below: RoadCrossingLane, above: RoadCrossingLane,
                              y: CGFloat, width: CGFloat, palette: RoadCrossingPalette, s: CGFloat) {
        if below.isSafe && above.isSafe { return }
        let line = max(1.5, s * 0.05)

        if below.isSafe != above.isSafe {
            // Kerb on the grass side, edge line on the road side.
            let kerbHeight = s * 0.11
            let roadAbove = below.isSafe
            let kerb = CGRect(x: 0, y: roadAbove ? y : y - kerbHeight, width: width, height: kerbHeight)
            context.fill(Path(kerb), with: .color(palette.kerb))
            var joints = Path()
            var jx: CGFloat = s * 0.3
            while jx < width {
                joints.move(to: CGPoint(x: jx, y: kerb.minY))
                joints.addLine(to: CGPoint(x: jx, y: kerb.maxY))
                jx += s * 0.7
            }
            let lip = roadAbove ? kerb.minY : kerb.maxY
            joints.move(to: CGPoint(x: 0, y: lip))
            joints.addLine(to: CGPoint(x: width, y: lip))
            context.stroke(joints, with: .color(palette.kerbShade), lineWidth: 1)

            let edgeY = roadAbove ? y - s * 0.09 : y + s * 0.09
            var edge = Path()
            edge.move(to: CGPoint(x: 0, y: edgeY))
            edge.addLine(to: CGPoint(x: width, y: edgeY))
            context.stroke(edge, with: .color(palette.paint.opacity(0.75)), lineWidth: line * 0.8)
            return
        }

        // Two traffic lanes: dashed white if they run the same way, double yellow if not.
        if (below.speed > 0) == (above.speed > 0) {
            var dash = Path()
            dash.move(to: CGPoint(x: 0, y: y))
            dash.addLine(to: CGPoint(x: width, y: y))
            context.stroke(dash, with: .color(palette.paint),
                           style: StrokeStyle(lineWidth: line, lineCap: .butt, dash: [s * 0.4, s * 0.3]))
        } else {
            var pair = Path()
            for dy in [-s * 0.04, s * 0.04] {
                pair.move(to: CGPoint(x: 0, y: y + dy))
                pair.addLine(to: CGPoint(x: width, y: y + dy))
            }
            context.stroke(pair, with: .color(palette.centreLine), lineWidth: line * 0.7)
        }
    }

    // MARK: Vehicles

    /// A top-down car or truck filling `rect`, with its front on the side it drives towards.
    private func drawVehicle(_ context: inout GraphicsContext, body rect: CGRect, color: Color, facingRight: Bool,
                             isTruck: Bool, palette: RoadCrossingPalette, s: CGFloat) {
        let corner = s * 0.18
        // Shadow, always cast down and to the right.
        context.fill(Path(roundedRect: rect.offsetBy(dx: s * 0.05, dy: s * 0.09), cornerRadius: corner),
                     with: .color(palette.shadow))

        // Local space: origin at the centre, front towards +x.
        var k = context
        k.translateBy(x: rect.midX, y: rect.midY)
        if !facingRight { k.scaleBy(x: -1, y: 1) }
        let length = rect.width
        let halfL = length / 2
        let halfH = rect.height / 2
        let body = CGRect(x: -halfL, y: -halfH, width: length, height: rect.height)

        // Headlight beams on the road ahead.
        let reach = s * 0.5
        var beam = Path()
        beam.move(to: CGPoint(x: halfL - s * 0.04, y: -halfH * 0.75))
        beam.addLine(to: CGPoint(x: halfL + reach, y: -halfH * 1.05))
        beam.addLine(to: CGPoint(x: halfL + reach, y: halfH * 1.05))
        beam.addLine(to: CGPoint(x: halfL - s * 0.04, y: halfH * 0.75))
        beam.closeSubpath()
        k.fill(beam, with: .linearGradient(
            Gradient(colors: [palette.beam, palette.beam.opacity(0)]),
            startPoint: CGPoint(x: halfL, y: 0), endPoint: CGPoint(x: halfL + reach, y: 0)))

        // Wheels, poking out at the sides.
        let wheelW = min(s * 0.24, length * 0.2)
        let wheelH = s * 0.12
        let axles: [CGFloat] = isTruck
            ? [halfL - s * 0.3, -halfL + s * 0.3, -halfL + s * 0.62]
            : [halfL - length * 0.22, -halfL + length * 0.22]
        var wheels = Path()
        for ax in axles {
            for top in [true, false] {
                let wy = top ? -halfH - wheelH * 0.35 : halfH - wheelH * 0.65
                let tyre = CGRect(x: ax - wheelW / 2, y: wy, width: wheelW, height: wheelH)
                wheels.addPath(Path(roundedRect: tyre, cornerRadius: wheelH * 0.4))
            }
        }
        k.fill(wheels, with: .color(palette.tyre))

        // Body, rounded by a light-to-dark gradient across its width.
        let bodyPath = Path(roundedRect: body, cornerRadius: corner)
        let paint = Gradient(colors: [color.mix(with: .white, by: 0.25), color, color.deepened()])
        k.fill(bodyPath, with: .linearGradient(paint, startPoint: CGPoint(x: 0, y: -halfH),
                                               endPoint: CGPoint(x: 0, y: halfH)))

        let glass = Gradient(colors: [palette.glassLight, palette.glass])
        if isTruck {
            // Cargo box behind a short cab.
            let cab = min(s * 0.62, length * 0.36)
            let box = CGRect(x: -halfL + s * 0.03, y: -halfH + s * 0.03,
                             width: length - cab - s * 0.09, height: rect.height - s * 0.06)
            k.fill(Path(roundedRect: box, cornerRadius: s * 0.08), with: .linearGradient(
                Gradient(colors: [palette.cargoLight, palette.cargo]),
                startPoint: CGPoint(x: 0, y: box.minY), endPoint: CGPoint(x: 0, y: box.maxY)))
            var ribs = Path()
            var rx = box.minX + s * 0.28
            while rx < box.maxX - s * 0.12 {
                ribs.move(to: CGPoint(x: rx, y: box.minY + s * 0.04))
                ribs.addLine(to: CGPoint(x: rx, y: box.maxY - s * 0.04))
                rx += s * 0.28
            }
            k.stroke(ribs, with: .color(palette.cargoRib), lineWidth: 1)
            let windshield = CGRect(x: halfL - cab * 0.5, y: -halfH * 0.72, width: cab * 0.24, height: halfH * 1.44)
            k.fill(Path(roundedRect: windshield, cornerRadius: s * 0.04), with: .linearGradient(
                glass, startPoint: CGPoint(x: windshield.minX, y: windshield.minY),
                endPoint: CGPoint(x: windshield.maxX, y: windshield.maxY)))
        } else {
            // Glass cabin with the roof on top: windscreen ahead, rear window behind.
            let cabin = CGRect(x: -length * 0.3, y: -halfH * 0.74, width: length * 0.56, height: halfH * 1.48)
            k.fill(Path(roundedRect: cabin, cornerRadius: s * 0.1), with: .linearGradient(
                glass, startPoint: CGPoint(x: cabin.minX, y: cabin.minY), endPoint: CGPoint(x: cabin.maxX, y: cabin.maxY)))
            let roof = CGRect(x: -length * 0.2, y: -halfH * 0.6, width: length * 0.3, height: halfH * 1.2)
            k.fill(Path(roundedRect: roof, cornerRadius: s * 0.07), with: .linearGradient(
                Gradient(colors: [color.mix(with: .white, by: 0.35), color.mix(with: .white, by: 0.1)]),
                startPoint: CGPoint(x: 0, y: roof.minY), endPoint: CGPoint(x: 0, y: roof.maxY)))
        }
        k.stroke(bodyPath, with: .color(palette.outline), lineWidth: 0.75)

        // Headlights at the front, tail lights at the back.
        let lamp = s * 0.1
        var heads = Path()
        heads.addEllipse(in: CGRect(x: halfL - lamp * 0.95, y: -halfH + s * 0.05, width: lamp, height: lamp))
        heads.addEllipse(in: CGRect(x: halfL - lamp * 0.95, y: halfH - s * 0.05 - lamp, width: lamp, height: lamp))
        k.fill(heads, with: .color(palette.headlight))
        var tails = Path()
        tails.addRect(CGRect(x: -halfL + s * 0.015, y: -halfH + s * 0.07, width: s * 0.05, height: s * 0.11))
        tails.addRect(CGRect(x: -halfL + s * 0.015, y: halfH - s * 0.18, width: s * 0.05, height: s * 0.11))
        k.fill(tails, with: .color(palette.tailLight))
    }

    // MARK: Player

    /// A round chick seen from the front: it swells and its shadow shrinks while hopping.
    private func drawChick(_ context: inout GraphicsContext, center c: CGPoint, s: CGFloat,
                           palette: RoadCrossingPalette) {
        let tune = RoadCrossingTuning.self
        let lift = model.isHopping ? CGFloat(sin(model.hopProgress * .pi)) : 0
        let baseWidth = CGFloat(tune.playerWidth) * s
        let r = baseWidth * (1 + lift * 0.18) / 2
        let lost = model.outcome == .lost
        let plumage: Color = lost ? Theme.failure : palette.chick

        // Ground shadow.
        let shadowWidth = baseWidth * (1.0 - lift * 0.3)
        softEllipse(&context, center: CGPoint(x: c.x + s * 0.05 + lift * s * 0.06, y: c.y + r * 0.7 + lift * s * 0.1),
                    width: shadowWidth * 1.15, height: shadowWidth * 0.5, color: palette.shadow)

        // Feet.
        var feet = Path()
        for side in [CGFloat(-1), CGFloat(1)] {
            feet.addEllipse(in: CGRect(x: c.x + side * r * 0.38 - r * 0.2, y: c.y + r * 0.72, width: r * 0.4, height: r * 0.26))
        }
        context.fill(feet, with: .color(palette.beak))

        // Wings, flapping up during a hop.
        var wings = Path()
        for side in [CGFloat(-1), CGFloat(1)] {
            let wx = c.x + side * r * 0.9
            let wy = c.y + r * 0.15 - lift * r * 0.35
            wings.addEllipse(in: CGRect(x: wx - r * 0.24, y: wy - r * 0.34, width: r * 0.48, height: r * 0.68))
        }
        context.fill(wings, with: .color(plumage.deepened()))

        // Head tuft.
        var tuft = Path()
        tuft.addEllipse(in: CGRect(x: c.x - r * 0.2, y: c.y - r * 1.22, width: r * 0.22, height: r * 0.36))
        tuft.addEllipse(in: CGRect(x: c.x - r * 0.02, y: c.y - r * 1.16, width: r * 0.2, height: r * 0.3))
        context.fill(tuft, with: .color(plumage.deepened()))

        // Body.
        let bodyRect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        let fluff = Gradient(colors: [plumage.mix(with: .white, by: 0.35), plumage, plumage.deepened()])
        context.fill(Path(ellipseIn: bodyRect), with: .linearGradient(
            fluff, startPoint: CGPoint(x: bodyRect.minX, y: bodyRect.minY),
            endPoint: CGPoint(x: bodyRect.maxX, y: bodyRect.maxY)))
        context.stroke(Path(ellipseIn: bodyRect), with: .color(.white.opacity(0.9)), lineWidth: 1.5)

        // Cheeks.
        var cheeks = Path()
        for side in [CGFloat(-1), CGFloat(1)] {
            cheeks.addEllipse(in: CGRect(x: c.x + side * r * 0.55 - r * 0.14, y: c.y + r * 0.02, width: r * 0.28, height: r * 0.2))
        }
        context.fill(cheeks, with: .color(Color.pink.opacity(lost ? 0 : 0.45)))

        // Eyes: dots with a glint, or crosses after a hit.
        let eye = r * 0.24
        if lost {
            var crosses = Path()
            for side in [CGFloat(-1), CGFloat(1)] {
                let ex = c.x + side * r * 0.34
                let ey = c.y - r * 0.22
                crosses.move(to: CGPoint(x: ex - eye * 0.5, y: ey - eye * 0.5))
                crosses.addLine(to: CGPoint(x: ex + eye * 0.5, y: ey + eye * 0.5))
                crosses.move(to: CGPoint(x: ex + eye * 0.5, y: ey - eye * 0.5))
                crosses.addLine(to: CGPoint(x: ex - eye * 0.5, y: ey + eye * 0.5))
            }
            context.stroke(crosses, with: .color(palette.eye), style: StrokeStyle(lineWidth: max(1.2, r * 0.1), lineCap: .round))
        } else {
            var eyes = Path()
            var glints = Path()
            for side in [CGFloat(-1), CGFloat(1)] {
                let ex = c.x + side * r * 0.34
                let ey = c.y - r * 0.22
                eyes.addEllipse(in: CGRect(x: ex - eye / 2, y: ey - eye / 2, width: eye, height: eye))
                glints.addEllipse(in: CGRect(x: ex - eye * 0.1, y: ey - eye * 0.38, width: eye * 0.36, height: eye * 0.36))
            }
            context.fill(eyes, with: .color(palette.eye))
            context.fill(glints, with: .color(.white))
        }

        // Beak.
        var beak = Path()
        beak.move(to: CGPoint(x: c.x - r * 0.2, y: c.y - r * 0.02))
        beak.addLine(to: CGPoint(x: c.x + r * 0.2, y: c.y - r * 0.02))
        beak.addLine(to: CGPoint(x: c.x, y: c.y + r * 0.26))
        beak.closeSubpath()
        context.fill(beak, with: .color(palette.beak))
    }

    // MARK: Helpers

    /// A deterministic 0..<1 value for decoration, from the round's seed and two indices.
    private func decor(_ a: Int, _ b: Int) -> CGFloat {
        let mixA = UInt64(truncatingIfNeeded: a &+ 1) &* 0x9E37_79B9_7F4A_7C15
        let mixB = UInt64(truncatingIfNeeded: b &+ 1) &* 0xC2B2_AE3D_27D4_EB4F
        var rng = SeededRNG(seed: ctx.seed ^ mixA ^ mixB)
        return CGFloat(rng.unit())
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

/// Street scene colours, tuned separately for light and dark mode.
private struct RoadCrossingPalette {
    let grassTop: Color
    let grassBottom: Color
    let grassStripe: Color
    let tuft: Color
    let petal: Color
    let asphalt: Color
    let asphaltEdge: Color
    let wear: Color
    let grit: Color
    let kerb: Color
    let kerbShade: Color
    let paint: Color
    let centreLine: Color
    let shadow: Color
    let tyre: Color
    let glass: Color
    let glassLight: Color
    let cargo: Color
    let cargoLight: Color
    let cargoRib: Color
    let outline: Color
    let headlight: Color
    let tailLight: Color
    let beam: Color
    let chick: Color
    let beak: Color
    let eye: Color
    let flag: Color

    init(scheme: ColorScheme) {
        let dark = scheme == .dark
        grassTop = dark ? Color(red: 0.20, green: 0.42, blue: 0.25) : Color(red: 0.56, green: 0.82, blue: 0.44)
        grassBottom = dark ? Color(red: 0.15, green: 0.34, blue: 0.20) : Color(red: 0.46, green: 0.73, blue: 0.36)
        grassStripe = Color.white.opacity(dark ? 0.03 : 0.07)
        tuft = dark ? Color(red: 0.32, green: 0.60, blue: 0.35) : Color(red: 0.27, green: 0.55, blue: 0.24)
        petal = dark ? Color(red: 0.95, green: 0.80, blue: 0.90) : Color.white
        asphalt = dark ? Color(red: 0.22, green: 0.23, blue: 0.26) : Color(red: 0.36, green: 0.38, blue: 0.42)
        asphaltEdge = dark ? Color(red: 0.18, green: 0.19, blue: 0.22) : Color(red: 0.31, green: 0.33, blue: 0.37)
        wear = Color.black.opacity(dark ? 0.10 : 0.07)
        grit = Color.white.opacity(dark ? 0.07 : 0.10)
        kerb = dark ? Color(red: 0.52, green: 0.53, blue: 0.56) : Color(red: 0.84, green: 0.85, blue: 0.86)
        kerbShade = Color.black.opacity(dark ? 0.35 : 0.18)
        paint = Color.white.opacity(dark ? 0.75 : 0.9)
        centreLine = Color(red: 1.0, green: 0.80, blue: 0.20).opacity(dark ? 0.85 : 1)
        shadow = Color.black.opacity(dark ? 0.45 : 0.28)
        tyre = Color(red: 0.08, green: 0.08, blue: 0.10)
        glass = dark ? Color(red: 0.10, green: 0.14, blue: 0.22) : Color(red: 0.16, green: 0.22, blue: 0.32)
        glassLight = dark ? Color(red: 0.30, green: 0.40, blue: 0.55) : Color(red: 0.50, green: 0.66, blue: 0.82)
        cargo = dark ? Color(red: 0.62, green: 0.64, blue: 0.68) : Color(red: 0.84, green: 0.86, blue: 0.89)
        cargoLight = dark ? Color(red: 0.74, green: 0.76, blue: 0.80) : Color(red: 0.97, green: 0.97, blue: 0.98)
        cargoRib = Color.black.opacity(0.14)
        outline = Color.black.opacity(dark ? 0.45 : 0.25)
        headlight = Color(red: 1.0, green: 0.97, blue: 0.78)
        tailLight = Color(red: 0.95, green: 0.15, blue: 0.15)
        beam = Color(red: 1.0, green: 0.95, blue: 0.65).opacity(dark ? 0.32 : 0.2)
        chick = Color(red: 1.0, green: 0.84, blue: 0.20)
        beak = Color(red: 1.0, green: 0.55, blue: 0.10)
        eye = Color(red: 0.12, green: 0.10, blue: 0.10)
        flag = dark ? Color.white : Color(red: 0.10, green: 0.12, blue: 0.16)
    }
}
