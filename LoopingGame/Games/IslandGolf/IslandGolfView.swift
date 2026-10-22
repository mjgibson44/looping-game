import SwiftUI

struct IslandGolfView: View {
    let ctx: MiniGameContext
    @State private var model: IslandGolfModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        if ctx.rules.infinite {
            _model = State(initialValue: IslandGolfModel(infiniteSeed: ctx.seed))
        } else {
            var rng = ctx.makeRNG()
            let puzzle = IslandGolfGenerator.make(difficulty: ctx.difficulty, rng: &rng)
            _model = State(initialValue: IslandGolfModel(puzzle: puzzle))
        }
    }

    /// The bullseye and hole-in-one bonuses are offered.
    private var bonuses: Bool { ctx.rules.bonuses }

    var body: some View {
        MiniGameScaffold(headline: "Hit the green") {
            VStack(spacing: 12) {
                info
                Canvas { context, size in draw(in: &context, size: size) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                IslandGolfMeter(model: model)
                    .frame(height: 40)
                controls
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.phase) { _, phase in
            guard phase == .done else { return }
            if model.shot?.landsOnGreen != true { Haptics.thud() }
            // The ball has stopped: a hole in one or the bullseye earns its bonus now.
            if bonuses, let bonus = model.bonusSeconds { ctx.bonus(bonus) }
        }
        .onChange(of: model.points) { _, points in
            if ctx.rules.infinite { ctx.progress(points) }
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
        if ctx.rules.scored { ctx.score(outcome == .won ? model.quality : 0) }
        ctx.finish(outcome == .won ? .success : .failure)
    }

    // MARK: Drawing

    private static let water = Color.cyan.opacity(0.35)
    /// Brighter in dark mode so the bank reads against the dark water as well as it does in light.
    private static let sand = Color(uiColor: UIColor { traits in
        UIColor.systemYellow.withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.6 : 0.35)
    })
    private static let rough = Theme.success.opacity(0.5)
    /// Ripple marks, as fractions of the canvas, fixed so they don't shift between rounds.
    private static let ripplePositions: [(CGFloat, CGFloat)] = [
        (0.12, 0.10), (0.78, 0.07), (0.30, 0.24), (0.88, 0.30), (0.08, 0.42), (0.62, 0.47),
        (0.86, 0.60), (0.20, 0.64), (0.48, 0.74), (0.90, 0.84), (0.10, 0.88), (0.70, 0.93),
    ]

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let puzzle = model.puzzle
        // Frame the hole: a little behind the tee up to a little past the back of the green.
        let bottom = -12.0
        let top = puzzle.greenCenter.y + puzzle.greenRadius * 1.25 + 8
        let scale = size.height / CGFloat(top - bottom)
        let centerX = puzzle.greenCenter.x / 2
        func point(_ p: IslandGolfPuzzle.Point) -> CGPoint {
            CGPoint(x: size.width / 2 + CGFloat(p.x - centerX) * scale, y: size.height - CGFloat(p.y - bottom) * scale)
        }
        func disc(_ c: CGPoint, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }
        let line: CGFloat = 1.5

        // Play area, filled with water, with a few flat ripples scattered across it.
        let field = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: Theme.cornerRadius)
        context.clip(to: field)
        context.fill(field, with: .color(Theme.surface))
        context.fill(field, with: .color(Self.water))
        var ripples = Path()
        for (fx, fy) in Self.ripplePositions {
            let c = CGPoint(x: fx * size.width, y: fy * size.height)
            ripples.move(to: CGPoint(x: c.x - 9, y: c.y))
            ripples.addQuadCurve(to: CGPoint(x: c.x, y: c.y), control: CGPoint(x: c.x - 4.5, y: c.y - 4))
            ripples.addQuadCurve(to: CGPoint(x: c.x + 9, y: c.y), control: CGPoint(x: c.x + 4.5, y: c.y - 4))
        }
        context.stroke(ripples, with: .color(.white.opacity(0.5)), style: StrokeStyle(lineWidth: line, lineCap: .round))

        // Tee: a small grassy island with the tee box on it.
        let tee = point(.init(x: 0, y: 0))
        let island = CGRect(x: tee.x - 11 * scale, y: tee.y - 6 * scale, width: 22 * scale, height: 12 * scale)
        context.fill(Path(ellipseIn: island), with: .color(Self.sand))
        context.fill(Path(ellipseIn: island.insetBy(dx: 1.2 * scale, dy: 1.2 * scale)), with: .color(Self.rough))
        let teeRect = CGRect(x: tee.x - 4 * scale, y: tee.y - 2.5 * scale, width: 8 * scale, height: 5 * scale)
        context.fill(Path(roundedRect: teeRect, cornerRadius: 1.5 * scale), with: .color(Theme.success))

        // The island green: exactly the outline the model lands on.
        var green = Path()
        let samples = 72
        for i in 0..<samples {
            let angle = Double(i) / Double(samples) * 2 * Double.pi
            let r = puzzle.greenRadius(at: angle)
            let p = point(.init(x: puzzle.greenCenter.x + cos(angle) * r, y: puzzle.greenCenter.y + sin(angle) * r))
            if i == 0 { green.move(to: p) } else { green.addLine(to: p) }
        }
        green.closeSubpath()
        // A sandy bank just outside the green's edge, so it reads as an island.
        context.stroke(green, with: .color(Self.sand), lineWidth: 5)
        context.fill(green, with: .color(Theme.success))

        // The bonus bullseye around the pin, under the flag: bonus-colour rings split and edged
        // with white, so the orange never sits straight on the green.
        if bonuses {
            let bullseye = point(puzzle.pin)
            let ringRadius = CGFloat(puzzle.bullseyeRadius) * scale
            context.fill(disc(bullseye, ringRadius + 1.5), with: .color(.white))
            context.fill(disc(bullseye, ringRadius), with: .color(Theme.warning))
            context.fill(disc(bullseye, ringRadius * 0.64), with: .color(.white))
            context.fill(disc(bullseye, ringRadius * 0.3), with: .color(Theme.warning))
        }

        // Pin: the cup and a flag.
        let cup = point(puzzle.pin)
        let poleTop = CGPoint(x: cup.x, y: cup.y - 22)
        context.fill(disc(cup, 2.5), with: .color(Theme.ink))
        var pole = Path()
        pole.move(to: cup)
        pole.addLine(to: poleTop)
        context.stroke(pole, with: .color(Theme.ink), lineWidth: line)
        var flag = Path()
        flag.move(to: poleTop)
        flag.addLine(to: CGPoint(x: cup.x + 11, y: cup.y - 18))
        flag.addLine(to: CGPoint(x: cup.x, y: cup.y - 14))
        flag.closeSubpath()
        context.fill(flag, with: .color(Theme.ink))

        // Aim line out to the pin's distance while lining up.
        if [.aiming, .backswing, .downswing].contains(model.phase) {
            let a = model.aim * Double.pi / 180
            let reach = puzzle.pinDistance
            let end = point(.init(x: sin(a) * reach, y: cos(a) * reach))
            var aimLine = Path()
            aimLine.move(to: tee)
            aimLine.addLine(to: end)
            context.stroke(aimLine, with: .color(Theme.mutedInk), style: StrokeStyle(lineWidth: line, dash: [5, 6]))
            context.stroke(disc(end, 7), with: .color(Theme.mutedInk), lineWidth: line)
        }

        // Ball: lifted by its height and a little larger the higher it flies, with a flat mark
        // under it so the flight reads. A splash is one ring spreading on the water.
        let ball = model.ball
        let ground = point(ball.position)
        let splashed = model.phase == .done && model.shot?.restsOnGreen != true
        let holed = model.phase == .done && model.shot?.holed == true
        if holed {
            // In the cup: nothing left to draw.
        } else if splashed {
            let progress = CGFloat(min(model.phaseTime / IslandGolfModel.resultPause, 1))
            let r = 6 + 14 * progress
            context.stroke(Path(ellipseIn: CGRect(x: ground.x - r, y: ground.y - r * 0.6, width: r * 2, height: r * 1.2)),
                           with: .color(Color.white.opacity(Double(1 - progress))), lineWidth: line * 1.5)
        } else {
            let lift = CGFloat(ball.height) * scale * 0.7
            if lift > 1 {
                context.fill(Path(ellipseIn: CGRect(x: ground.x - 4, y: ground.y - 2.5, width: 8, height: 5)),
                             with: .color(Theme.mutedInk.opacity(0.35)))
            }
            let ballRadius = CGFloat(4 + 2.5 * (ball.height / 26))
            context.fill(disc(CGPoint(x: ground.x, y: ground.y - lift), ballRadius), with: .color(Theme.accent))
        }

        if model.phase == .done, let shot = model.shot {
            var word = shot.holed ? "Hole in one!" : bonuses && shot.bullseye ? "Bullseye!" : shot.restsOnGreen ? "On the green!"
                : shot.whiff ? "Mishit" : shot.landsOnGreen ? "Rolled off" : "Splash!"
            if model.infinite, shot.restsOnGreen { word += " +\(model.lastPoints)" }
            let color = shot.restsOnGreen ? Theme.success : Theme.failure
            let text = Text(word).font(.system(size: 28, weight: .heavy, design: .rounded)).foregroundStyle(color)
            context.draw(text, at: CGPoint(x: size.width / 2, y: size.height * 0.62))
        }
    }
}

