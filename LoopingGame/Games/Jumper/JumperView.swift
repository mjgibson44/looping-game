import SwiftUI

struct JumperView: View {
    let ctx: MiniGameContext
    @State private var model: JumperModel
    @State private var reported = false
    @Environment(\.colorScheme) private var colorScheme

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = JumperGenerator.generate(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: JumperModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Don't get hit") {
            // The course (straight on the paper, to the screen's sides) and the buttons split the height
            // evenly. The course is scaled by its width, so a taller one shows more sky.
            VStack(spacing: 14) {
                progressBar
                    .miniGamePlayArea()
                Canvas { context, size in draw(in: &context, size: size) }
                    .frame(maxHeight: .infinity)
                    .clipped()
                    .miniGameEdgeToEdge()
                HStack(spacing: 12) {
                    PressButton(
                        title: "Duck",
                        systemImage: "arrow.down",
                        tint: Theme.ink,
                        isEnabled: model.outcome == .playing,
                        fillsHeight: true,
                        onPress: { model.duck() }
                    )
                    PressButton(
                        title: "Jump",
                        systemImage: "arrow.up",
                        isEnabled: model.outcome == .playing,
                        fillsHeight: true,
                        onPress: { model.jump() }
                    )
                }
                .frame(maxHeight: .infinity)
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// How far through the level.
    private var progressBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceStrong)
                Capsule()
                    .fill(Theme.success)
                    .frame(width: proxy.size.width * model.progress)
            }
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
        guard size.width > 0, size.height > 0 else { return }
        let t = JumperTuning.self
        let s = size.width / CGFloat(t.viewWidth)
        let line = max(1.5, s * 0.04)
        let groundY = size.height - CGFloat(t.groundDepth) * s
        func screen(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: CGFloat(x) * s, y: groundY - CGFloat(y) * s)
        }
        let scroll = model.scroll
        // World height at the top of the canvas: hanging blocks hang from here.
        let top = Double(groundY / s)

        // A pillar is a platform standing between pits: it reaches down through the pit.
        let obstacles = model.puzzle.obstacles
        func isPit(_ index: Int, touching x: Double) -> Bool {
            guard obstacles.indices.contains(index), obstacles[index].kind == .pit else { return false }
            let pit = obstacles[index]
            return abs(pit.x - x) < 1e-6 || abs(pit.x + pit.width - x) < 1e-6
        }
        func isPillar(_ index: Int) -> Bool {
            let obstacle = obstacles[index]
            return obstacle.kind == .platform
                && (isPit(index - 1, touching: obstacle.x) || isPit(index + 1, touching: obstacle.x + obstacle.width))
        }

        // Ground (with gaps for pits and the pillars in them), with a dashed guide that scrolls to show
        // the speed.
        // Only the gaps on screen matter. The ground is drawn as plain rectangles between them: path
        // boolean operations are too slow to run every frame.
        let pits = obstacles.indices
            .filter { (obstacles[$0].kind == .pit || isPillar($0))
                && obstacles[$0].x - scroll < t.viewWidth + 1 && obstacles[$0].x + obstacles[$0].width - scroll > -1 }
            .map { obstacles[$0] }
        var ground = Path()
        var groundStart: CGFloat = 0
        for pit in pits.sorted(by: { $0.x < $1.x }) {
            let left = CGFloat(pit.x - scroll) * s
            if left > groundStart {
                ground.addRect(CGRect(x: groundStart, y: groundY, width: left - groundStart, height: size.height - groundY))
            }
            groundStart = max(groundStart, left + CGFloat(pit.width) * s)
        }
        if groundStart < size.width {
            ground.addRect(CGRect(x: groundStart, y: groundY, width: size.width - groundStart, height: size.height - groundY))
        }
        context.fill(ground, with: .color(Theme.surfaceStrong))
        var ticks = Path()
        var x = -scroll.truncatingRemainder(dividingBy: 1)
        while x < t.viewWidth + 1 {
            let worldX = x + scroll
            if !pits.contains(where: { worldX + 0.4 > $0.x && worldX < $0.x + $0.width }) {
                ticks.move(to: screen(x, -t.groundDepth / 2))
                ticks.addLine(to: screen(x + 0.4, -t.groundDepth / 2))
            }
            x += 1
        }
        context.stroke(ticks, with: .color(Theme.mutedInk.opacity(0.4)),
                       style: StrokeStyle(lineWidth: line, lineCap: .round))

        // Finish line and flag.
        let finishX = model.puzzle.finishX - scroll
        if finishX < t.viewWidth + 0.5 {
            var finish = Path()
            finish.move(to: screen(finishX, 0))
            finish.addLine(to: screen(finishX, top))
            context.stroke(finish, with: .color(Theme.success), style: StrokeStyle(lineWidth: line * 1.5, dash: [s * 0.2, s * 0.15]))
            var flag = context.resolve(Image(systemName: "flag.fill"))
            flag.shading = .color(Theme.success)
            context.draw(flag, at: screen(finishX + 0.35, 1.3))
        }

        // Platforms are ground you can stand on (a pillar between pits reaches down through the pit);
        // walls (to jump) and hanging blocks (to duck under, or not to jump into) are hazards.
        var floors = Path()
        var blocks = Path()
        var hit = Path()
        for (index, obstacle) in obstacles.enumerated() {
            let left = obstacle.x - scroll
            if left > t.viewWidth { break }
            if left + obstacle.width < 0 { continue }
            let rect: CGRect
            switch obstacle.kind {
            case .wall, .platform:
                let a = screen(left, obstacle.height)
                // A pillar runs off the bottom of the canvas (so its lower corners are clipped).
                let bottom = isPillar(index) ? -t.groundDepth - 0.2 : 0
                rect = CGRect(x: a.x, y: a.y, width: CGFloat(obstacle.width) * s,
                              height: CGFloat(obstacle.height - bottom) * s)
            case .high, .ceiling:
                let a = screen(left, top)
                rect = CGRect(x: a.x, y: a.y, width: CGFloat(obstacle.width) * s,
                              height: CGFloat(top - obstacle.height) * s)
            case .pit:
                continue
            }
            let shape = Path(roundedRect: rect, cornerRadius: s * 0.08)
            if model.hitObstacleIndex == index {
                hit.addPath(shape)
            } else if obstacle.kind == .platform {
                floors.addPath(shape)
            } else {
                blocks.addPath(shape)
            }
        }
        context.fill(floors, with: .color(Theme.mutedInk.opacity(0.45)))
        context.fill(blocks, with: .color(Theme.ink))
        context.fill(hit, with: .color(Theme.failure))

        // Player: the logo's thumbs-up hand, in the logo's colours, on two legs inside its hitbox. It
        // runs, tucks its legs in the air and crouches to duck. A crash throws the logo's sparks.
        let height = model.playerVisualHeight
        let origin = screen(t.playerX - t.playerWidth / 2, model.playerBottom + height)
        let box = CGRect(x: origin.x, y: origin.y, width: CGFloat(t.playerWidth) * s, height: CGFloat(height) * s)
        drawThumb(in: &context, box: box, s: s)
    }

    /// The logo's hand and cuff, which together fill this rect in the logo's own units.
    private static let handBounds = BrandMark.hand.boundingRect.union(BrandMark.cuff.boundingRect)

    private func drawThumb(in context: inout GraphicsContext, box: CGRect, s: CGFloat) {
        let colors = BrandMark.colors(dark: colorScheme == .dark)
        let w = box.width, h = box.height
        let bounds = Self.handBounds
        // Standing, the legs take the bottom third. Crouched, the hand drops onto its feet and only the
        // toes peek out underneath (the hand keeps its shape, sized to the lower duck box).
        let handHeight = h * (model.isDucking ? 0.88 : 0.66)
        let scale = min(w / bounds.width, handHeight / bounds.height)
        let handWidth = bounds.width * scale
        let handBottom = box.minY + handHeight
        let handLeft = box.midX - handWidth / 2
        var hand = context
        hand.translateBy(x: handLeft, y: handBottom - bounds.height * scale)
        hand.scaleBy(x: scale, y: scale)
        hand.translateBy(x: -bounds.minX, y: -bounds.minY)

        // Legs come from under the fist, in the cuff's colour (as Flutter's wings are), each ending in a
        // foot pointing ahead.
        func handX(_ x: CGFloat) -> CGFloat { handLeft + (x - bounds.minX) * scale }
        let hipY = handBottom - 0.03 * h
        let hips = [CGPoint(x: handX(54), y: hipY), CGPoint(x: handX(80), y: hipY)]
        let toe = 0.16 * w
        var legs = Path()
        for (i, hip) in hips.enumerated() {
            if model.isDucking {
                // Just the feet, flat under the fist.
                legs.move(to: CGPoint(x: hip.x - 0.04 * w, y: box.maxY))
                legs.addLine(to: CGPoint(x: hip.x + toe, y: box.maxY))
                continue
            }
            let foot: CGPoint
            legs.move(to: hip)
            if model.isAirborne {
                // Knees up, feet tucked back.
                let knee = CGPoint(x: hip.x + 0.14 * w, y: hip.y + (box.maxY - hip.y) * 0.45)
                foot = CGPoint(x: hip.x - (i == 0 ? 0.08 : 0.02) * w, y: box.maxY - (i == 0 ? 0 : 0.06) * h)
                legs.addLine(to: knee)
            } else {
                // Running: the legs swing in opposite phase, the foot off the ground on the way forward.
                let phase = model.time * 2 * .pi * 3 + (i == 0 ? 0 : .pi)
                let lift = max(0, CGFloat(cos(phase))) * 0.08 * h
                foot = CGPoint(x: hip.x + 0.2 * w * CGFloat(sin(phase)), y: box.maxY - lift)
            }
            legs.addLine(to: foot)
            legs.addLine(to: CGPoint(x: foot.x + toe, y: foot.y))
        }
        context.stroke(legs, with: .color(colors.cuff),
                       style: StrokeStyle(lineWidth: max(2, 0.08 * s), lineCap: .round, lineJoin: .round))

        hand.fill(BrandMark.hand, with: .color(colors.hand))
        hand.fill(BrandMark.cuff, with: .color(colors.cuff))
        if model.outcome == .lost {
            hand.stroke(BrandMark.sparks(length: 1), with: .color(colors.spark),
                        style: StrokeStyle(lineWidth: 5.2, lineCap: .round))
        }
    }
}
