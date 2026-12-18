import SwiftUI

struct SandwichView: View {
    let ctx: MiniGameContext
    @State private var model: SandwichModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: SandwichModel(puzzle: SandwichGenerator.make(difficulty: ctx.difficulty, rng: &rng),
                                                       untimedStudy: ctx.rules.untimedStudy))
    }

    private var isStudying: Bool { model.phase == .studying }

    var body: some View {
        MiniGameScaffold(headline: isStudying ? "Memorize the sandwich" : "Rebuild it") {
            VStack(spacing: 12) {
                stackCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                studyControls
                ingredientGrid
                    .opacity(isStudying ? 0.35 : 1)
                    .allowsHitTesting(!isStudying && model.outcome == .playing)
                    .animation(.easeOut(duration: 0.2), value: isStudying)
            }
        }
        .gameLoop(running: isStudying) { dt in model.step(dt: dt) }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// The whole sandwich while studying; the player's stack while building.
    private var stackCard: some View {
        let layers: [SandwichArt.Layer]
        if isStudying {
            layers = [.bottomBun] + model.puzzle.layers.map { SandwichArt.Layer.filling($0) } + [.topBun]
        } else {
            var built: [SandwichArt.Layer] = [.bottomBun] + model.built.map { SandwichArt.Layer.filling($0) }
            if let wrong = model.wrong { built.append(.filling(wrong)) }
            if model.outcome == .won { built.append(.topBun) }
            layers = built
        }
        let wrongIndex: Int? = model.wrong == nil ? nil : layers.count - 1
        let maxThickness = SandwichIngredient.allCases.map { SandwichArt.thickness(.filling($0)) }.max() ?? 1

        return Canvas { context, size in
            // Size the layers so the tallest possible sandwich for this round fits.
            // Bottom and top bun, the fillings at their thickest, and a little headroom.
            let slots = 3.0 + Double(model.puzzle.layers.count) * Double(maxThickness)
            let unit = min(size.height / slots, size.width * 0.12)
            let width = min(size.width * 0.75, unit * 9)
            var y = size.height - unit * 0.3
            for (index, layer) in layers.enumerated() {
                let h = unit * SandwichArt.thickness(layer)
                // Fillings sit slightly into the layer below so the stack looks squashed together.
                y -= h * 0.92
                var layerContext = context
                if index == wrongIndex {
                    // The wrong ingredient lands askew.
                    let center = CGPoint(x: size.width / 2, y: y + h / 2)
                    layerContext.translateBy(x: center.x + width * 0.12, y: center.y)
                    layerContext.rotate(by: .degrees(8))
                    layerContext.translateBy(x: -center.x, y: -center.y)
                }
                SandwichArt.draw(layer, in: CGRect(x: (size.width - width) / 2, y: y, width: width, height: h),
                                 context: &layerContext)
            }
        }
    }

    private var studyControls: some View {
        VStack(spacing: 10) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Theme.surfaceStrong)
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: proxy.size.width * model.studyRemainingFraction)
                }
            }
            .frame(height: 4)
            // With no time limit there's nothing to count down, but the bar keeps its space.
            .opacity(ctx.rules.untimedStudy ? 0 : 1)

            Button {
                Haptics.tap()
                model.startEarly()
            } label: {
                Label("Start building", systemImage: "hand.tap")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.bordered)
            .remoteTarget(isEnabled: isStudying) {
                Haptics.tap()
                model.startEarly()
            }
        }
        .opacity(isStudying ? 1 : 0)
        .disabled(!isStudying)
    }

    private var ingredientGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: SandwichPuzzle.columns)
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(model.puzzle.grid, id: \.self) { ingredient in
                Button {
                    Haptics.tap()
                    model.tap(ingredient)
                } label: {
                    VStack(spacing: 4) {
                        Canvas { context, size in
                            // Chunkier than in the stack, so the details read at tile size.
                            let h = min(size.height / 1.25, size.width * 0.2) * SandwichArt.thickness(.filling(ingredient))
                            let w = size.width * 0.82
                            SandwichArt.draw(.filling(ingredient),
                                             in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h),
                                             context: &context)
                        }
                        .frame(height: 34)
                        Text(ingredient.name)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                    }
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.cornerRadius)
                            .fill(model.wrong == ingredient ? Theme.failure.opacity(0.25) : Theme.surface)
                    )
                }
                .buttonStyle(.plain)
                .remoteTarget(cornerRadius: Theme.cornerRadius) {
                    Haptics.tap()
                    model.tap(ingredient)
                }
            }
        }
    }

    private func report(_ outcome: SandwichModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if outcome == .lost { Haptics.thud() }
        Task {
            try? await Task.sleep(for: .milliseconds(outcome == .lost ? 450 : 250))
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }
}
