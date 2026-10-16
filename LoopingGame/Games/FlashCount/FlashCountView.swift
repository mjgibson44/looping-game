import SwiftUI

struct FlashCountView: View {
    let ctx: MiniGameContext
    @State private var model: FlashCountModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: FlashCountModel(puzzle: FlashCountGenerator.generate(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var puzzle: FlashCountPuzzle { model.puzzle }

    private var headline: String {
        // Name the kind only when there's something else to ignore.
        let named = puzzle.hasDistractors ? " \(puzzle.targetKind.plural)" : ""
        switch model.phase {
        case .leadIn, .showing:
            return puzzle.hasDistractors ? "Count the\(named)" : "Count them"
        case .input:
            return "How many\(named)?"
        case .reveal, .finished:
            return model.outcome == .lost ? "It was \(puzzle.count)" : "How many\(named)?"
        }
    }

    var body: some View {
        MiniGameScaffold(headline: headline) {
            VStack(spacing: 16) {
                FlashCountField(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                NumberPad(
                    entry: model.entry,
                    showsConfirm: true,
                    showsDisplay: false,
                    onKey: { model.press($0) },
                    onDelete: { model.delete() },
                    onConfirm: { model.confirm() }
                )
                .frame(maxHeight: 250)
                .opacity(model.acceptsInput ? 1 : 0.35)
                .allowsHitTesting(model.acceptsInput)
                .animation(.easeOut(duration: 0.2), value: model.acceptsInput)
            }
        }
        .gameLoop(running: model.isTimed) { dt in model.step(dt: dt) }
        .onChange(of: model.countdownBeat) { _, beat in
            if beat > 0 { Sound.play(.tick) }
        }
        .onChange(of: model.phase) { _, phase in
            switch phase {
            case .showing:
                Sound.play(.pop)
            case .reveal:
                if model.outcome == .lost { Haptics.thud() }
            case .finished:
                report()
            case .leadIn, .input:
                break
            }
        }
    }

    private func report() {
        guard model.isComplete, !reported else { return }
        reported = true
        ctx.finish(model.outcome == .won ? .success : .failure)
    }
}

/// The playing field: a glowing card where the countdown runs, the shapes flash, the typed answer
/// shows, and (after a miss) the shapes come back numbered. Everything time-based is drawn from
/// the model's phase clock, so it freezes with the game loop.
private struct FlashCountField: View {
    let model: FlashCountModel
    @Environment(\.colorScheme) private var colorScheme

    private static let cornerRadius: CGFloat = 22
    /// Shapes spring in over this long when they appear.
    private static let popInDuration = 0.12
    /// Shapes fade out over the last part of the flash (still inside the flash duration).
    private static let fadeOutDuration = 0.08
    /// The burst of light when the shapes appear.
    private static let glowDuration = 0.3

    private var puzzle: FlashCountPuzzle { model.puzzle }
    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let card = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        ZStack {
            card
                .fill(LinearGradient(colors: backgroundColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(isDark ? 0.45 : 0.12), radius: 12, x: 0, y: 6)
            Canvas { context, size in
                draw(in: &context, size: size)
            }
            .clipShape(card)
            card
                .strokeBorder(Color.white.opacity(isDark ? 0.1 : 0.7), lineWidth: 1)
            entryOverlay
        }
        .aspectRatio(CGFloat(FlashCountPuzzle.width / FlashCountPuzzle.height), contentMode: .fit)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: showsEntry)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Shapes to count")
    }

    // MARK: Colours

    private var backgroundColors: [Color] {
        isDark
            ? [Color(red: 0.16, green: 0.14, blue: 0.32), Color(red: 0.06, green: 0.07, blue: 0.17)]
            : [Color(red: 0.97, green: 0.96, blue: 1.0), Color(red: 0.85, green: 0.88, blue: 0.99)]
    }

    private var inkColor: Color {
        isDark ? .white : Color(red: 0.2, green: 0.2, blue: 0.36)
    }

    private static let entryColors = [Color(red: 0.42, green: 0.55, blue: 1.0), Color(red: 0.6, green: 0.33, blue: 0.95)]
    private static let winColors = [Color(red: 0.4, green: 0.9, blue: 0.56), Color(red: 0.1, green: 0.64, blue: 0.4)]

    // MARK: Typed answer

    private var showsEntry: Bool { model.phase == .input || model.outcome == .won }

    private var entryText: String {
        model.enteredValue.map { String($0) } ?? "?"
    }

    @ViewBuilder
    private var entryOverlay: some View {
        if showsEntry {
            let won = model.outcome == .won
            Text(entryText)
                .font(.system(size: 92, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(
                    LinearGradient(colors: won ? Self.winColors : Self.entryColors, startPoint: .top, endPoint: .bottom)
                )
                .opacity(model.entry.isEmpty ? 0.3 : 1)
                .shadow(color: (won ? Theme.success : Color.purple).opacity(0.35), radius: 10, x: 0, y: 4)
                .scaleEffect(won ? 1.18 : 1)
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.22), value: entryText)
                .animation(.spring(response: 0.3, dampingFraction: 0.5), value: won)
                .transition(.scale(scale: 0.6).combined(with: .opacity))
        }
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let scale = size.width / FlashCountPuzzle.width
        let t = model.phaseTime
        switch model.phase {
        case .leadIn:
            drawCountdown(in: &context, size: size, scale: scale)
        case .showing:
            let glow = max(0, 1 - t / Self.glowDuration)
            if glow > 0 { drawGlow(in: &context, size: size, strength: glow) }
            let grow = Self.easeOutBack(min(1, t / Self.popInDuration))
            let fade = min(1, max(0, (puzzle.flashDuration - t) / Self.fadeOutDuration))
            for item in puzzle.items {
                drawItem(item, in: &context, scale: scale, grow: grow * (0.8 + 0.2 * fade), opacity: fade)
            }
        case .reveal, .finished:
            if model.outcome == .lost {
                drawAnswer(in: &context, scale: scale, time: model.phase == .finished ? 10 : t)
            }
        case .input:
            break
        }
    }

    /// A ring closing in on the centre on each beat, with the kind to count punched in the middle.
    private func drawCountdown(in context: inout GraphicsContext, size: CGSize, scale: CGFloat) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let beatLength = FlashCountModel.leadInDuration / Double(FlashCountModel.countdownBeats)
        let local = model.hasStarted ? min(1, model.phaseTime.truncatingRemainder(dividingBy: beatLength) / beatLength) : 0
        let settle = 1 - pow(1 - local, 3)

        let ringRadius = CGFloat(0.25 - 0.1 * settle) * scale
        let ring = Path(ellipseIn: CGRect(
            x: center.x - ringRadius, y: center.y - ringRadius, width: 2 * ringRadius, height: 2 * ringRadius
        ))
        var ringLayer = context
        ringLayer.opacity = 0.35 + 0.65 * (1 - local)
        ringLayer.stroke(
            ring,
            with: .conicGradient(Gradient(colors: FlashCountPalette.rainbow), center: center,
                                 angle: .radians(model.phaseTime * 5)),
            lineWidth: max(3, 0.014 * scale)
        )

        let glyphRadius = 0.085 * scale * CGFloat(1 + 0.15 * (1 - settle))
        drawShape(puzzle.targetKind, color: puzzle.targetColor ?? FlashCountPalette.neutralIndex,
                  center: center, radius: glyphRadius, rotation: 0, opacity: 1, in: &context)

        let beats = FlashCountModel.countdownBeats
        let dotRadius = max(3, 0.013 * scale)
        let spacing = dotRadius * 3.5
        for index in 0..<beats {
            let offset = (CGFloat(index) - CGFloat(beats - 1) / 2) * spacing
            let dot = CGRect(x: center.x + offset - dotRadius, y: center.y + 0.31 * scale - dotRadius,
                             width: 2 * dotRadius, height: 2 * dotRadius)
            let lit = index < model.countdownBeat
            context.fill(Path(ellipseIn: dot), with: .color(lit ? inkColor : inkColor.opacity(0.22)))
        }
    }

    private func drawGlow(in context: inout GraphicsContext, size: CGSize, strength: Double) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let peak = (isDark ? 0.22 : 0.55) * strength
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .radialGradient(
                Gradient(colors: [Color.white.opacity(peak), Color.white.opacity(0)]),
                center: center, startRadius: 0, endRadius: max(size.width, size.height) * 0.7
            )
        )
    }

    /// After a miss: the distractors faded, every target back and numbered one by one.
    private func drawAnswer(in context: inout GraphicsContext, scale: CGFloat, time t: Double) {
        let grow = Self.easeOutBack(min(1, t / Self.popInDuration))
        for item in puzzle.items where item.kind != puzzle.targetKind {
            drawItem(item, in: &context, scale: scale, grow: grow * 0.85, opacity: 0.22)
        }
        let targets = Self.readingOrder(puzzle.items.filter { $0.kind == puzzle.targetKind })
        let stagger = min(0.07, 0.7 / Double(max(1, targets.count)))
        for (index, item) in targets.enumerated() {
            drawItem(item, in: &context, scale: scale, grow: grow, opacity: 1)
            let shown = t - (Self.popInDuration + Double(index) * stagger)
            guard shown > 0 else { continue }
            let pop = Self.easeOutBack(min(1, shown / 0.12))
            drawBadge(index + 1, at: CGPoint(x: item.x * scale, y: item.y * scale),
                      radius: item.radius * scale, pop: pop, in: &context)
        }
    }

    private func drawItem(_ item: FlashCountItem, in context: inout GraphicsContext, scale: CGFloat, grow: Double, opacity: Double) {
        drawShape(item.kind, color: item.color,
                  center: CGPoint(x: item.x * scale, y: item.y * scale),
                  radius: item.radius * scale * CGFloat(grow),
                  rotation: item.rotation, opacity: opacity, in: &context)
    }

    /// A gradient-filled shape with a soft drop shadow and a thin light rim.
    private func drawShape(
        _ kind: FlashCountKind, color: Int, center: CGPoint, radius r: CGFloat, rotation: Double, opacity: Double,
        in context: inout GraphicsContext
    ) {
        guard r > 0.5, opacity > 0 else { return }
        let path = FlashCountShapes.path(kind, center: center, radius: r, rotation: rotation)
        let swatch = FlashCountPalette.swatch(color)

        var fillLayer = context
        fillLayer.opacity = opacity
        fillLayer.addFilter(.shadow(color: .black.opacity(isDark ? 0.45 : 0.25), radius: r * 0.14, x: 0, y: r * 0.1))
        fillLayer.fill(path, with: .linearGradient(
            Gradient(colors: [swatch.top, swatch.bottom]),
            startPoint: CGPoint(x: center.x, y: center.y - r),
            endPoint: CGPoint(x: center.x, y: center.y + r)
        ))

        var rimLayer = context
        rimLayer.opacity = opacity
        rimLayer.stroke(path, with: .color(.white.opacity(0.35)), lineWidth: max(1, r * 0.05))
    }

    private func drawBadge(_ number: Int, at center: CGPoint, radius: CGFloat, pop: Double, in context: inout GraphicsContext) {
        let r = max(9, radius * 0.5) * CGFloat(pop)
        guard r > 0.5 else { return }
        var badgeLayer = context
        badgeLayer.addFilter(.shadow(color: .black.opacity(0.3), radius: 2, x: 0, y: 1))
        badgeLayer.fill(
            Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)),
            with: .color(Color(white: 0.1).opacity(0.78))
        )
        let label = Text("\(number)")
            .font(.system(size: r * 1.15, weight: .heavy, design: .rounded))
            .foregroundStyle(Color.white)
        context.draw(label, at: center)
    }

    // MARK: Helpers

    /// Rows top to bottom, then left to right, so the numbering reads naturally.
    private static func readingOrder(_ items: [FlashCountItem]) -> [FlashCountItem] {
        items.sorted { a, b in
            let rowA = Int(a.y / 0.16), rowB = Int(b.y / 0.16)
            return rowA != rowB ? rowA < rowB : a.x < b.x
        }
    }

    /// Ease-out with a gentle overshoot (about 4%, never enough to make neighbours touch).
    private static func easeOutBack(_ x: Double) -> Double {
        let c1 = 1.0, c3 = c1 + 1
        let u = x - 1
        return 1 + c3 * u * u * u + c1 * u * u
    }
}
