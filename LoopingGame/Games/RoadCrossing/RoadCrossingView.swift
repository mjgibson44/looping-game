import SwiftUI

struct RoadCrossingView: View {
    let ctx: MiniGameContext
    @State private var model: RoadCrossingModel
    @State private var reported = false

    private static let carColors: [Color] = [Theme.warning, .purple, .teal, .pink, .indigo, .brown]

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
                    .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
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
        let s = size.width / tune.width
        let rows = puzzle.rowCount
        func rowTop(_ row: Double) -> Double { (Double(rows) - 1 - row) * s }

        for (index, lane) in puzzle.lanes.enumerated() {
            let y = rowTop(Double(index))
            let band = CGRect(x: 0, y: y, width: size.width, height: s)
            if lane.isSafe {
                let tint = index == puzzle.goalRow ? Theme.success.opacity(0.25) : Theme.success.opacity(0.12)
                context.fill(Path(band), with: .color(Theme.surface))
                context.fill(Path(band), with: .color(tint))
                continue
            }
            context.fill(Path(band), with: .color(Theme.surfaceStrong))
            // Lane divider.
            if index + 1 < rows, !puzzle.lanes[index + 1].isSafe {
                var divider = Path()
                divider.move(to: CGPoint(x: 0, y: y))
                divider.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(divider, with: .color(Theme.mutedInk.opacity(0.35)),
                               style: StrokeStyle(lineWidth: 1.5, dash: [8, 8]))
            }
            let color = Self.carColors[index % Self.carColors.count]
            for car in lane.cars {
                let x = lane.carX(car, at: model.time)
                for k in -1...0 {
                    let left = x + Double(k) * lane.period
                    guard left < tune.width, left + car.length > 0 else { continue }
                    let rect = CGRect(x: left * s + 1, y: y + s * 0.15, width: car.length * s - 2, height: s * 0.7)
                    context.fill(Path(roundedRect: rect, cornerRadius: s * 0.18), with: .color(color))
                    // Headlights on the leading edge.
                    let lightX = lane.speed > 0 ? rect.maxX - s * 0.12 : rect.minX + s * 0.04
                    for ly in [rect.minY + s * 0.1, rect.maxY - s * 0.18] {
                        context.fill(Path(ellipseIn: CGRect(x: lightX, y: ly, width: s * 0.08, height: s * 0.08)),
                                     with: .color(.white.opacity(0.85)))
                    }
                }
            }
        }

        // Goal flag.
        let flag = context.resolve(Image(systemName: "flag.checkered"))
        context.draw(flag, at: CGPoint(x: size.width - s * 0.5, y: rowTop(Double(puzzle.goalRow)) + s / 2))

        // Player.
        let lift = sin(model.hopProgress * .pi) * (model.isHopping ? 0.18 : 0)
        let diameter = tune.playerWidth * s * (1 + lift)
        let centerY = rowTop(model.visualRow) + s / 2
        let rect = CGRect(x: tune.playerX * s - diameter / 2, y: centerY - diameter / 2, width: diameter, height: diameter)
        let color: Color = model.outcome == .lost ? Theme.failure : Theme.accent
        context.fill(Path(ellipseIn: rect), with: .color(color))
        context.stroke(Path(ellipseIn: rect), with: .color(.white), lineWidth: 2)
    }
}
