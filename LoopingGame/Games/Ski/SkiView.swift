import SwiftUI

struct SkiView: View {
    let ctx: MiniGameContext
    @State private var model: SkiModel
    @State private var reported = false
    @Environment(\.colorScheme) private var colorScheme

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
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous))
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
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
        let palette = SkiPalette(scheme: colorScheme)
        let s = size.width / CGFloat(tune.width)
        let distance = model.distance
        func screen(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: CGFloat(x) * s, y: CGFloat(tune.lookahead - (y - distance)) * s)
        }
        func isVisible(_ y: Double) -> Bool {
            y > distance - tune.skierFromBottom - 1.5 && y < distance + tune.lookahead + 1.5
        }

        // Snow: a cool gradient, a little darker further down the hill.
        let full = CGRect(origin: .zero, size: size)
        context.fill(
            Path(full),
            with: .linearGradient(Gradient(colors: [palette.snowTop, palette.snowBottom]),
                                  startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))
        )

        // Snow mounds: a soft shade below and a highlight above.
        for bump in model.puzzle.bumps where isVisible(bump.y) {
            let c = screen(bump.x, bump.y)
            let w = CGFloat(bump.size) * s
            softEllipse(&context, center: CGPoint(x: c.x + w * 0.1, y: c.y + w * 0.12),
                        width: w * 1.8, height: w * 0.8, color: palette.snowShade)
            softEllipse(&context, center: CGPoint(x: c.x - w * 0.15, y: c.y - w * 0.1),
                        width: w * 1.1, height: w * 0.45, color: palette.snowHighlight)
        }

        drawFinish(&context, palette: palette, size: size, y: screen(0, model.puzzle.finishY).y, s: s)
        drawTracks(&context, palette: palette, s: s, screen: screen)

        // Soft shadows, cast down and to the right.
        let shadowed = (model.puzzle.obstacles + model.puzzle.decor).filter { isVisible($0.y) }
        for obstacle in shadowed {
            let c = screen(obstacle.x, obstacle.y)
            let r = CGFloat(obstacle.radius) * s
            let isTree = obstacle.kind == .tree
            softEllipse(&context, center: CGPoint(x: c.x + r * (isTree ? 0.45 : 0.3), y: c.y + r * (isTree ? 0.7 : 0.45)),
                        width: r * (isTree ? 2.8 : 2.5), height: r * (isTree ? 1.5 : 1.3), color: palette.shadow)
        }
        for gate in model.puzzle.gates where isVisible(gate.y) {
            for pole in [gate.leftPole, gate.rightPole] {
                let c = screen(pole, gate.y)
                softEllipse(&context, center: CGPoint(x: c.x + 0.12 * s, y: c.y + 0.06 * s),
                            width: 0.4 * s, height: 0.16 * s, color: palette.shadow)
            }
        }
        let skierPoint = screen(model.x, distance)
        softEllipse(&context, center: CGPoint(x: skierPoint.x + 0.12 * s, y: skierPoint.y + 0.16 * s),
                    width: 0.75 * s, height: 0.5 * s, color: palette.shadow)

        // Gates.
        for (index, gate) in model.puzzle.gates.enumerated() where isVisible(gate.y) {
            drawGate(&context, gate: gate, index: index, palette: palette, s: s, screen: screen)
        }

        // Rocks, then trees (trees are taller).
        for obstacle in shadowed where obstacle.kind == .rock {
            drawRock(&context, obstacle, at: screen(obstacle.x, obstacle.y), s: s, palette: palette)
        }
        let hit = model.hitObstacle.map { model.puzzle.obstacles[$0] }
        for obstacle in shadowed where obstacle.kind == .tree {
            drawTree(&context, at: screen(obstacle.x, obstacle.y), r: CGFloat(obstacle.radius) * s, palette: palette)
        }
        if let hit {
            let c = screen(hit.x, hit.y)
            let r = CGFloat(hit.radius + 0.12) * s
            context.stroke(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                           with: .color(Theme.failure), lineWidth: 3)
        }

        drawSpray(&context, at: skierPoint, s: s, palette: palette)
        drawSkier(&context, at: skierPoint, s: s, palette: palette)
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

    private func drawFinish(_ context: inout GraphicsContext, palette: SkiPalette, size: CGSize, y: CGFloat,
                            s: CGFloat) {
        let square = 0.3 * s
        guard y > -square * 2, y < size.height + square * 2 else { return }
        let columns = Int((size.width / square).rounded(.up))
        for row in 0..<2 {
            for column in 0..<columns {
                let rect = CGRect(x: CGFloat(column) * square, y: y - square + CGFloat(row) * square,
                                  width: square, height: square)
                let dark = (row + column).isMultiple(of: 2)
                context.fill(Path(rect), with: .color(dark ? palette.finishDark : palette.finishLight))
            }
        }
    }

    private func drawTracks(_ context: inout GraphicsContext, palette: SkiPalette, s: CGFloat,
                            screen: (Double, Double) -> CGPoint) {
        let points = model.trail + [SkiPoint(x: model.x, y: model.distance)]
        guard points.count > 1 else { return }
        for side in [-0.08, 0.08] {
            var path = Path()
            for (index, point) in points.enumerated() {
                let p = screen(point.x + side, point.y)
                if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            context.stroke(path, with: .color(palette.track),
                           style: StrokeStyle(lineWidth: max(1.5, 0.05 * s), lineCap: .round, lineJoin: .round))
        }
    }

    private func drawGate(_ context: inout GraphicsContext, gate: SkiGate, index: Int, palette: SkiPalette,
                          s: CGFloat, screen: (Double, Double) -> CGPoint) {
        let missed = model.missedGate == index
        let color: Color = missed ? Theme.failure : (index.isMultiple(of: 2) ? Theme.failure : Theme.accent)
        let left = screen(gate.leftPole, gate.y)
        let right = screen(gate.rightPole, gate.y)

        // The gate line in the snow.
        var line = Path()
        line.move(to: left)
        line.addLine(to: right)
        context.stroke(line, with: .color(color.opacity(missed ? 0.9 : 0.3)),
                       style: StrokeStyle(lineWidth: missed ? 3 : 2, lineCap: .round, dash: missed ? [] : [5, 5]))

        for (base, outward) in [(left, CGFloat(-1)), (right, CGFloat(1))] {
            let top = CGPoint(x: base.x, y: base.y - 0.6 * s)
            var pole = Path()
            pole.move(to: base)
            pole.addLine(to: top)
            context.stroke(pole, with: .color(palette.pole), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            var flag = Path()
            flag.move(to: top)
            flag.addLine(to: CGPoint(x: top.x + outward * 0.34 * s, y: top.y + 0.13 * s))
            flag.addLine(to: CGPoint(x: top.x, y: top.y + 0.26 * s))
            flag.closeSubpath()
            context.fill(flag, with: .linearGradient(Gradient(colors: [color, color.deepened()]),
                                                     startPoint: top, endPoint: CGPoint(x: top.x, y: top.y + 0.26 * s)))
            let knob = 0.06 * s
            context.fill(Path(ellipseIn: CGRect(x: base.x - knob, y: base.y - knob * 0.6, width: knob * 2, height: knob * 1.2)),
                         with: .color(palette.pole))
        }
    }

    private func drawRock(_ context: inout GraphicsContext, _ rock: SkiObstacle, at c: CGPoint, s: CGFloat,
                          palette: SkiPalette) {
        let r = CGFloat(rock.radius) * s * 1.05
        func outline(scale: CGFloat, dx: CGFloat, dy: CGFloat) -> Path {
            var path = Path()
            let n = rock.shape.count
            for (i, factor) in rock.shape.enumerated() {
                let a = Double(i) / Double(n) * 2 * .pi - .pi / 2
                let length = r * scale * CGFloat(factor)
                let p = CGPoint(x: c.x + dx + CGFloat(cos(a)) * length, y: c.y + dy + CGFloat(sin(a)) * length * 0.85)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
            return path
        }
        guard !rock.shape.isEmpty else { return }
        context.fill(outline(scale: 1, dx: 0, dy: 0), with: .color(palette.rock))
        context.fill(outline(scale: 0.6, dx: -r * 0.18, dy: -r * 0.2), with: .color(palette.rockLight))
        // A cap of snow on top.
        context.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.45, y: c.y - r * 0.78, width: r * 0.8, height: r * 0.38)),
                     with: .color(palette.treeSnow))
    }

    /// Three stacked triangles on a short trunk, lit from the left, with snow on the tips.
    private func drawTree(_ context: inout GraphicsContext, at c: CGPoint, r: CGFloat, palette: SkiPalette) {
        context.fill(Path(CGRect(x: c.x - r * 0.15, y: c.y + r * 0.5, width: r * 0.3, height: r * 0.5)),
                     with: .color(palette.trunk))
        for layer in 0..<3 {
            let k = CGFloat(layer)
            let half = r * (1.2 - 0.28 * k)
            let baseY = c.y + r * (0.65 - 0.62 * k)
            let apex = CGPoint(x: c.x, y: baseY - r * (1.15 - 0.15 * k))
            var whole = Path()
            whole.move(to: apex)
            whole.addLine(to: CGPoint(x: c.x + half, y: baseY))
            whole.addLine(to: CGPoint(x: c.x - half, y: baseY))
            whole.closeSubpath()
            context.fill(whole, with: .color(palette.treeLight))
            var shade = Path()
            shade.move(to: apex)
            shade.addLine(to: CGPoint(x: c.x + half, y: baseY))
            shade.addLine(to: CGPoint(x: c.x + half * 0.1, y: baseY))
            shade.closeSubpath()
            context.fill(shade, with: .color(palette.treeDark))
            // Snow on the tip of each layer.
            let tipDepth: CGFloat = 0.32
            let tipY = apex.y + (baseY - apex.y) * tipDepth
            var snow = Path()
            snow.move(to: apex)
            snow.addLine(to: CGPoint(x: c.x + half * tipDepth, y: tipY))
            snow.addLine(to: CGPoint(x: c.x, y: tipY - r * 0.06))
            snow.addLine(to: CGPoint(x: c.x - half * tipDepth, y: tipY))
            snow.closeSubpath()
            context.fill(snow, with: .color(palette.treeSnow))
        }
    }

    /// Snow kicked out from the skis' edges while sliding sideways.
    private func drawSpray(_ context: inout GraphicsContext, at c: CGPoint, s: CGFloat, palette: SkiPalette) {
        let intensity = min(1, abs(model.lean) / SkiTuning.maxLateralSpeed)
        guard intensity > 0.12, model.outcome != .won else { return }
        let away: CGFloat = model.lean > 0 ? -1 : 1
        let count = 8
        for i in 0..<count {
            let phase = model.time * 2.6 + Double(i) / Double(count)
            let age = CGFloat(phase - floor(phase))
            let jitter = CGFloat(sin(Double(i) * 12.9898)) * 0.08
            let p = CGPoint(x: c.x + away * (0.16 + age * 0.45) * s,
                            y: c.y + (0.18 + age * 0.4 + jitter) * s)
            let size = (0.05 + 0.05 * (1 - age)) * s * CGFloat(intensity.squareRoot())
            let rect = CGRect(x: p.x - size, y: p.y - size, width: size * 2, height: size * 2)
            let opacity = Double((1 - age)) * intensity
            context.fill(Path(ellipseIn: rect), with: .color(palette.spray.opacity(opacity)))
            context.stroke(Path(ellipseIn: rect), with: .color(palette.snowShade.opacity(opacity)), lineWidth: 0.75)
        }
    }

    /// Top-down skier: skis and poles angled with the direction of travel, jacket and helmet.
    private func drawSkier(_ context: inout GraphicsContext, at c: CGPoint, s: CGFloat, palette: SkiPalette) {
        var k = context
        k.translateBy(x: c.x, y: c.y)
        k.rotate(by: .radians(atan2(model.lean, model.puzzle.speed)))
        let skiWidth = 0.07 * s
        for side: CGFloat in [-1, 1] {
            let ski = CGRect(x: side * 0.09 * s - skiWidth / 2, y: -0.42 * s, width: skiWidth, height: 0.74 * s)
            k.fill(Path(roundedRect: ski, cornerRadius: skiWidth / 2), with: .color(Theme.warning))
            var pole = Path()
            pole.move(to: CGPoint(x: side * 0.17 * s, y: -0.02 * s))
            pole.addLine(to: CGPoint(x: side * 0.27 * s, y: 0.3 * s))
            k.stroke(pole, with: .color(palette.pole), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
        let jacket: Color = model.outcome == .lost ? Theme.failure : Theme.accent
        let torso = CGRect(x: -0.17 * s, y: -0.12 * s, width: 0.34 * s, height: 0.28 * s)
        k.fill(Path(ellipseIn: torso), with: .linearGradient(Gradient(colors: [jacket, jacket.deepened()]),
                                                            startPoint: CGPoint(x: torso.minX, y: torso.minY),
                                                            endPoint: CGPoint(x: torso.maxX, y: torso.maxY)))
        k.stroke(Path(ellipseIn: torso), with: .color(palette.helmet.opacity(0.55)), lineWidth: 1)
        let head = 0.1 * s
        let helmet = CGRect(x: -head, y: -0.1 * s - head, width: head * 2, height: head * 2)
        k.fill(Path(ellipseIn: helmet), with: .color(palette.helmet))
        k.stroke(Path(ellipseIn: helmet), with: .color(palette.pole.opacity(0.5)), lineWidth: 1)
        // Goggles, facing downhill.
        let goggles = CGRect(x: -head * 0.75, y: helmet.minY - head * 0.05, width: head * 1.5, height: head * 0.5)
        k.fill(Path(roundedRect: goggles, cornerRadius: head * 0.25), with: .color(Theme.warning))
    }
}

/// Snow scene colours, tuned separately for light and dark mode.
private struct SkiPalette {
    let snowTop: Color
    let snowBottom: Color
    let snowShade: Color
    let snowHighlight: Color
    let track: Color
    let shadow: Color
    let treeLight: Color
    let treeDark: Color
    let treeSnow: Color
    let trunk: Color
    let rock: Color
    let rockLight: Color
    let pole: Color
    let helmet: Color
    let spray: Color
    let finishDark: Color
    let finishLight: Color

    init(scheme: ColorScheme) {
        if scheme == .dark {
            snowTop = Color(red: 0.15, green: 0.19, blue: 0.27)
            snowBottom = Color(red: 0.27, green: 0.32, blue: 0.41)
            snowShade = Color(red: 0.05, green: 0.07, blue: 0.12).opacity(0.45)
            snowHighlight = Color.white.opacity(0.10)
            track = Color(red: 0.10, green: 0.13, blue: 0.20).opacity(0.75)
            shadow = Color.black.opacity(0.5)
            treeLight = Color(red: 0.26, green: 0.62, blue: 0.42)
            treeDark = Color(red: 0.16, green: 0.45, blue: 0.31)
            treeSnow = Color(red: 0.86, green: 0.90, blue: 0.96)
            trunk = Color(red: 0.45, green: 0.32, blue: 0.22)
            rock = Color(red: 0.46, green: 0.48, blue: 0.54)
            rockLight = Color(red: 0.62, green: 0.64, blue: 0.70)
            pole = Color(red: 0.85, green: 0.87, blue: 0.92)
            helmet = Color(red: 0.92, green: 0.93, blue: 0.96)
            spray = Color(red: 0.88, green: 0.92, blue: 0.98)
            finishDark = Color(red: 0.08, green: 0.09, blue: 0.12)
            finishLight = Color(red: 0.88, green: 0.90, blue: 0.95)
        } else {
            snowTop = Color(red: 0.84, green: 0.90, blue: 0.97)
            snowBottom = Color(red: 0.97, green: 0.98, blue: 1.0)
            snowShade = Color(red: 0.45, green: 0.56, blue: 0.72).opacity(0.28)
            snowHighlight = Color.white.opacity(0.85)
            track = Color(red: 0.62, green: 0.71, blue: 0.84).opacity(0.8)
            shadow = Color(red: 0.20, green: 0.28, blue: 0.42).opacity(0.32)
            treeLight = Color(red: 0.20, green: 0.56, blue: 0.36)
            treeDark = Color(red: 0.11, green: 0.40, blue: 0.27)
            treeSnow = Color.white
            trunk = Color(red: 0.47, green: 0.32, blue: 0.20)
            rock = Color(red: 0.45, green: 0.47, blue: 0.52)
            rockLight = Color(red: 0.60, green: 0.62, blue: 0.67)
            pole = Color(red: 0.25, green: 0.27, blue: 0.32)
            helmet = Color.white
            spray = Color.white
            finishDark = Color(red: 0.12, green: 0.13, blue: 0.16)
            finishLight = Color.white
        }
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
                    .fill(LinearGradient(colors: [Theme.surfaceStrong, Theme.surface], startPoint: .top, endPoint: .bottom))
                    .overlay(Capsule().stroke(Theme.mutedInk.opacity(0.25), lineWidth: 1))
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
                    .fill(Theme.accent.deepGradient)
                    .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 1.5))
                    .overlay(
                        Image(systemName: "figure.skiing.downhill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                    )
                    .shadow(color: .black.opacity(0.22), radius: 5, y: 3)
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
