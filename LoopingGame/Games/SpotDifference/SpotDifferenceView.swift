import SwiftUI
import UIKit

/// Four ring colours, chosen to stay far apart with any common colour blindness and in both
/// appearances: ink plus vermillion, sky blue and a deep yellow from the Okabe–Ito set. There is no
/// red/green pair, the three colours sit on the blue/orange/yellow axes that every kind of colour
/// vision keeps apart, and each colour has its own brightness. Ink is black in light mode and white
/// in dark mode, so the yellow is deepened to stay clearly darker than white there.
enum SpotDifferencePalette {
    static let colors: [Color] = [
        Theme.ink,
        dynamic(light: (0.84, 0.37, 0.0), dark: (0.92, 0.42, 0.06)),
        dynamic(light: (0.30, 0.66, 0.88), dark: (0.34, 0.71, 0.91)),
        dynamic(light: (0.92, 0.76, 0.10), dark: (0.90, 0.72, 0.08)),
    ]

    private static func dynamic(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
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
                    let side = size * CGFloat(count - index) / CGFloat(count)
                    Circle()
                        .fill(SpotDifferencePalette.colors[color])
                        // A thin gap between rings, so each ring's edge reads without relying on colour.
                        .overlay(Circle().strokeBorder(Theme.background, lineWidth: 1.5))
                        .frame(width: side, height: side)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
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
                targetCard

                GeometryReader { proxy in
                    let columns = model.puzzle.columns
                    let rows = model.puzzle.rows
                    let spacing: CGFloat = columns <= 5 ? 8 : 4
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
                    // The play area behind the board, spilling a few points into the margins so the cells keep their size.
                    .background(
                        RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                            .fill(Theme.surface)
                            .padding(-6)
                    )
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                }
            }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// The combo to find, on its own flat card.
    private var targetCard: some View {
        SpotDifferenceRings(combo: model.puzzle.target)
            .frame(width: 64, height: 64)
            .frame(width: 80, height: 80)
            .padding(.horizontal, 24)
            .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.surface))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Target")
    }

    private func cellView(_ index: Int, size: CGFloat) -> some View {
        let isTapped = model.tappedIndex == index
        let fill: Color = isTapped
            ? (model.outcome == .won ? Theme.success : Theme.failure).opacity(0.4)
            : Theme.surfaceStrong
        return SpotDifferenceRings(combo: model.puzzle.cells[index])
            .padding(size * 0.08)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(fill))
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
