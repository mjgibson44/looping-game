import SwiftUI

struct FlurryView: View {
    let ctx: MiniGameContext
    @State private var model: FlurryModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: FlurryModel(puzzle: FlurryGenerator.generate(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var puzzle: FlurryPuzzle { model.puzzle }
    private var showsAnswer: Bool {
        (model.phase == .reveal || model.phase == .finished) && model.outcome == .lost
    }

    /// Always shows the shape to count ("Count the ▲", then "How many ▲?").
    private var headline: Text {
        if showsAnswer { return Text("It was \(puzzle.count)") }
        let shape = Text(Image(systemName: puzzle.targetKind.symbol)).foregroundStyle(Theme.accent)
        switch model.phase {
        case .leadIn, .flurry: return Text("Count the \(shape)")
        case .input, .reveal, .finished: return Text("How many \(shape)?")
        }
    }

    private var headlineKey: String {
        if showsAnswer { return "answer" }
        return model.phase == .leadIn || model.phase == .flurry ? "count" : "ask"
    }

    var body: some View {
        MiniGameScaffold(headline: headline, key: headlineKey) {
            VStack(spacing: 16) {
                FlurryField(model: model)
                    .aspectRatio(CGFloat(FlurryPuzzle.width / FlurryPuzzle.height), contentMode: .fit)
                    // The shapes come in from the screen's edges.
                    .clipped()
                    .miniGameEdgeToEdge()
                    .miniGamePlayArea()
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
            case .flurry:
                Sound.play(.whoosh)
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

/// The field: the countdown, the shapes crossing, the typed answer, and (after a miss) the targets
/// lined up and numbered. Everything is drawn from the model's phase clock, so it freezes with the
/// game loop.
private struct FlurryField: View {
    let model: FlurryModel

    private var puzzle: FlurryPuzzle { model.puzzle }

    var body: some View {
        ZStack {
            Canvas { context, size in draw(in: &context, size: size) }
            entryOverlay
        }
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
        let scale = size.width / FlurryPuzzle.width
        switch model.phase {
        case .leadIn:
            drawCountdown(in: &context, size: size, scale: scale)
        case .flurry:
            let t = model.phaseTime
            for item in puzzle.items where item.isVisible(at: t) {
                drawShape(item.kind, center: CGPoint(x: item.x(at: t) * scale, y: item.y * scale),
                          radius: item.radius * scale, rotation: item.rotation, in: &context)
            }
        case .reveal, .finished:
            if model.outcome == .lost {
                drawAnswer(in: &context, size: size, time: model.phase == .finished ? 10 : model.phaseTime)
            }
        case .input:
            break
        }
    }

    /// The kind to count in the middle, with one dot per countdown beat below it.
    private func drawCountdown(in context: inout GraphicsContext, size: CGSize, scale: CGFloat) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        drawShape(puzzle.targetKind, center: center, radius: 0.1 * scale, rotation: 0, in: &context)

        let beats = FlurryModel.countdownBeats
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

    /// After a miss: every target lined up in rows and numbered one by one.
    private func drawAnswer(in context: inout GraphicsContext, size: CGSize, time t: Double) {
        let count = puzzle.count
        guard count > 0 else { return }
        let columns = min(count, 6)
        let rows = Int((Double(count) / Double(columns)).rounded(.up))
        let cell = min(size.width / CGFloat(columns + 1), size.height / CGFloat(rows + 1))
        let originX = (size.width - cell * CGFloat(columns)) / 2
        let originY = (size.height - cell * CGFloat(rows)) / 2
        let stagger = min(0.08, 0.8 / Double(count))
        for index in 0..<count {
            let shown = t - Double(index) * stagger
            guard shown > 0 else { continue }
            let center = CGPoint(x: originX + (CGFloat(index % columns) + 0.5) * cell,
                                 y: originY + (CGFloat(index / columns) + 0.5) * cell)
            let radius = cell * 0.36
            drawShape(puzzle.targetKind, center: center, radius: radius, rotation: 0, in: &context)
            drawBadge(index + 1, at: center, radius: radius, in: &context)
        }
    }

    private func drawShape(_ kind: FlashCountKind, center: CGPoint, radius r: CGFloat, rotation: Double,
                           in context: inout GraphicsContext) {
        guard r > 0.5 else { return }
        let path = FlashCountShapes.path(kind, center: center, radius: r, rotation: rotation)
        // The kind to count is orange, everything else ink.
        context.fill(path, with: .color(kind == puzzle.targetKind ? Theme.accent : Theme.ink))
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
}
