import SwiftUI

struct MapPinView: View {
    let ctx: MiniGameContext
    @State private var model: MapPinModel
    @State private var reported = false

    /// A bullseye's bonus, in seconds.
    private static let bullseyeSeconds: TimeInterval = 2

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: MapPinModel(puzzle: MapPinGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var puzzle: MapPinPuzzle { model.puzzle }

    private var headline: String {
        switch model.phase {
        case .placing: return "Find \(puzzle.place.label)"
        case .revealing:
            if model.isHit { return model.isBullseye ? "Spot on!" : "Close enough" }
            return "Too far"
        }
    }

    var body: some View {
        MiniGameScaffold(headline: headline) {
            VStack(spacing: 12) {
                VStack(spacing: 8) {
                    map
                        .aspectRatio(puzzle.continent.aspect, contentMode: .fit)
                        .miniGamePlayArea()
                    caption
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
                PressButton(
                    title: "Drop pin",
                    systemImage: "mappin",
                    isEnabled: model.phase == .placing && model.pin != nil,
                    fillsHeight: true,
                    onPress: { model.confirm() }
                )
            }
        }
        .gameLoop(running: model.phase == .revealing && model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.phase) { _, phase in
            guard phase == .revealing else { return }
            if model.isHit, model.isBullseye, ctx.rules.bonuses { ctx.bonus(Self.bullseyeSeconds) }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// The distance to land within, then how far off the pin was.
    private var caption: some View {
        HStack(spacing: 6) {
            switch model.phase {
            case .placing:
                Text("Within \(Self.km(puzzle.toleranceKm))")
                    .foregroundStyle(Theme.mutedInk)
            case .revealing:
                let km = model.distanceKm ?? 0
                Text(km == 0 ? "Inside \(puzzle.place.name)" : "\(Self.km(km)) away")
                    .foregroundStyle(model.isHit ? Theme.ink : Theme.failure)
                if model.isBullseye, ctx.rules.bonuses {
                    Text("+\(Int(Self.bullseyeSeconds))")
                        .foregroundStyle(Theme.warning)
                }
            }
        }
        .font(.system(.headline, design: .rounded).weight(.bold).monospacedDigit())
    }

    /// "480 km" or "1,250 km".
    private static func km(_ km: Double) -> String {
        let rounded = km < 100 ? Int((km).rounded()) : Int((km / 10).rounded() * 10)
        return "\(rounded.formatted(.number)) km"
    }

    private var map: some View {
        GeometryReader { proxy in
            let size = proxy.size
            Canvas { context, size in draw(in: &context, size: size) }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard size.width > 0, size.height > 0 else { return }
                            let isFirst = model.pin == nil
                            model.place(at: CGPoint(x: value.location.x / size.width, y: value.location.y / size.height))
                            if isFirst, model.pin != nil { Haptics.tap() }
                        }
                )
        }
        .accessibilityElement()
        .accessibilityLabel("Map of \(puzzle.continent.name)")
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let continent = puzzle.continent
        func at(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * size.width, y: p.y * size.height) }
        func path(_ rings: [[CGPoint]]) -> Path {
            var path = Path()
            for ring in rings where ring.count > 2 {
                path.addLines(ring.map { at($0) })
                path.closeSubpath()
            }
            return path
        }
        let line = max(1.5, size.width * 0.004)

        context.fill(path(continent.land), with: .color(Theme.surfaceStrong))

        let revealing = model.phase == .revealing
        if revealing {
            let place = puzzle.place
            if place.isRegion {
                let outline = path(place.outline)
                context.fill(outline, with: .color(Theme.success.opacity(0.3)))
                context.stroke(outline, with: .color(Theme.success), lineWidth: line)
            }
            if let pin = model.pin, let nearest = model.nearest, (model.distanceKm ?? 0) > 0 {
                var link = Path()
                link.move(to: at(pin))
                link.addLine(to: at(nearest))
                context.stroke(link, with: .color(Theme.mutedInk), style: StrokeStyle(lineWidth: line, dash: [4, 4]))
            }
            if !place.isRegion {
                let r = max(5, size.width * 0.016)
                let c = at(place.point)
                context.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                             with: .color(Theme.success))
            }
        }

        guard let pin = model.pin else { return }
        // How far the pin reaches: anything inside the ring wins.
        var ring = Path()
        ring.addLines(continent.circle(around: pin, radiusKm: puzzle.toleranceKm).map { at($0) })
        ring.closeSubpath()
        let ringColor = revealing && !model.isHit ? Theme.failure : Theme.accent
        context.fill(ring, with: .color(ringColor.opacity(0.12)))
        context.stroke(ring, with: .color(ringColor.opacity(0.8)), style: StrokeStyle(lineWidth: line, dash: [5, 4]))

        let r = max(7, size.width * 0.022)
        let c = at(pin)
        let dot = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        context.fill(dot, with: .color(revealing && !model.isHit ? Theme.failure : Theme.accent))
        context.stroke(dot, with: .color(Theme.background), lineWidth: 2)
    }

    private func report(_ outcome: MapPinModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if ctx.rules.scored { ctx.score(model.quality) }
        ctx.finish(outcome == .won ? .success : .failure)
    }
}