/// retro-golf's power meter, flattened: the marker slides along a track, the line is the sweet
/// spot and the flag marks the power that reaches the pin in calm air.
private struct IslandGolfMeter: View {
    let model: IslandGolfModel

    var body: some View {
        Canvas { context, size in
            let trackHeight: CGFloat = 16
            let track = CGRect(x: 0, y: 10, width: size.width, height: trackHeight)
            func x(_ fraction: Double) -> CGFloat { fraction * size.width }

            context.fill(Path(roundedRect: track, cornerRadius: 5), with: .color(Theme.surfaceStrong))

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
                context.fill(Path(fill), with: .color(Theme.accent.opacity(0.35)))
            }

            // Pin flag, drawn like the one on the green.
            let pinX = x(model.pinMarker)
            var pole = Path()
            pole.move(to: CGPoint(x: pinX, y: track.maxY))
            pole.addLine(to: CGPoint(x: pinX, y: 0))
            context.stroke(pole, with: .color(Theme.ink), lineWidth: 1.5)
            var flag = Path()
            flag.move(to: CGPoint(x: pinX, y: 0))
            flag.addLine(to: CGPoint(x: pinX + 9, y: 3.5))
            flag.addLine(to: CGPoint(x: pinX, y: 7))
            flag.closeSubpath()
            context.fill(flag, with: .color(Theme.ink))

            // Sweet spot.
            context.fill(Path(CGRect(x: x(sweet) - 1, y: track.minY - 3, width: 2, height: track.height + 6)),
                         with: .color(Theme.success))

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
            context.fill(marker, with: .color(Theme.accent))
        }
    }
}
