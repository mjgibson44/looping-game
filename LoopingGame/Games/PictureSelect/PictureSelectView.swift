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
        let fill: Color = isWrong ? Theme.failure.opacity(0.3) : isSelected ? Theme.success.opacity(0.25) : Theme.surface
        let stroke: Color = isWrong ? Theme.failure : isSelected ? Theme.success : .clear

        return Text(item.emoji)
            .font(.system(size: side * 0.55))
            .minimumScaleFactor(0.5)
        .padding(4)
        .frame(width: side, height: side)
        .background(RoundedRectangle(cornerRadius: Theme.cornerRadius).fill(fill))
        .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius).stroke(stroke, lineWidth: 3))
        .overlay(alignment: .topTrailing) { badge(for: tile, isSelected: isSelected) }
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
            Text("\(number)")
                .font(.headline.weight(.heavy))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Theme.success))
                .padding(6)
        } else if isSelected {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(Theme.success)
                .padding(6)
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
