import SwiftUI

struct GridMathView: View {
    let ctx: MiniGameContext
    @State private var model: GridMathModel

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: GridMathModel(puzzle: GridMathGenerator.generate(difficulty: ctx.difficulty, rng: &rng)))
    }

    var body: some View {
        MiniGameScaffold(headline: "Make the number") {
            GeometryReader { proxy in
                let targetHeight: CGFloat = 96
                let side = max(0, min(proxy.size.width, proxy.size.height - targetHeight - 16))
                VStack(spacing: 16) {
                    Spacer(minLength: 0)
                    targetBadge
                        .frame(height: targetHeight)
                    grid(side: side)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .onChange(of: model.outcome) { _, outcome in
            if outcome == .won { ctx.finish(.success) }
        }
    }

    /// The target in a bold, glossy badge.
    private var targetBadge: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return HStack(spacing: 10) {
            Image(systemName: "equal")
                .font(.system(size: 28, weight: .black))
                .foregroundStyle(Color.white.opacity(0.7))
            Text(Self.format(model.puzzle.target, signed: false))
                .font(.system(size: 64, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(Color.white)
                .shadow(color: .black.opacity(0.25), radius: 2, x: 0, y: 2)
        }
        .padding(.horizontal, 28)
        .frame(minWidth: 170)
        .frame(height: 84)
        .background(
            shape
                .fill(GridMathStyle.badgeGradient)
                .overlay(
                    // A soft highlight across the top for a glossy look.
                    shape
                        .fill(LinearGradient(colors: [Color.white.opacity(0.32), Color.white.opacity(0)], startPoint: .top, endPoint: .center))
                        .padding(3)
                )
                .overlay(shape.strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
                .shadow(color: GridMathStyle.badgeGlow.opacity(0.45), radius: 12, x: 0, y: 5)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Target \(model.puzzle.target)")
    }

    private func grid(side: CGFloat) -> some View {
        let n = model.puzzle.size
        let spacing: CGFloat = n >= 4 ? 8 : 10
        let cell = max(0, (side - spacing * CGFloat(n - 1)) / CGFloat(n))
        return Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
            ForEach(0..<n, id: \.self) { row in
                GridRow {
                    ForEach(0..<n, id: \.self) { col in
                        cellView(index: row * n + col, size: cell)
                    }
                }
            }
        }
        .frame(width: side, height: side)
    }

    private func cellView(index: Int, size: CGFloat) -> some View {
        let value = model.puzzle.values[index]
        let isSelected = model.selected.contains(index)
        return Button {
            Haptics.tap()
            model.toggle(index)
        } label: {
            GridMathTile(
                text: Self.format(value, signed: true),
                isPositive: value >= 0,
                isSelected: isSelected,
                size: size
            )
        }
        .buttonStyle(GridMathPressStyle())
        .disabled(model.outcome != .playing)
    }

    /// Uses a real minus sign so negatives read clearly.
    static func format(_ value: Int, signed: Bool) -> String {
        if value < 0 { return "\u{2212}\(-value)" }
        return signed ? "+\(value)" : "\(value)"
    }
}

// MARK: - Tile

/// A raised tile: blue for plus, orange for minus. Selecting it presses it in and lights it up.
private struct GridMathTile: View {
    let text: String
    let isPositive: Bool
    let isSelected: Bool
    let size: CGFloat

    private var tint: Color { isPositive ? Theme.accent : Theme.warning }
    /// How far the face stands above its base.
    private var depth: CGFloat { max(3, size * 0.05) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
        let sink: CGFloat = isSelected ? depth - 1 : 0
        let sideColor: Color = tint.mix(with: .black, by: isSelected ? 0.4 : 0.15).opacity(isSelected ? 1 : 0.55)
        ZStack(alignment: .top) {
            // The tile's side, showing below the face.
            shape.fill(sideColor)
            face(shape)
                .frame(height: max(0, size - depth))
                .offset(y: sink)
        }
        .frame(width: size, height: size)
        .shadow(
            color: isSelected ? tint.opacity(0.55) : Color.black.opacity(0.12),
            radius: isSelected ? 10 : 4,
            x: 0, y: isSelected ? 0 : 3
        )
        .animation(.spring(response: 0.22, dampingFraction: 0.6), value: isSelected)
    }

    private func face(_ shape: RoundedRectangle) -> some View {
        let fill: AnyShapeStyle = isSelected
            ? AnyShapeStyle(tint.deepGradient)
            : AnyShapeStyle(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.10)], startPoint: .top, endPoint: .bottom))
        let rim: Color = isSelected ? Color.white.opacity(0.35) : tint.opacity(0.35)
        let highlight = LinearGradient(
            colors: [Color.white.opacity(isSelected ? 0.45 : 0.5), Color.white.opacity(0)],
            startPoint: .top, endPoint: .center
        )
        return Text(text)
            // Sized so three characters ("−18") fit comfortably, even in a 4×4 grid on an SE.
            .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(isSelected ? Color.white : tint)
            .shadow(color: .black.opacity(isSelected ? 0.2 : 0), radius: 1, x: 0, y: 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                shape
                    .fill(Theme.surface)
                    .overlay(shape.fill(fill))
                    .overlay(shape.strokeBorder(rim, lineWidth: 1.5))
                    .overlay(shape.strokeBorder(highlight, lineWidth: 1))
            )
    }
}

/// A quick squeeze while a finger is down.
private struct GridMathPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.18, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

// MARK: - Style

private enum GridMathStyle {
    static let badgeGlow = Color.purple

    static let badgeGradient = LinearGradient(
        colors: [Color(red: 0.45, green: 0.38, blue: 1.0), Color(red: 0.62, green: 0.22, blue: 0.85)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
}
