import SwiftUI

struct NumberOrderView: View {
    let ctx: MiniGameContext
    @State private var model: NumberOrderModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = NumberOrderGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: NumberOrderModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: model.puzzle.ascending ? "Smallest to largest" : "Largest to smallest") {
            VStack(spacing: 12) {
                progress
                    .miniGamePlayArea()
                // No card: the numbers spread over all the space left, out to the screen's sides and
                // down to the bottom.
                GeometryReader { proxy in
                    let field = Field(size: proxy.size)
                    Canvas { context, _ in draw(in: &context, field: field) }
                        .contentShape(Rectangle())
                        #if os(iOS)
                        .onTapGesture(coordinateSpace: .local) { location in
                            Haptics.tap()
                            model.tap(atX: location.x / field.scaleX, y: location.y / field.scaleY)
                        }
                        #endif
                        #if os(tvOS)
                        // On the TV a remote's highlight moves between the numbers still to tap.
                        .overlay {
                            let r = CGFloat(NumberOrderPuzzle.radius) * field.shapeScale
                            ForEach(model.items.filter(\.isActive)) { item in
                                Color.clear
                                    .frame(width: r * 2, height: r * 2)
                                    .remoteTarget(cornerRadius: r) {
                                        Haptics.tap()
                                        model.tap(item: item.id)
                                    }
                                    .position(x: item.x * field.scaleX, y: item.y * field.scaleY)
                            }
                        }
                        #endif
                }
                .miniGameEdgeToEdge()
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in model.step(dt: dt) }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// The numbers tapped so far, in order, with a slot for each one still to go.
    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(0..<model.puzzle.count, id: \.self) { index in
                progressSlot(index)
                    .frame(height: 32)
            }
        }
    }

    /// Filled slots turn green with the number; the next slot to fill is tinted with the accent.
    private func progressSlot(_ index: Int) -> some View {
        let isFilled = index < model.tapped.count
        let isNext = index == model.tapped.count && model.outcome == .playing
        let fill: Color = isFilled ? Theme.success : isNext ? Theme.accent.opacity(0.25) : Theme.surfaceStrong
        return ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fill)
            if isFilled {
                Text(model.items[model.tapped[index]].value.text)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(Theme.background)
                    .padding(.horizontal, 2)
            }
        }
    }

    /// The puzzle's field stretched over the whole space: positions scale on each axis separately,
    /// so the numbers spread out to fill it, while the shapes keep the smaller scale and stay round.
    /// Items sit at least a radius from the field's edges, so no shape is ever cut off.
    struct Field {
        let scaleX: CGFloat
        let scaleY: CGFloat
        var shapeScale: CGFloat { min(scaleX, scaleY) }

        init(size: CGSize) {
            scaleX = size.width / NumberOrderPuzzle.width
            scaleY = size.height / NumberOrderPuzzle.height
        }
    }

    private func report(_ outcome: NumberOrderModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if outcome == .lost { Haptics.thud() }
        Task {
            try? await Task.sleep(for: .milliseconds(outcome == .lost ? 450 : 150))
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }

    // MARK: Drawing

    private func draw(in context: inout GraphicsContext, field: Field) {
        guard field.scaleX > 0, field.scaleY > 0 else { return }

        for item in model.items {
            var pop = 0.0
            if let tappedAt = item.tappedAt {
                pop = (model.time - tappedAt) / NumberOrderModel.popDuration
                if pop >= 1 { continue }
            }
            let center = CGPoint(x: item.x * field.scaleX, y: item.y * field.scaleY)
            let r = CGFloat(NumberOrderPuzzle.radius) * field.shapeScale * CGFloat(1 + 0.3 * pop)
            // Numbers to read are ink; a correct tap turns vermillion as it fades, a wrong one red.
            let fill: Color = item.id == model.wrongItem ? Theme.failure : item.tappedAt != nil ? Theme.accent : Theme.ink
            var layer = context
            layer.opacity = 1 - pop
            layer.fill(Self.shapePath(item.shape, center: center, radius: r), with: .color(fill))
            drawLabel(item.value, in: &layer, center: center, radius: r)
        }
    }

    private func drawLabel(_ value: NumberOrderValue, in context: inout GraphicsContext, center: CGPoint, radius r: CGFloat) {
        func label(_ string: String, size: CGFloat) -> Text {
            Text(string)
                .font(.system(size: size, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.background)
        }
        if value.style == .fraction {
            // Stacked: numerator over a bar over the denominator, with the sign to the left.
            let size = r * 0.48
            let offsetX: CGFloat = value.isNegative ? r * 0.14 : 0
            let x = center.x + offsetX
            context.draw(label("\(abs(value.numerator))", size: size), at: CGPoint(x: x, y: center.y - r * 0.3))
            context.draw(label("\(value.denominator)", size: size), at: CGPoint(x: x, y: center.y + r * 0.32))
            var bar = Path()
            bar.move(to: CGPoint(x: x - r * 0.28, y: center.y))
            bar.addLine(to: CGPoint(x: x + r * 0.28, y: center.y))
            context.stroke(bar, with: .color(Theme.background), style: StrokeStyle(lineWidth: max(2, r * 0.07), lineCap: .round))
            if value.isNegative {
                context.draw(label("−", size: size), at: CGPoint(x: x - r * 0.52, y: center.y))
            }
        } else {
            let text = value.text
            let size = r * (text.count <= 2 ? 0.8 : text.count == 3 ? 0.64 : 0.52)
            context.draw(label(text, size: size), at: center)
        }
    }

    /// Circle, rounded square, hexagon or pill, all sized to sit inside the collision circle.
    private static func shapePath(_ index: Int, center c: CGPoint, radius r: CGFloat) -> Path {
        switch index % NumberOrderPuzzle.shapeCount {
        case 0:
            return Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        case 1:
            let side = r * 1.7
            return Path(roundedRect: CGRect(x: c.x - side / 2, y: c.y - side / 2, width: side, height: side),
                        cornerRadius: r * 0.3)
        case 2:
            var path = Path()
            for k in 0..<6 {
                let a = Double(k) / 6 * 2 * Double.pi
                let p = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
                if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
            return path
        default:
            let rect = CGRect(x: c.x - r, y: c.y - r * 0.72, width: 2 * r, height: r * 1.44)
            return Path(roundedRect: rect, cornerRadius: r * 0.72)
        }
    }
}
