import SwiftUI

struct IceColdBeerView: View {
    let ctx: MiniGameContext
    @State private var model: IceColdBeerModel
    @State private var leftStick = 0.0
    @State private var rightStick = 0.0
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = IceColdBeerGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: IceColdBeerModel(puzzle: puzzle))
    }

    /// Width of the wooden cabinet frame drawn round the playfield.
    private static let frameWidth: CGFloat = 9

    var body: some View {
        MiniGameScaffold(headline: "Sink the lit hole") {
            VStack(spacing: 12) {
                GeometryReader { proxy in
                    let aspect = CGFloat(IceColdBeerPuzzle.width / IceColdBeerPuzzle.height)
                    let border = Self.frameWidth
                    let width = min(proxy.size.width - border * 2, (proxy.size.height - border * 2) * aspect)
                    board
                        .frame(width: max(width, 1), height: max(width, 1) / aspect)
                        .padding(border)
                        .background(IceColdBeerCabinet(border: border))
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                HStack(alignment: .center) {
                    VerticalJoystick(value: $leftStick, height: 140, width: 56)
                    Spacer()
                    VerticalJoystick(value: $rightStick, height: 140, width: 56)
                }
                .padding(.horizontal, 8)
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in
            model.step(dt: dt, left: leftStick, right: rightStick)
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private var board: some View {
        Canvas { context, size in draw(in: &context, size: size) }
    }

    private func report(_ outcome: IceColdBeerModel.Outcome) {
        guard !reported else { return }
        switch outcome {
        case .playing: return
        case .won: reported = true; ctx.finish(.success)
        case .lost: reported = true; ctx.finish(.failure)
        }
    }

    // MARK: - Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let sx = size.width / CGFloat(IceColdBeerPuzzle.width)
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: CGFloat(x) * sx, y: size.height - CGFloat(y) * sx)
        }
        func disc(_ c: CGPoint, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }

        let frame = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 6)
        context.clip(to: frame)
        drawPlayfield(&context, size: size, sx: sx)

        // Holes: a bevelled metal grommet round a dark well, shadowed under its top lip.
        let holeR = CGFloat(IceColdBeerPuzzle.holeRadius) * sx
        let rimGradient = Gradient(colors: [Color(white: 0.2), Color(white: 0.55)])
        let wellGradient = Gradient(stops: [
            .init(color: .black, location: 0),
            .init(color: Color(white: 0.04), location: 0.55),
            .init(color: Color(white: 0.3), location: 1),
        ])
        for hole in model.puzzle.holes {
            let c = point(hole.x, hole.y)
            let rim = holeR * 1.16
            context.fill(disc(c, rim), with: .linearGradient(
                rimGradient, startPoint: CGPoint(x: c.x, y: c.y - rim), endPoint: CGPoint(x: c.x, y: c.y + rim)
            ))
            context.fill(disc(c, holeR), with: .linearGradient(
                wellGradient, startPoint: CGPoint(x: c.x, y: c.y - holeR), endPoint: CGPoint(x: c.x, y: c.y + holeR)
            ))
        }

        drawTarget(&context, at: point(model.puzzle.target.x, model.puzzle.target.y), holeR: holeR, disc: disc)
        drawBar(&context, size: size, point: point)
        drawBall(&context, sx: sx, point: point, disc: disc)
    }

    /// Painted cabinet glass: a deep gradient, faint ladder lines, a warm glow in the target band
    /// and a diagonal sheen.
    private func drawPlayfield(_ context: inout GraphicsContext, size: CGSize, sx: CGFloat) {
        let full = Path(CGRect(origin: .zero, size: size))
        context.fill(full, with: .linearGradient(
            Gradient(colors: [Color(red: 0.1, green: 0.25, blue: 0.4), Color(red: 0.04, green: 0.11, blue: 0.22)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)
        ))

        let bandTop = size.height - CGFloat(IceColdBeerPuzzle.targetBand.upperBound + 0.08) * sx
        let bandBottom = size.height - CGFloat(IceColdBeerPuzzle.targetBand.lowerBound - 0.08) * sx
        let bandCenter = CGPoint(x: size.width / 2, y: (bandTop + bandBottom) / 2)
        context.fill(full, with: .radialGradient(
            Gradient(colors: [Theme.warning.opacity(0.16), Theme.warning.opacity(0)]),
            center: bandCenter, startRadius: 0, endRadius: size.width * 0.75
        ))

        var ladder = Path()
        var y = 0.1
        while y < IceColdBeerPuzzle.height {
            let screenY = size.height - CGFloat(y) * sx
            ladder.move(to: CGPoint(x: 10, y: screenY))
            ladder.addLine(to: CGPoint(x: 18, y: screenY))
            ladder.move(to: CGPoint(x: size.width - 18, y: screenY))
            ladder.addLine(to: CGPoint(x: size.width - 10, y: screenY))
            y += 0.1
        }
        context.stroke(ladder, with: .color(Color.white.opacity(0.14)), lineWidth: 1)

        var sheen = Path()
        sheen.move(to: CGPoint(x: size.width * 0.15, y: 0))
        sheen.addLine(to: CGPoint(x: size.width * 0.42, y: 0))
        sheen.addLine(to: CGPoint(x: 0, y: size.height * 0.42))
        sheen.addLine(to: CGPoint(x: 0, y: size.height * 0.16))
        sheen.closeSubpath()
        context.fill(sheen, with: .linearGradient(
            Gradient(colors: [Color.white.opacity(0.07), Color.white.opacity(0)]),
            startPoint: CGPoint(x: size.width * 0.15, y: 0), endPoint: CGPoint(x: size.width * 0.3, y: size.height * 0.3)
        ))

        // Chrome rails the bar ends ride on.
        let railWidth: CGFloat = 4
        let railGradient = Gradient(colors: [Color(white: 0.45), Color(white: 0.92), Color(white: 0.5)])
        for x in [CGFloat(0), size.width - railWidth] {
            context.fill(Path(CGRect(x: x, y: 0, width: railWidth, height: size.height)), with: .linearGradient(
                railGradient, startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x + railWidth, y: 0)
            ))
        }
    }

    /// The lit hole: a pulsing halo, a ring of chasing marquee bulbs, a gold rim and a glowing well.
    private func drawTarget(_ context: inout GraphicsContext, at c: CGPoint, holeR: CGFloat,
                            disc: (CGPoint, CGFloat) -> Path) {
        let time = model.time
        let pulse = CGFloat(0.5 + 0.5 * sin(time * 5))
        let halo = holeR * (2.3 + 0.25 * pulse)
        context.fill(disc(c, halo), with: .radialGradient(
            Gradient(colors: [Color.yellow.opacity(Double(0.35 + 0.2 * pulse)), Theme.warning.opacity(0)]),
            center: c, startRadius: holeR, endRadius: halo
        ))

        let bulbs = 10
        let lit = Int(time * 12) % bulbs
        let ring = holeR * 1.62
        let bulbR = max(1.5, holeR * 0.13)
        for i in 0..<bulbs {
            let a = Double(i) / Double(bulbs) * 2 * .pi - .pi / 2
            let p = CGPoint(x: c.x + CGFloat(cos(a)) * ring, y: c.y + CGFloat(sin(a)) * ring)
            let on = i == lit || i == (lit + bulbs / 2) % bulbs
            context.fill(disc(p, bulbR), with: .color(on ? Color.white : Color.yellow.opacity(0.55)))
        }

        let rim = holeR * 1.18
        context.fill(disc(c, rim), with: .linearGradient(
            Gradient(colors: [Color(red: 1, green: 0.88, blue: 0.45), Color(red: 0.7, green: 0.45, blue: 0.08)]),
            startPoint: CGPoint(x: c.x, y: c.y - rim), endPoint: CGPoint(x: c.x, y: c.y + rim)
        ))
        context.fill(disc(c, holeR), with: .radialGradient(
            Gradient(colors: [Color(red: 1, green: 0.98, blue: 0.8), Color.yellow, Theme.warning]),
            center: CGPoint(x: c.x, y: c.y + holeR * 0.2), startRadius: 0, endRadius: holeR
        ))
        // Shadow under the top lip, so it still reads as a hole.
        context.fill(disc(c, holeR), with: .linearGradient(
            Gradient(colors: [Color(red: 0.55, green: 0.25, blue: 0).opacity(0.55), Color.clear]),
            startPoint: CGPoint(x: c.x, y: c.y - holeR), endPoint: CGPoint(x: c.x, y: c.y - holeR * 0.2)
        ))
    }

    /// A brushed-steel bar with a soft shadow, and a slider block on each rail.
    private func drawBar(_ context: inout GraphicsContext, size: CGSize, point: (Double, Double) -> CGPoint) {
        let a = point(0, model.leftY)
        let b = point(IceColdBeerPuzzle.width, model.rightY)
        let barWidth: CGFloat = 6

        var bar = Path()
        bar.move(to: a)
        bar.addLine(to: b)
        var shadow = context
        shadow.translateBy(x: 1.5, y: 3)
        shadow.stroke(bar, with: .color(Color.black.opacity(0.35)), style: StrokeStyle(lineWidth: barWidth, lineCap: .round))

        let dx = b.x - a.x
        let dy = b.y - a.y
        let length = max(CGFloat(hypot(Double(dx), Double(dy))), 1)
        let normal = CGPoint(x: -dy / length, y: dx / length)
        let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        let half = barWidth / 2
        context.stroke(bar, with: .linearGradient(
            Gradient(colors: [Color(white: 0.4), Color(white: 0.97), Color(white: 0.66), Color(white: 0.32)]),
            startPoint: CGPoint(x: mid.x - normal.x * half, y: mid.y - normal.y * half),
            endPoint: CGPoint(x: mid.x + normal.x * half, y: mid.y + normal.y * half)
        ), style: StrokeStyle(lineWidth: barWidth, lineCap: .round))

        let blockWidth: CGFloat = 11
        let blockHeight: CGFloat = 18
        let blockGradient = Gradient(colors: [Color(white: 0.75), Color(white: 0.35)])
        for (x, y) in [(CGFloat(0), a.y), (size.width - blockWidth, b.y)] {
            let rect = CGRect(x: x, y: y - blockHeight / 2, width: blockWidth, height: blockHeight)
            let block = Path(roundedRect: rect, cornerRadius: 3)
            context.fill(block, with: .linearGradient(
                blockGradient, startPoint: CGPoint(x: rect.minX, y: rect.minY), endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
            ))
            context.stroke(block, with: .color(Color.black.opacity(0.5)), lineWidth: 1)
            var grip = Path()
            for k in 0..<3 {
                let gy = rect.minY + 5 + CGFloat(k) * 4
                grip.move(to: CGPoint(x: rect.minX + 3, y: gy))
                grip.addLine(to: CGPoint(x: rect.maxX - 3, y: gy))
            }
            context.stroke(grip, with: .color(Color.black.opacity(0.3)), lineWidth: 1)
        }
    }

    /// A chrome ball: a shadow on the glass, a lit-from-above gradient, a reflected band and a glint.
    private func drawBall(_ context: inout GraphicsContext, sx: CGFloat, point: (Double, Double) -> CGPoint,
                          disc: (CGPoint, CGFloat) -> Path) {
        var ballPoint = model.ball
        var ballScale = 1.0
        var ballOpacity = 1.0
        if model.outcome == .won {
            ballPoint = model.puzzle.target
            ballScale = 0.7
        } else if case .hole(let index) = model.loss {
            ballPoint = model.puzzle.holes[index]
            ballScale = 0.7
            ballOpacity = 0.5
        }
        let c = point(ballPoint.x, ballPoint.y)
        let r = CGFloat(IceColdBeerPuzzle.ballRadius * ballScale) * sx

        var layer = context
        layer.opacity = ballOpacity
        if model.outcome == .playing {
            let shadow = CGRect(x: c.x - r * 0.75, y: c.y + r * 0.45, width: r * 1.9, height: r * 0.9)
            layer.fill(Path(ellipseIn: shadow), with: .radialGradient(
                Gradient(colors: [Color.black.opacity(0.45), Color.black.opacity(0)]),
                center: CGPoint(x: shadow.midX, y: shadow.midY), startRadius: 0, endRadius: r
            ))
        }
        layer.fill(disc(c, r), with: .radialGradient(
            Gradient(colors: [Color.white, Color(white: 0.82), Color(white: 0.45), Color(white: 0.18)]),
            center: CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.4), startRadius: 0, endRadius: r * 1.5
        ))
        // Reflection of the bright playfield below the ball.
        layer.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.6, y: c.y + r * 0.42, width: r * 1.2, height: r * 0.35)),
                   with: .color(Color(red: 0.7, green: 0.85, blue: 1).opacity(0.35)))
        let glint = r * 0.28
        layer.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.45 - glint / 2, y: c.y - r * 0.5 - glint / 2,
                                          width: glint, height: glint)),
                   with: .color(Color.white))
        layer.stroke(disc(c, r), with: .color(Color.black.opacity(0.3)), lineWidth: 0.75)
    }
}

