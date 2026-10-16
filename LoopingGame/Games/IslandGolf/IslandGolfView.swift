import SwiftUI

struct IslandGolfView: View {
    let ctx: MiniGameContext
    @State private var model: IslandGolfModel
    @State private var reported = false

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
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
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
        let scale = size.height / (top - bottom)
        let centerX = puzzle.greenCenter.x / 2
        func point(_ p: IslandGolfPuzzle.Point) -> CGPoint {
            CGPoint(x: size.width / 2 + (p.x - centerX) * scale, y: size.height - (p.y - bottom) * scale)
        }

        // Water, with a few faint ripples.
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.accent.opacity(0.28)))
        for row in 0..<8 {
            let y = size.height * (Double(row) + 0.5) / 8
            var ripple = Path()
            let x0 = (row % 2 == 0 ? 0.15 : 0.55) * size.width
            ripple.move(to: CGPoint(x: x0, y: y))
            ripple.addQuadCurve(to: CGPoint(x: x0 + 24, y: y), control: CGPoint(x: x0 + 12, y: y - 5))
            context.stroke(ripple, with: .color(.white.opacity(0.35)), lineWidth: 1.5)
        }

        // Tee box.
        let tee = point(.init(x: 0, y: 0))
        let teeRect = CGRect(x: tee.x - 5 * scale, y: tee.y - 3 * scale, width: 10 * scale, height: 6 * scale)
        context.fill(Path(roundedRect: teeRect, cornerRadius: 2 * scale), with: .color(Theme.success.opacity(0.6)))

        // The island green, with a darker fringe.
        var green = Path()
        let samples = 72
        for i in 0..<samples {
            let angle = Double(i) / Double(samples) * 2 * Double.pi
            let r = puzzle.greenRadius(at: angle)
            let p = point(.init(x: puzzle.greenCenter.x + cos(angle) * r, y: puzzle.greenCenter.y + sin(angle) * r))
            if i == 0 { green.move(to: p) } else { green.addLine(to: p) }
        }
        green.closeSubpath()
        context.stroke(green, with: .color(Theme.success.opacity(0.7)), lineWidth: 6)
        context.fill(green, with: .color(Theme.success))

        // Pin: the cup, a pole and a flag.
        let cup = point(puzzle.pin)
        context.fill(Path(ellipseIn: CGRect(x: cup.x - 3, y: cup.y - 2, width: 6, height: 4)), with: .color(.black.opacity(0.6)))
        var pole = Path()
        pole.move(to: cup)
        pole.addLine(to: CGPoint(x: cup.x, y: cup.y - 22))
        context.stroke(pole, with: .color(Theme.ink), lineWidth: 1.5)
        var flag = Path()
        flag.move(to: CGPoint(x: cup.x, y: cup.y - 22))
        flag.addLine(to: CGPoint(x: cup.x + 11, y: cup.y - 18))
        flag.addLine(to: CGPoint(x: cup.x, y: cup.y - 14))
        flag.closeSubpath()
        context.fill(flag, with: .color(Theme.failure))

        // Aim line out to the pin's distance while lining up.
        if [.aiming, .backswing, .downswing].contains(model.phase) {
            let a = model.aim * Double.pi / 180
            let reach = puzzle.pinDistance
            let end = point(.init(x: sin(a) * reach, y: cos(a) * reach))
            var line = Path()
            line.move(to: tee)
            line.addLine(to: end)
            context.stroke(line, with: .color(.white.opacity(0.85)), style: StrokeStyle(lineWidth: 2, dash: [5, 6]))
            context.stroke(Path(ellipseIn: CGRect(x: end.x - 7, y: end.y - 7, width: 14, height: 14)),
                           with: .color(.white), lineWidth: 2)
        }

        // Ball and shadow.
        let ball = model.ball
        let ground = point(ball.position)
        let lift = ball.height * scale * 0.7
        let ballRadius = 4 + 2.5 * (ball.height / 26)
        let splashed = model.phase == .done && model.shot?.landsOnGreen != true
        if splashed {
            let progress = min(model.phaseTime / IslandGolfModel.resultPause, 1)
            for k in 0..<2 {
                let r = (6 + 14 * progress) * (1 - 0.35 * Double(k))
                context.stroke(Path(ellipseIn: CGRect(x: ground.x - r, y: ground.y - r * 0.6, width: r * 2, height: r * 1.2)),
                               with: .color(.white.opacity(1 - progress)), lineWidth: 2)
            }
        } else {
            context.fill(Path(ellipseIn: CGRect(x: ground.x - 4, y: ground.y - 2.5, width: 8, height: 5)),
                         with: .color(.black.opacity(0.25)))
            let c = CGPoint(x: ground.x, y: ground.y - lift)
            let shape = Path(ellipseIn: CGRect(x: c.x - ballRadius, y: c.y - ballRadius, width: ballRadius * 2, height: ballRadius * 2))
            context.fill(shape, with: .color(.white))
            context.stroke(shape, with: .color(.black.opacity(0.3)), lineWidth: 1)
        }

        if model.phase == .done, let shot = model.shot {
            let word = shot.restsOnGreen ? "On the green!" : shot.whiff ? "Mishit" : shot.landsOnGreen ? "Rolled off" : "Splash!"
            let color = shot.restsOnGreen ? Theme.success : Theme.failure
            let text = Text(word).font(.system(size: 28, weight: .heavy, design: .rounded)).foregroundStyle(color)
            context.draw(text, at: CGPoint(x: size.width / 2, y: size.height * 0.62))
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

            context.fill(Path(roundedRect: track, cornerRadius: 5), with: .color(Theme.surface))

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
                context.fill(Path(fill), with: .color(Theme.accent.opacity(0.45)))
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
