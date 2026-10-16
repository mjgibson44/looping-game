import SwiftUI

struct NumberOrderView: View {
    let ctx: MiniGameContext
    @State private var model: NumberOrderModel
    @State private var reported = false
    @Environment(\.colorScheme) private var colorScheme

    private static let colors: [Color] = [Theme.accent, .purple, .teal, Theme.warning, .pink, .indigo]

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
                GeometryReader { proxy in
                    let field = fieldRect(in: proxy.size)
                    Canvas { context, _ in draw(in: &context, field: field) }
                        .contentShape(Rectangle())
                        .onTapGesture(coordinateSpace: .local) { location in
                            let scale = field.width / NumberOrderPuzzle.width
                            Haptics.tap()
                            model.tap(atX: (location.x - field.minX) / scale, y: (location.y - field.minY) / scale)
                        }
                }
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

    private func progressSlot(_ index: Int) -> some View {
        let isFilled = index < model.tapped.count
        let isNext = index == model.tapped.count && model.outcome == .playing
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let border: Color = isNext ? Theme.accent.opacity(0.7) : Theme.mutedInk.opacity(isFilled ? 0 : 0.18)
        return ZStack {
            shape
                .fill(isFilled ? AnyShapeStyle(Theme.success.deepGradient) : AnyShapeStyle(Theme.surface))
                .overlay(shape.strokeBorder(border, lineWidth: isNext ? 1.5 : 1))
                .shadow(color: isFilled ? Theme.success.opacity(0.3) : Color.clear, radius: 3, y: 2)
            if isFilled {
                Text(model.items[model.tapped[index]].value.text)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 2)
            }
        }
    }

    private func fieldRect(in size: CGSize) -> CGRect {
        let scale = min(size.width / NumberOrderPuzzle.width, size.height / NumberOrderPuzzle.height)
        let w = NumberOrderPuzzle.width * scale, h = NumberOrderPuzzle.height * scale
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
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

    private func draw(in context: inout GraphicsContext, field: CGRect) {
        // An empty field would make the dot grid's row count NaN (an Int conversion trap).
        guard field.width > 0, field.height > 0 else { return }
        let scale = field.width / NumberOrderPuzzle.width
        let baseRadius = CGFloat(NumberOrderPuzzle.radius) * scale
        drawField(&context, field: field)

        // Soft shadows first, so no shadow ever lands on top of another shape.
        for item in model.items where item.isActive {
            let center = CGPoint(x: field.minX + item.x * scale, y: field.minY + item.y * scale)
            softEllipse(&context, center: CGPoint(x: center.x + baseRadius * 0.06, y: center.y + baseRadius * 0.22),
                        width: baseRadius * 2.5, height: baseRadius * 2.1,
                        color: Color.black.opacity(isDark ? 0.45 : 0.2))
        }

        for item in model.items {
            var pop = 0.0
            if let tappedAt = item.tappedAt {
                pop = (model.time - tappedAt) / NumberOrderModel.popDuration
                if pop >= 1 { continue }
            }
            let center = CGPoint(x: field.minX + item.x * scale, y: field.minY + item.y * scale)
            let r = baseRadius * CGFloat(1 + 0.3 * pop)
            let isWrong = item.id == model.wrongItem
            let fill = isWrong ? Theme.failure : Self.colors[item.color % Self.colors.count]
            if pop > 0 {
                drawBurst(&context, center: center, radius: baseRadius, color: fill, progress: pop, seed: item.id)
            }
            var layer = context
            layer.opacity = 1 - pop
            let shape = Self.shapePath(item.shape, center: center, radius: r)
            drawGlossy(shape, in: &layer, center: center, radius: r, color: fill)
            if isWrong {
                let halo = r * 1.32
                layer.stroke(Path(ellipseIn: CGRect(x: center.x - halo, y: center.y - halo, width: halo * 2, height: halo * 2)),
                             with: .color(Theme.failure.opacity(0.45)), lineWidth: 3)
                layer.stroke(shape, with: .color(Theme.ink), lineWidth: 3)
            }
            drawLabel(item.value, in: &layer, center: center, radius: r)
        }
    }

    private var isDark: Bool { colorScheme == .dark }

    /// A cool gradient field with a faint dot grid, a soft glow and a hairline rim.
    private func drawField(_ context: inout GraphicsContext, field: CGRect) {
        let shape = Path(roundedRect: field, cornerRadius: Theme.cornerRadius, style: .continuous)
        let top = isDark ? Color(red: 0.14, green: 0.16, blue: 0.26) : Color(red: 0.94, green: 0.96, blue: 1.0)
        let bottom = isDark ? Color(red: 0.08, green: 0.09, blue: 0.16) : Color(red: 0.85, green: 0.88, blue: 0.98)
        context.fill(shape, with: .linearGradient(Gradient(colors: [top, bottom]),
                                                  startPoint: CGPoint(x: field.midX, y: field.minY),
                                                  endPoint: CGPoint(x: field.midX, y: field.maxY)))

        var glow = context
        glow.clip(to: shape)
        let glowRadius = field.width * 0.8
        glow.fill(Path(ellipseIn: CGRect(x: field.minX - glowRadius * 0.5, y: field.minY - glowRadius * 0.5,
                                         width: glowRadius * 1.6, height: glowRadius * 1.6)),
                  with: .radialGradient(Gradient(colors: [Color.purple.opacity(isDark ? 0.22 : 0.12), Color.purple.opacity(0)]),
                                        center: CGPoint(x: field.minX + glowRadius * 0.3, y: field.minY + glowRadius * 0.3),
                                        startRadius: 0, endRadius: glowRadius))

        // One path for every dot, so the grid costs a single fill.
        let spacing = field.width / 10
        let dot: CGFloat = max(1, field.width * 0.004)
        let rows = Int((field.height / spacing).rounded(.down))
        var dots = Path()
        for row in 1..<max(rows, 2) {
            for column in 1..<10 {
                let x = field.minX + CGFloat(column) * spacing
                let y = field.minY + CGFloat(row) * spacing
                dots.addEllipse(in: CGRect(x: x - dot, y: y - dot, width: dot * 2, height: dot * 2))
            }
        }
        context.fill(dots, with: .color(isDark ? Color.white.opacity(0.07) : Color.indigo.opacity(0.09)))
        context.stroke(shape, with: .color(isDark ? Color.white.opacity(0.08) : Color.white.opacity(0.8)), lineWidth: 1)
    }

    /// A shape lit from above: a gradient body, a glossy highlight across the top and a thin rim.
    private func drawGlossy(_ shape: Path, in context: inout GraphicsContext, center: CGPoint, radius r: CGFloat,
                            color: Color) {
        let light = color.mix(with: .white, by: 0.2)
        context.fill(shape, with: .linearGradient(Gradient(colors: [light, color, color.deepened()]),
                                                  startPoint: CGPoint(x: center.x, y: center.y - r),
                                                  endPoint: CGPoint(x: center.x, y: center.y + r)))
        var gloss = context
        gloss.clip(to: shape)
        let glossRect = CGRect(x: center.x - r * 0.8, y: center.y - r * 1.1, width: r * 1.6, height: r * 0.85)
        gloss.fill(Path(ellipseIn: glossRect),
                   with: .linearGradient(Gradient(colors: [Color.white.opacity(0.45), Color.white.opacity(0)]),
                                         startPoint: CGPoint(x: center.x, y: glossRect.minY),
                                         endPoint: CGPoint(x: center.x, y: glossRect.maxY)))
        context.stroke(shape, with: .color(Color.white.opacity(0.35)), lineWidth: 1)
    }

    /// A tapped shape pops: an expanding ring and a spray of sparks, on the game clock.
    private func drawBurst(_ context: inout GraphicsContext, center: CGPoint, radius r: CGFloat, color: Color,
                           progress: Double, seed: Int) {
        let t = CGFloat(min(max(progress, 0), 1))
        let eased = 1 - (1 - t) * (1 - t)
        let fade = Double(1 - t)
        let ringRadius = r * (1 + 0.9 * eased)
        context.stroke(Path(ellipseIn: CGRect(x: center.x - ringRadius, y: center.y - ringRadius,
                                              width: ringRadius * 2, height: ringRadius * 2)),
                       with: .color(color.opacity(0.8 * fade)), lineWidth: max(1, r * 0.16 * (1 - t)))

        let sparkColor = color.mix(with: .white, by: 0.35)
        let count = 8
        var sparks = Path()
        for k in 0..<count {
            let angle = (Double(k) + 0.5 * Double(seed % 2)) / Double(count) * 2 * Double.pi
            let distance = r * (0.9 + 1.2 * eased)
            let size = r * 0.11 * (1 - t * 0.7)
            let p = CGPoint(x: center.x + CGFloat(cos(angle)) * distance, y: center.y + CGFloat(sin(angle)) * distance)
            sparks.addEllipse(in: CGRect(x: p.x - size, y: p.y - size, width: size * 2, height: size * 2))
        }
        context.fill(sparks, with: .color(sparkColor.opacity(fade)))
    }

    /// An ellipse that fades from `color` at the centre to clear at the rim.
    private func softEllipse(_ context: inout GraphicsContext, center: CGPoint, width: CGFloat, height: CGFloat,
                             color: Color) {
        guard width > 0, height > 0 else { return }
        var layer = context
        layer.translateBy(x: center.x, y: center.y)
        layer.scaleBy(x: 1, y: height / width)
        let r = width / 2
        layer.fill(
            Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
            with: .radialGradient(Gradient(colors: [color, color.opacity(0)]),
                                  center: .zero, startRadius: 0, endRadius: r)
        )
    }

    private func drawLabel(_ value: NumberOrderValue, in context: inout GraphicsContext, center: CGPoint, radius r: CGFloat) {
        func label(_ string: String, size: CGFloat) -> Text {
            Text(string)
                .font(.system(size: size, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.white)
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
            context.stroke(bar, with: .color(.white), style: StrokeStyle(lineWidth: max(2, r * 0.07), lineCap: .round))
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