/// The wooden cabinet round the playfield, with a chrome trim. Static, so it draws once.
private struct IceColdBeerCabinet: View {
    let border: CGFloat

    var body: some View {
        let outer = RoundedRectangle(cornerRadius: 6 + border, style: .continuous)
        let inner = RoundedRectangle(cornerRadius: 7, style: .continuous)
        ZStack {
            outer.fill(
                LinearGradient(
                    colors: [Color(red: 0.6, green: 0.36, blue: 0.2), Color(red: 0.36, green: 0.19, blue: 0.1)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            )
            Canvas { context, size in
                // Wood grain: gently wavy lines from a fixed pattern.
                var grain = Path()
                var y: CGFloat = 3
                var row = 0
                while y < size.height {
                    let phase = Double(row) * 1.9
                    grain.move(to: CGPoint(x: 0, y: y))
                    var x: CGFloat = 0
                    while x < size.width {
                        x += 12
                        let wave = CGFloat(sin(Double(x) * 0.045 + phase)) * 1.6
                        grain.addLine(to: CGPoint(x: x, y: y + wave))
                    }
                    y += 5 + CGFloat((row * 7) % 4)
                    row += 1
                }
                context.stroke(grain, with: .color(Color.black.opacity(0.12)), lineWidth: 1)
            }
            .clipShape(outer)
            outer.strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
            inner
                .strokeBorder(
                    LinearGradient(colors: [Color(white: 0.95), Color(white: 0.45)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 2
                )
                .padding(border - 2)
        }
        .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
    }
}
