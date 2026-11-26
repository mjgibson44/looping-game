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

    /// Always shows the shape to count, drawn in its orange ("How many ★?").
    private var headline: Text {
        if (model.phase == .reveal || model.phase == .finished) && model.outcome == .lost {
            return Text("It was \(puzzle.count)")
        }
        let shape = Text(Image(systemName: puzzle.targetKind.symbol)).foregroundStyle(Theme.accent)
        return Text("How many \(shape)?")
    }

    private var headlineKey: String {
        (model.phase == .reveal || model.phase == .finished) && model.outcome == .lost ? "answer" : "ask"
    }

    var body: some View {
        MiniGameScaffold(headline: headline, key: headlineKey) {
            VStack(spacing: 16) {
                FlashCountField(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                NumberPad(
                    entry: model.entry,
                    showsConfirm: false,
                    showsDelete: false,
                    showsDisplay: false,
                    onKey: { model.press($0) },
                    onDelete: {}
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

/// The playing field: a flat card where the countdown runs, the shapes flash, the typed answer
/// shows, and (after a miss) the shapes come back numbered. Everything time-based is drawn from
/// the model's phase clock, so it freezes with the game loop.
private struct FlashCountField: View {
    let model: FlashCountModel

    /// Shapes grow in over this long when they appear.
    private static let popInDuration = 0.12
    /// Shapes fade out over the last part of the flash (still inside the flash duration).
    private static let fadeOutDuration = 0.08

    private var puzzle: FlashCountPuzzle { model.puzzle }

    var body: some View {
        let card = RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
        // No card: the shapes flash straight on the paper.
        ZStack {
            Canvas { context, size in
                draw(in: &context, size: size)
            }
            .clipShape(card)
            entryOverlay
        }
        .aspectRatio(CGFloat(FlashCountPuzzle.width / FlashCountPuzzle.height), contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Shapes to count")
    }

    // MARK: Typed answer

    private var showsEntry: Bool { model.phase == .input || model.outcome == .won }

    private var entryText: String {
        let digits = model.entry.compactMap { token -> String? in
            if case .digit(let d) = token { return String(d) }
            return nil
        }
        return digits.isEmpty ? "?" : digits.joined()
    }

    @ViewBuilder
    private var entryOverlay: some View {
        if showsEntry {
            Text(entryText)
                .font(.system(size: 92, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(model.outcome == .won ? Theme.success : Theme.ink)
                .opacity(model.entry.isEmpty ? 0.25 : 1)
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.22), value: entryText)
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
            let grow = min(1, t / Self.popInDuration)
            let fade = min(1, max(0, (puzzle.flashDuration - t) / Self.fadeOutDuration))
            for item in puzzle.items {
                drawItem(item, in: &context, scale: scale, grow: grow, opacity: fade)
            }
        case .reveal, .finished:
            if model.outcome == .lost {
                drawAnswer(in: &context, scale: scale, time: model.phase == .finished ? 10 : t)
            }
        case .input:
            break
        }
    }

    /// The kind to count in the middle, with one dot per countdown beat below it.
    private func drawCountdown(in context: inout GraphicsContext, size: CGSize, scale: CGFloat) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        drawShape(puzzle.targetKind, color: FlashCountPuzzle.targetColor,
                  center: center, radius: 0.085 * scale, rotation: 0, opacity: 1, in: &context)

        let beats = FlashCountModel.countdownBeats
        let dotRadius = max(3, 0.013 * scale)
        let spacing = dotRadius * 3.5
        for index in 0..<beats {
            let offset = (CGFloat(index) - CGFloat(beats - 1) / 2) * spacing
            let dot = CGRect(x: center.x + offset - dotRadius, y: center.y + 0.2 * scale - dotRadius,
                             width: 2 * dotRadius, height: 2 * dotRadius)
            let lit = index < model.countdownBeat
            context.fill(Path(ellipseIn: dot), with: .color(lit ? Theme.ink : Theme.mutedInk.opacity(0.3)))
        }
    }

    /// After a miss: the distractors faded, every target back and numbered one by one.
    private func drawAnswer(in context: inout GraphicsContext, scale: CGFloat, time t: Double) {
        let grow = min(1, t / Self.popInDuration)
        for item in puzzle.items where item.kind != puzzle.targetKind {
            drawItem(item, in: &context, scale: scale, grow: grow, opacity: 0.2)
        }
        let targets = Self.readingOrder(puzzle.items.filter { $0.kind == puzzle.targetKind })
        let stagger = min(0.07, 0.7 / Double(max(1, targets.count)))
        for (index, item) in targets.enumerated() {
            drawItem(item, in: &context, scale: scale, grow: grow, opacity: 1)
            let shown = t - (Self.popInDuration + Double(index) * stagger)
            guard shown > 0 else { continue }
            drawBadge(index + 1, at: CGPoint(x: item.x * scale, y: item.y * scale),
                      radius: item.radius * scale, in: &context)
        }
    }

    private func drawItem(_ item: FlashCountItem, in context: inout GraphicsContext, scale: CGFloat, grow: Double, opacity: Double) {
        drawShape(item.kind, color: item.color,
                  center: CGPoint(x: item.x * scale, y: item.y * scale),
                  radius: item.radius * scale * CGFloat(grow),
                  rotation: item.rotation, opacity: opacity, in: &context)
    }

    private func drawShape(
        _ kind: FlashCountKind, color: Int, center: CGPoint, radius r: CGFloat, rotation: Double, opacity: Double,
        in context: inout GraphicsContext
    ) {
        guard r > 0.5, opacity > 0 else { return }
        let path = FlashCountShapes.path(kind, center: center, radius: r, rotation: rotation)
        context.fill(path, with: .color(FlashCountPalette.color(color).opacity(opacity)))
    }

    private func drawBadge(_ number: Int, at center: CGPoint, radius: CGFloat, in context: inout GraphicsContext) {
        let r = max(9, radius * 0.5)
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)),
            with: .color(Theme.ink)
        )
        let label = Text("\(number)")
            .font(.system(size: r * 1.15, weight: .heavy, design: .rounded))
            .foregroundStyle(Theme.background)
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
}
