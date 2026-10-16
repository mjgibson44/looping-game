import SwiftUI

struct SandwichView: View {
    let ctx: MiniGameContext
    @State private var model: SandwichModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: SandwichModel(puzzle: SandwichGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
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
            drawPlate(&context, center: CGPoint(x: size.width / 2, y: y - unit * 0.02), width: width, unit: unit)
            for (index, layer) in layers.enumerated() {
                let h = unit * SandwichArt.thickness(layer)
                // Fillings sit slightly into the layer below so the stack looks squashed together.
                y -= h * 0.92
                if index > 0 {
                    // A soft shadow cast onto the layer below.
                    let shade = CGRect(x: (size.width - width * 0.96) / 2, y: y + h * 0.7, width: width * 0.96, height: h * 0.4)
                    context.fill(Path(roundedRect: shade, cornerRadius: min(shade.height / 2, shade.width / 2)),
                                 with: .linearGradient(Gradient(colors: [Color.black.opacity(0.16), Color.black.opacity(0)]),
                                                       startPoint: CGPoint(x: shade.midX, y: shade.minY),
                                                       endPoint: CGPoint(x: shade.midX, y: shade.maxY)))
                }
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
        .background(stackBackdrop)
    }

    /// A warm card with a soft glow behind the sandwich.
    private var stackBackdrop: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius * 1.5, style: .continuous)
        return shape
            .fill(Theme.surface)
            .overlay(
                shape.fill(
                    LinearGradient(colors: [Color.orange.opacity(0.10), Color.yellow.opacity(0.04), Color.clear],
                                   startPoint: .top, endPoint: .bottom)
                )
            )
            .overlay(
                shape.fill(
                    RadialGradient(colors: [Color.orange.opacity(0.14), Color.clear],
                                   center: UnitPoint(x: 0.5, y: 0.75), startRadius: 0, endRadius: 220)
                )
            )
            .overlay(shape.strokeBorder(Color.orange.opacity(0.15), lineWidth: 1))
            .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
    }

    /// A white plate under the stack: a soft shadow, a rim and a slightly sunken well.
    private func drawPlate(_ context: inout GraphicsContext, center: CGPoint, width: CGFloat, unit: CGFloat) {
        let plateWidth = width * 1.25
        let plateHeight = unit * 0.55
        let rim = CGRect(x: center.x - plateWidth / 2, y: center.y - plateHeight / 2, width: plateWidth, height: plateHeight)

        var shadow = context
        shadow.translateBy(x: center.x, y: rim.maxY - plateHeight * 0.3)
        shadow.scaleBy(x: 1, y: 0.14)
        let shadowRadius = plateWidth * 0.52
        shadow.fill(Path(ellipseIn: CGRect(x: -shadowRadius, y: -shadowRadius, width: shadowRadius * 2, height: shadowRadius * 2)),
                    with: .radialGradient(Gradient(colors: [Color.black.opacity(0.22), Color.black.opacity(0)]),
                                          center: .zero, startRadius: 0, endRadius: shadowRadius))

        context.fill(Path(ellipseIn: rim), with: .linearGradient(
            Gradient(colors: [Color.white, Color(white: 0.84)]),
            startPoint: CGPoint(x: rim.midX, y: rim.minY), endPoint: CGPoint(x: rim.midX, y: rim.maxY)))
        let well = rim.insetBy(dx: plateWidth * 0.14, dy: plateHeight * 0.2)
        context.fill(Path(ellipseIn: well), with: .linearGradient(
            Gradient(colors: [Color(white: 0.86), Color(white: 0.97)]),
            startPoint: CGPoint(x: well.midX, y: well.minY), endPoint: CGPoint(x: well.midX, y: well.maxY)))
        context.stroke(Path(ellipseIn: rim), with: .color(Color.black.opacity(0.1)), lineWidth: 1)
    }

    private var studyControls: some View {
        VStack(spacing: 10) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Theme.surfaceStrong)
                    Capsule()
                        .fill(LinearGradient(colors: [Color.orange, Theme.accent], startPoint: .leading, endPoint: .trailing))
                        .frame(width: proxy.size.width * model.studyRemainingFraction)
                }
            }
            .frame(height: 4)

            Button {
                Haptics.tap()
                model.startEarly()
            } label: {
                Label("Start building", systemImage: "hand.tap")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.bordered)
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
                            let h = min(size.height, size.width * 0.16) * SandwichArt.thickness(.filling(ingredient)) / 1.15
                            let w = size.width * 0.82
                            SandwichArt.draw(.filling(ingredient),
                                             in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h),
                                             context: &context)
                        }
                        .frame(height: 30)
                        Text(ingredient.name)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                    }
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(ingredientCard(ingredient))
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// A raised card tinted with the ingredient's own colour (red when it was the wrong pick).
    private func ingredientCard(_ ingredient: SandwichIngredient) -> some View {
        let isWrong = model.wrong == ingredient
        let tint = isWrong ? Theme.failure : SandwichArt.accent(ingredient)
        let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
        return shape
            .fill(Theme.surface)
            .overlay(
                shape.fill(
                    LinearGradient(colors: [tint.opacity(isWrong ? 0.35 : 0.16), tint.opacity(isWrong ? 0.2 : 0.04)],
                                   startPoint: .top, endPoint: .bottom)
                )
            )
            .overlay(shape.strokeBorder(tint.opacity(isWrong ? 0.7 : 0.22), lineWidth: isWrong ? 2 : 1))
            .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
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
