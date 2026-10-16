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
                gloss(size: size)
            }
            // One soft drop shadow for the whole disc, so it sits up off its tile.
            .compositingGroup()
            .shadow(color: .black.opacity(0.28), radius: size * 0.04, x: 0, y: size * 0.03)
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

    /// A small, faint specular spot near the top left. It's the same on every disc, so it never
    /// changes how two discs compare, and it's too faint to make any colour look like another.
    private func gloss(size: CGFloat) -> some View {
        let spot = RadialGradient(
            colors: [Color.white.opacity(0.3), Color.white.opacity(0)],
            center: UnitPoint(x: 0.32, y: 0.26),
            startRadius: 0,
            endRadius: size * 0.24
        )
        return Circle()
            .fill(spot)
            .frame(width: size, height: size)
            .allowsHitTesting(false)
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
                            .zIndex(rowHoldsTap(row) ? 1 : 0)
                        }
                    }
                    // A tray behind the board, spilling a few points into the margins so the cells keep their size.
                    .background(SpotDifferenceTray().padding(-6))
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                }
            }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// The combo to find, framed by viewfinder brackets on a softly tinted card.
    private var targetCard: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let halo = RadialGradient(
            colors: [Theme.accent.opacity(0.3), Theme.accent.opacity(0)],
            center: .center, startRadius: 24, endRadius: 40
        )
        let rim = LinearGradient(
            colors: [Theme.accent.opacity(0.75), Color.purple.opacity(0.55)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        let wash = LinearGradient(
            colors: [Theme.accent.opacity(0.12), Color.purple.opacity(0.08)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        return ZStack {
            Circle()
                .fill(halo)
            Self.brackets(side: 80, arm: 18, inset: 2)
                .stroke(Theme.accent.opacity(0.7), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            SpotDifferenceRings(combo: model.puzzle.target)
                .frame(width: 64, height: 64)
        }
        .frame(width: 80, height: 80)
        .padding(.horizontal, 24)
        .background(
            shape
                .fill(Theme.surface)
                .overlay(shape.fill(wash))
                .overlay(shape.strokeBorder(rim, lineWidth: 2))
                .shadow(color: Theme.accent.opacity(0.25), radius: 10, x: 0, y: 4)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Target")
    }

    /// Viewfinder corner brackets around a `side` × `side` square.
    private static func brackets(side: CGFloat, arm: CGFloat, inset: CGFloat) -> Path {
        let lo = inset
        let hi = side - inset
        var path = Path()
        // Top left, top right, bottom right, bottom left.
        path.move(to: CGPoint(x: lo, y: lo + arm))
        path.addLine(to: CGPoint(x: lo, y: lo))
        path.addLine(to: CGPoint(x: lo + arm, y: lo))
        path.move(to: CGPoint(x: hi - arm, y: lo))
        path.addLine(to: CGPoint(x: hi, y: lo))
        path.addLine(to: CGPoint(x: hi, y: lo + arm))
        path.move(to: CGPoint(x: hi, y: hi - arm))
        path.addLine(to: CGPoint(x: hi, y: hi))
        path.addLine(to: CGPoint(x: hi - arm, y: hi))
        path.move(to: CGPoint(x: lo + arm, y: hi))
        path.addLine(to: CGPoint(x: lo, y: hi))
        path.addLine(to: CGPoint(x: lo, y: hi - arm))
        return path
    }

    private func rowHoldsTap(_ row: Int) -> Bool {
        guard let tapped = model.tappedIndex else { return false }
        return tapped / SpotDifferencePuzzle.columns == row
    }

    private func cellView(_ index: Int, size: CGFloat) -> some View {
        let isTapped = model.tappedIndex == index
        let result: Color? = isTapped ? (model.outcome == .won ? Theme.success : Theme.failure) : nil
        return SpotDifferenceRings(combo: model.puzzle.cells[index])
            .padding(size * 0.08)
            .frame(width: size, height: size)
            .background(SpotDifferenceCellBackground(result: result))
            .scaleEffect(isTapped ? 1.08 : 1)
            .zIndex(isTapped ? 1 : 0)
            .animation(.spring(response: 0.25, dampingFraction: 0.55), value: isTapped)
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

// MARK: - Board pieces

/// One cell's tile: a soft raised surface, or a green/red highlight once it's been tapped.
private struct SpotDifferenceCellBackground: View {
    let result: Color?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let isDark = colorScheme == .dark
        let sheen = LinearGradient(
            colors: [Color.white.opacity(isDark ? 0.07 : 0.75), Color.white.opacity(0)],
            startPoint: .top, endPoint: .bottom
        )
        let rim = LinearGradient(
            colors: [Color.white.opacity(isDark ? 0.12 : 0.9), Color.white.opacity(0)],
            startPoint: .top, endPoint: .center
        )
        ZStack {
            shape.fill(Theme.surface)
            shape.fill(sheen)
            shape.strokeBorder(rim, lineWidth: 1)
            if let result {
                shape.fill(result.opacity(0.35))
                shape.strokeBorder(result, lineWidth: 2)
            }
        }
        .shadow(color: shadowColor(isDark: isDark), radius: result == nil ? 1.5 : 6, x: 0, y: result == nil ? 1 : 0)
    }

    private func shadowColor(isDark: Bool) -> Color {
        if let result { return result.opacity(0.5) }
        return Color.black.opacity(isDark ? 0.3 : 0.08)
    }
}

/// The board the cells sit on: a raised surface with a faint blue-purple wash.
private struct SpotDifferenceTray: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let wash = LinearGradient(
            colors: [Theme.accent.opacity(0.12), Color.purple.opacity(0.08)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        shape
            .fill(Theme.surface)
            .overlay(shape.fill(wash))
            .overlay(shape.strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
            .shadow(color: .black.opacity(0.12), radius: 10, x: 0, y: 4)
    }
}
