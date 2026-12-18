import SwiftUI

struct GridMathView: View {
    let ctx: MiniGameContext
    @State private var model: GridMathModel
    @State private var reported = false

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
                        .miniGamePlayArea()
                    grid(side: side)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// The target number on a flat panel.
    private var targetBadge: some View {
        HStack(spacing: 10) {
            Image(systemName: "equal")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Theme.mutedInk)
            Text("\(model.puzzle.target)")
                .font(.system(size: 64, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 28)
        .frame(minWidth: 170)
        .frame(height: 84)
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
                text: "\(value)",
                isSelected: isSelected,
                isWrong: model.wrongCell == index,
                size: size
            )
        }
        .buttonStyle(GridMathPressStyle())
        .disabled(model.outcome != .playing)
        .remoteTarget(isEnabled: model.outcome == .playing) {
            Haptics.tap()
            model.toggle(index)
        }
    }

    private func report(_ outcome: GridMathModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        if outcome == .won {
            ctx.finish(.success)
            return
        }
        Haptics.thud()
        Task {
            // Long enough to see which tap couldn't be part of an answer.
            try? await Task.sleep(for: .milliseconds(700))
            ctx.finish(.failure)
        }
    }

}

// MARK: - Tile

/// A flat tile: empty until selected, then filled with the accent; red when it lost the round.
private struct GridMathTile: View {
    let text: String
    let isSelected: Bool
    let isWrong: Bool
    let size: CGFloat

    private var fill: Color {
        if isWrong { return Theme.failure }
        return isSelected ? Theme.accent : Theme.surfaceStrong
    }

    var body: some View {
        Text(text)
            // Sized so two digits fit comfortably, even in a 4×4 grid on an SE.
            .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(isSelected || isWrong ? Theme.background : Theme.ink)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                    .fill(fill)
            )
            .animation(.easeOut(duration: 0.12), value: fill)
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
