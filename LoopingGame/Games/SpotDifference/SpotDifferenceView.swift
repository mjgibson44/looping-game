import SwiftUI

/// Ring colours. Chosen to spread across hue and luminance (light yellow/white, mid red/green, dark blue/purple)
/// so neighbours stay distinguishable even for most colour-blind players.
enum SpotDifferencePalette {
    static let colors: [Color] = [
        Color(red: 0.90, green: 0.22, blue: 0.21),  // red (mid)
        Color(red: 1.00, green: 0.84, blue: 0.00),  // yellow (light)
        Color(red: 0.12, green: 0.39, blue: 0.84),  // blue (dark-mid)
        Color(red: 0.18, green: 0.69, blue: 0.29),  // green (mid)
        Color(red: 0.42, green: 0.17, blue: 0.62),  // purple (dark)
        Color(red: 0.97, green: 0.97, blue: 0.97),  // white (very light)
    ]
}

struct SpotDifferenceRings: View {
    let combo: SpotDifferenceCombo

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let count = combo.rings.count
            ZStack {
                // Outermost first; each ring is an equal step smaller (3 rings: 1, 0.67, 0.33).
                ForEach(Array(combo.rings.enumerated()), id: \.offset) { index, color in
                    ring(color, size: size * CGFloat(count - index) / CGFloat(count))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func ring(_ color: Int, size: CGFloat) -> some View {
        Circle()
            .fill(SpotDifferencePalette.colors[color])
            .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 0.75))
            .frame(width: size, height: size)
    }
}

struct SpotDifferenceView: View {
    let ctx: MiniGameContext
    @State private var model: SpotDifferenceModel
    @State private var reported = false

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = SpotDifferenceGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: SpotDifferenceModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Find the match") {
            VStack(spacing: 14) {
                SpotDifferenceRings(combo: model.puzzle.target)
                    .frame(width: 64, height: 64)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: Theme.cornerRadius).fill(Theme.surface))

                GeometryReader { proxy in
                    let columns = SpotDifferencePuzzle.columns
                    let rows = SpotDifferencePuzzle.rows
                    let spacing: CGFloat = 4
                    let cell = min(
                        (proxy.size.width - spacing * CGFloat(columns - 1)) / CGFloat(columns),
                        (proxy.size.height - spacing * CGFloat(rows - 1)) / CGFloat(rows)
                    )
                    VStack(spacing: spacing) {
                        ForEach(0..<rows, id: \.self) { row in
                            HStack(spacing: spacing) {
                                ForEach(0..<columns, id: \.self) { column in
                                    cellView(row * columns + column, size: cell)
                                }
                            }
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                }
            }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private func cellView(_ index: Int, size: CGFloat) -> some View {
        let isTapped = model.tappedIndex == index
        return SpotDifferenceRings(combo: model.puzzle.cells[index])
            .padding(size * 0.08)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isTapped ? (model.outcome == .won ? Theme.success : Theme.failure).opacity(0.35) : Theme.surface)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                Haptics.tap()
                model.tap(index)
            }
    }

    private func report(_ outcome: SpotDifferenceModel.Outcome) {
        guard !reported else { return }
        switch outcome {
        case .playing: return
        case .won: reported = true; ctx.finish(.success)
        case .lost: reported = true; ctx.finish(.failure)
        }
    }
}
