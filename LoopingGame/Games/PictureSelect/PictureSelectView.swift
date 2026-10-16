import SwiftUI

struct PictureSelectView: View {
    let ctx: MiniGameContext
    @State private var model: PictureSelectModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = PictureSelectGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: PictureSelectModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: model.puzzle.rule.phrase) {
            GeometryReader { proxy in
                let columns = model.puzzle.columns
                let rows = rowsOfTiles
                let spacing: CGFloat = 10
                let side = min(
                    (proxy.size.width - spacing * CGFloat(columns - 1)) / CGFloat(columns),
                    (proxy.size.height - spacing * CGFloat(rows.count - 1)) / CGFloat(rows.count),
                    150
                )
                VStack(spacing: spacing) {
                    ForEach(rows.indices, id: \.self) { row in
                        HStack(spacing: spacing) {
                            ForEach(rows[row], id: \.self) { tile in
                                tileView(tile, side: side)
                            }
                        }
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// Tile indices split into rows; a short last row is centred.
    private var rowsOfTiles: [[Int]] {
        let columns = model.puzzle.columns
        return stride(from: 0, to: model.puzzle.tiles.count, by: columns).map { start in
            Array(start..<min(start + columns, model.puzzle.tiles.count))
        }
    }

    private func tileView(_ tile: Int, side: CGFloat) -> some View {
        let item = model.puzzle.tiles[tile]
        let isSelected = model.selected.contains(tile)
        let isWrong = model.wrongTile == tile

        return PictureSelectTile(emoji: item.emoji, side: side, isSelected: isSelected, isWrong: isWrong)
            .overlay(alignment: .topTrailing) { badge(for: tile, isSelected: isSelected) }
            .animation(.spring(response: 0.3, dampingFraction: 0.55), value: isSelected)
            .contentShape(Rectangle())
            .onTapGesture {
                Haptics.tap()
                model.tap(tile)
            }
            .accessibilityLabel(item.name)
            .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func badge(for tile: Int, isSelected: Bool) -> some View {
        if case .order = model.puzzle.goal, let number = model.orderNumber(of: tile) {
            PictureSelectBadge {
                Text("\(number)")
                    .font(.system(.headline, design: .rounded).weight(.heavy))
            }
            .transition(.scale(scale: 0.3).combined(with: .opacity))
        } else if isSelected {
            PictureSelectBadge {
                Image(systemName: "checkmark")
                    .font(.system(size: 14, weight: .heavy))
            }
            .transition(.scale(scale: 0.3).combined(with: .opacity))
        }
    }

    private func report(_ outcome: PictureSelectModel.Outcome) {
        guard !reported else { return }
        switch outcome {
        case .playing: return
        case .won: reported = true; ctx.finish(.success)
        case .lost: reported = true; ctx.finish(.failure)
        }
    }
}

// MARK: - Tile

/// A picture card: a soft gradient face with a glossy rim and shadow. Glows green when picked,
/// and turns red and shakes when it was the wrong one.
private struct PictureSelectTile: View {
    let emoji: String
    let side: CGFloat
    let isSelected: Bool
    let isWrong: Bool
    @Environment(\.colorScheme) private var colorScheme

    private static let shake: [CGFloat] = [0, -8, 7, -5, 3, 0]

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
        Text(emoji)
            .font(.system(size: side * 0.55))
            .minimumScaleFactor(0.5)
            .shadow(color: .black.opacity(0.18), radius: 3, x: 0, y: 2)
            .padding(4)
            .frame(width: side, height: side)
            .background(cardBackground(shape))
            .overlay(shape.strokeBorder(strokeColor, lineWidth: 3))
            .scaleEffect(isSelected ? 0.96 : 1)
            .phaseAnimator([0, 1, 2, 3, 4, 5], trigger: isWrong) { content, phase in
                content.offset(x: Self.shake[phase])
            } animation: { _ in
                Animation.linear(duration: 0.06)
            }
    }

    private func cardBackground(_ shape: RoundedRectangle) -> some View {
        let gloss = LinearGradient(
            colors: [Color.white.opacity(isDark ? 0.14 : 0.9), Color.white.opacity(0)],
            startPoint: .top, endPoint: .center
        )
        return shape
            .fill(Theme.surface)
            .overlay(shape.fill(LinearGradient(colors: faceColors, startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(gloss, lineWidth: 1))
            .shadow(color: shadowColor, radius: 8, x: 0, y: 4)
    }

    private var faceColors: [Color] {
        if isWrong { return [Theme.failure.opacity(0.38), Theme.failure.opacity(0.22)] }
        if isSelected { return [Theme.success.opacity(0.32), Theme.success.opacity(0.18)] }
        return isDark
            ? [Color.white.opacity(0.07), Color.white.opacity(0)]
            : [Color.white.opacity(0.9), Color.white.opacity(0.2)]
    }

    private var strokeColor: Color {
        if isWrong { return Theme.failure }
        if isSelected { return Theme.success }
        return Color.clear
    }

    private var shadowColor: Color {
        if isWrong { return Theme.failure.opacity(0.45) }
        if isSelected { return Theme.success.opacity(0.35) }
        return Color.black.opacity(isDark ? 0.4 : 0.10)
    }
}

/// A small green coin in the tile's corner, holding a checkmark or an order number.
private struct PictureSelectBadge<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .foregroundStyle(Color.white)
            .shadow(color: .black.opacity(0.2), radius: 1, x: 0, y: 1)
            .frame(width: 30, height: 30)
            .background(Circle().fill(Theme.success.deepGradient))
            .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
            .shadow(color: Theme.success.opacity(0.5), radius: 4, x: 0, y: 2)
            .padding(6)
    }
}
