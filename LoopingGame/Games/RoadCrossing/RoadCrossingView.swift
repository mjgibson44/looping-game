import SwiftUI

struct RoadCrossingView: View {
    #if DEBUG
    private static let autoplay = ProcessInfo.processInfo.arguments.contains("-autoplay")
    #endif

    let ctx: MiniGameContext
    @State private var model: RoadCrossingModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = RoadCrossingGenerator.generate(difficulty: ctx.difficulty, rng: &rng, bonuses: ctx.rules.bonuses)
        _model = State(initialValue: RoadCrossingModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Get across") {
            VStack(spacing: 14) {
                VStack(spacing: 10) {
                    progressBar
                    Canvas { context, size in draw(in: &context, size: size) }
                        // Out to the screen's sides, as tall as the space allows.
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .miniGameEdgeToEdge()
                }
                .miniGamePlayArea()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Step left, hop forward, step right, all the same width. There's no going back.
                HStack(spacing: 10) {
                    moveButton(.left, label: "Left", symbol: "arrow.left")
                    moveButton(.forward, label: "Hop", symbol: "arrow.up")
                    moveButton(.right, label: "Right", symbol: "arrow.right")
                }
                .frame(height: PressButton.controlRowHeight)
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in
            model.step(dt: dt)
            #if DEBUG
            // `-autoplay` hops like the test bot, for recording the App Store preview.
            if Self.autoplay, model.outcome == .playing,
               RoadCrossingBot.shouldHop(model, reaction: RoadCrossingTuning.botReaction) {
                model.move(.forward)
            }
            #endif
        }
        .onChange(of: model.bonusCollected) { _, collected in
            if collected { ctx.bonus(RoadCrossingTuning.bonusSeconds) }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private func moveButton(_ move: RoadCrossingMove, label: String, symbol: String) -> some View {
        PressButton(
            title: label,
            systemImage: symbol,
            isEnabled: model.outcome == .playing,
            fillsHeight: true,
            iconOnly: true,
            onPress: { model.move(move) }
        )
        .accessibilityLabel(label)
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

    /// How far across the road you are.
    private var progressBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceStrong)
                Capsule()
                    .fill(model.outcome == .won ? Theme.success : Theme.accent)
                    .frame(width: max(proxy.size.height,
                                      proxy.size.width * CGFloat(model.visualRow / Double(model.puzzle.goalRow))))
            }
        }
        .frame(height: 6)
        .accessibilityElement()
        .accessibilityLabel("Row \(model.row) of \(model.puzzle.goalRow)")
    }

    // MARK: Drawing

    // The road spans the full width; as many rows show as fit the height. Longer roads scroll,
    // keeping the player near the middle, and shorter ones sit in the middle of the space.

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let tune = RoadCrossingTuning.self
        let puzzle = model.puzzle
        let s = size.width / CGFloat(tune.width)
        let rows = puzzle.rowCount
        let line = max(1.5, s * 0.04)
        // The lowest row on screen follows the player (smoothly, mid-hop), stopping at either end.
        let shown = min(Double(rows), Double(size.height / s))
        let bottom = min(max(model.visualRow - (shown - 1) / 2, 0), Double(rows) - shown)
        let margin = (size.height - CGFloat(shown) * s) / 2
        func rowTop(_ row: Double) -> CGFloat { size.height - margin - CGFloat(row - bottom + 1) * s }

        // No ground drawn: every row is the paper. A solid line marks each edge of a road, where a
        // safe row meets a traffic lane (the flag marks the goal).
        var edges = Path()
        for index in 0..<(rows - 1) where puzzle.lanes[index].isSafe != puzzle.lanes[index + 1].isSafe {
            let y = rowTop(Double(index))
            edges.move(to: CGPoint(x: 0, y: y))
            edges.addLine(to: CGPoint(x: size.width, y: y))
        }
        context.stroke(edges, with: .color(Theme.mutedInk.opacity(0.6)), lineWidth: line)

        // Dashed line between neighbouring traffic lanes.
        var dashes = Path()
        for index in 0..<(rows - 1) where !puzzle.lanes[index].isSafe && !puzzle.lanes[index + 1].isSafe {
            let y = rowTop(Double(index))
            dashes.move(to: CGPoint(x: 0, y: y))
            dashes.addLine(to: CGPoint(x: size.width, y: y))
        }
        context.stroke(dashes, with: .color(Theme.mutedInk.opacity(0.4)),
                       style: StrokeStyle(lineWidth: line, dash: [s * 0.3, s * 0.25]))

        // Traffic: one rounded rect per car, with a small marker on its front. Same rect as the hitbox basis.
        var cars = Path()
        var fronts = Path()
        for (index, lane) in puzzle.lanes.enumerated() where !lane.isSafe {
            let y = rowTop(Double(index))
            for car in lane.cars {
                let x = lane.carX(car, at: model.time)
                for k in -1...0 {
                    let left = x + Double(k) * lane.period
                    guard left < tune.width, left + car.length > 0 else { continue }
                    let rect = CGRect(x: CGFloat(left) * s + 1, y: y + s * 0.15,
                                      width: CGFloat(car.length) * s - 2, height: s * 0.7)
                    cars.addPath(Path(roundedRect: rect, cornerRadius: s * 0.18))
                    let markerX = lane.speed > 0 ? rect.maxX - s * 0.22 : rect.minX + s * 0.12
                    fronts.addPath(Path(roundedRect: CGRect(x: markerX, y: rect.minY + s * 0.16,
                                                            width: s * 0.1, height: rect.height - s * 0.32),
                                        cornerRadius: s * 0.05))
                }
            }
        }
        context.fill(cars, with: .color(Theme.ink))
        context.fill(fronts, with: .color(Theme.background.opacity(0.5)))

        // Bonus diamond riding with the traffic, until it's picked up.
        if let row = puzzle.bonusRow, !model.bonusCollected, let bonus = puzzle.lanes[row].bonus {
            let lane = puzzle.lanes[row]
            let x = lane.carX(bonus, at: model.time)
            let half = CGFloat(bonus.length) / 2 * s
            for k in -1...0 {
                let centreX = CGFloat(x + Double(k) * lane.period + bonus.length / 2) * s
                guard centreX > -half, centreX < size.width + half else { continue }
                let c = CGPoint(x: centreX, y: rowTop(Double(row)) + s / 2)
                let r = s * 0.4
                var diamond = Path()
                diamond.move(to: CGPoint(x: c.x, y: c.y - r))
                diamond.addLine(to: CGPoint(x: c.x + half, y: c.y))
                diamond.addLine(to: CGPoint(x: c.x, y: c.y + r))
                diamond.addLine(to: CGPoint(x: c.x - half, y: c.y))
                diamond.closeSubpath()
                context.fill(diamond, with: .color(Theme.warning))
                context.draw(Text("+\(Int(RoadCrossingTuning.bonusSeconds))")
                                .font(.system(size: s * 0.26, weight: .heavy, design: .rounded))
                                .foregroundStyle(Theme.background), at: c)
            }
        }

        // Goal flag.
        var flag = context.resolve(Image(systemName: "flag.fill"))
        flag.shading = .color(Theme.success)
        context.draw(flag, at: CGPoint(x: size.width - s * 0.5, y: rowTop(Double(puzzle.goalRow)) + s / 2))

        // Player: a circle that swells slightly mid-hop.
        let lift = model.isMoving ? CGFloat(sin(model.hopProgress * .pi)) : 0
        let diameter = CGFloat(tune.playerWidth) * s * (1 + lift * 0.18)
        let center = CGPoint(x: CGFloat(model.visualX) * s, y: rowTop(model.visualRow) + s / 2)
        let player = CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
        context.fill(Path(ellipseIn: player), with: .color(model.outcome == .lost ? Theme.failure : Theme.accent))
    }
}
