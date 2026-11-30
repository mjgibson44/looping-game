import SwiftUI

struct SharpshooterView: View {
    let ctx: MiniGameContext
    @State private var model: SharpshooterModel
    @State private var reported = false

    private static let stickSize: CGFloat = 140

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = SharpshooterGenerator.make(difficulty: ctx.difficulty, rng: &rng, bonuses: ctx.rules.bonuses)
        _model = State(initialValue: SharpshooterModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Hit the targets") {
            VStack(spacing: 14) {
                VStack(spacing: 8) {
                    status
                        .miniGamePlayArea()
                    timeBar
                    Canvas { context, size in draw(in: &context, size: size) }
                        .aspectRatio(1, contentMode: .fit)
                        .clipped()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 16) {
                    AimStick(size: Self.stickSize) { x, y in model.setStick(x: x, y: y) }
                    PressButton(title: "Fire", systemImage: "scope", isEnabled: model.outcome == .playing,
                                fillsHeight: true) {
                        model.fire()
                    }
                }
                .frame(height: Self.stickSize)
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in
            model.step(dt: dt)
        }
        .onChange(of: model.hits) { _, hits in if hits > 0 { Sound.play(.pop) } }
        .onChange(of: model.bonusEarned) { _, earned in
            if earned, ctx.rules.bonuses { ctx.bonus(SharpshooterPuzzle.bonusSeconds) }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// One pip per target (filled once hit), and the shots left as rounds of ammunition.
    private var status: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(0..<model.puzzle.count, id: \.self) { index in
                    Circle()
                        .fill(index < model.hits ? Theme.success : Theme.surfaceStrong)
                        .frame(width: 10, height: 10)
                }
            }
            Spacer(minLength: 12)
            HStack(spacing: 4) {
                ForEach(0..<model.puzzle.shots, id: \.self) { index in
                    Capsule()
                        .fill(index < model.shotsLeft ? Theme.ink : Theme.surfaceStrong)
                        .frame(width: 5, height: 14)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.hits) of \(model.puzzle.count) targets hit, \(model.shotsLeft) shots left")
    }

    /// The time left on the round's clock.
    private var timeBar: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceStrong)
                Capsule()
                    .fill(Theme.mutedInk)
                    .frame(width: proxy.size.width * min(max(model.remaining / model.puzzle.timeLimit, 0), 1))
            }
        }
        .frame(height: 4)
    }

    private func report(_ outcome: SharpshooterModel.Outcome) {
        guard !reported else { return }
        switch outcome {
        case .playing: return
        case .won, .lost:
            reported = true
            if ctx.rules.scored { ctx.score(model.quality) }
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }

    // MARK: - Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let s = size.width
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * s, y: p.y * s) }
        func disc(_ c: CGPoint, _ r: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }
        let line = max(1.5, s * 0.006)
        let r = CGFloat(model.puzzle.radius) * s

        // The range.
        context.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: Theme.cornerRadius, style: .continuous),
                     with: .color(Theme.surfaceStrong))

        // Targets: a bullseye of ink rings on the range.
        for target in model.targets {
            let c = point(target.position)
            context.fill(disc(c, r), with: .color(Theme.success))
            context.fill(disc(c, r * 0.66), with: .color(Theme.surfaceStrong))
            context.fill(disc(c, r * 0.36), with: .color(Theme.success))
        }

        // The bonus target: small, in the bonus colour, with its seconds on it.
        if let p = model.bonusPosition {
            let c = point(p)
            context.fill(disc(c, CGFloat(SharpshooterPuzzle.bonusRadius) * s), with: .color(Theme.warning))
            let label = Text("+\(Int(SharpshooterPuzzle.bonusSeconds))")
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.background)
            context.draw(label, at: c)
        }

        // Shots: a ring that grows and fades where a target was hit, a dot where a shot missed.
        for mark in model.marks {
            let progress = min(max(mark.age / SharpshooterModel.markDuration, 0), 1)
            let c = point(mark.position)
            let size = CGFloat(mark.size) * s
            let opacity = 1 - progress
            switch mark.kind {
            case .miss:
                context.fill(disc(c, size), with: .color(Theme.failure.opacity(opacity)))
            case .hit, .bonus:
                let color = mark.kind == .bonus ? Theme.warning : Theme.ink
                context.stroke(disc(c, size * CGFloat(1 + 0.6 * progress)), with: .color(color.opacity(opacity)), lineWidth: line)
            }
        }

        // The crosshair: a ring with four ticks, in the colour of what you control.
        let c = point(model.crosshair)
        let color = model.outcome == .lost ? Theme.failure : Theme.accent
        let ring = s * 0.04
        var sight = disc(c, ring)
        for (dx, dy) in [(CGFloat(1), CGFloat(0)), (-1, 0), (0, 1), (0, -1)] {
            sight.move(to: CGPoint(x: c.x + dx * ring * 0.45, y: c.y + dy * ring * 0.45))
            sight.addLine(to: CGPoint(x: c.x + dx * ring * 1.6, y: c.y + dy * ring * 1.6))
        }
        context.stroke(sight, with: .color(color), lineWidth: line * 1.6)
    }
}

/// A round stick that aims up, down, left and right. Drag anywhere on it to set the stick (−1...1 on
/// each axis, y down); it springs back to the middle when let go.
private struct AimStick: View {
    let size: CGFloat
    let onChange: (Double, Double) -> Void

    @State private var knob = CGSize.zero
    @State private var isDragging = false

    var body: some View {
        let knobSize = size * 0.42
        let travel = (size - knobSize) / 2
        ZStack {
            Circle().fill(Theme.surface)
            Circle().stroke(Theme.surfaceStrong, lineWidth: 2)
            Image(systemName: "chevron.up").offset(y: -size / 2 + 16)
            Image(systemName: "chevron.down").offset(y: size / 2 - 16)
            Image(systemName: "chevron.left").offset(x: -size / 2 + 16)
            Image(systemName: "chevron.right").offset(x: size / 2 - 16)
            Circle()
                .fill(Theme.accent)
                .frame(width: knobSize, height: knobSize)
                .offset(x: knob.width * travel, y: knob.height * travel)
        }
        .foregroundStyle(Theme.mutedInk)
        .frame(width: size, height: size)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if !isDragging { isDragging = true; Haptics.tap() }
                    var x = Double(drag.translation.width / travel)
                    var y = Double(drag.translation.height / travel)
                    let length = hypot(x, y)
                    if length > 1 { x /= length; y /= length }
                    knob = CGSize(width: x, height: y)
                    onChange(x, y)
                }
                .onEnded { _ in
                    isDragging = false
                    onChange(0, 0)
                    withAnimation(.spring(duration: 0.2)) { knob = .zero }
                }
        )
        .accessibilityHidden(true)
    }
}
