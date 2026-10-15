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
                    Text(Self.format(model.puzzle.target, signed: false))
                        .font(.system(size: 76, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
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
        let tint = value >= 0 ? Theme.accent : Theme.warning
        return Button {
            Haptics.tap()
            model.toggle(index)
        } label: {
            Text(Self.format(value, signed: true))
                // Sized so three characters ("−18") fit comfortably, even in a 4×4 grid on an SE.
                .font(.system(size: size * 0.34, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(isSelected ? Color.white : tint)
                .frame(width: size, height: size)
                .background(
                    RoundedRectangle(cornerRadius: Theme.cornerRadius)
                        .fill(isSelected ? tint : tint.opacity(0.12))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.cornerRadius)
                        .stroke(tint.opacity(isSelected ? 0 : 0.35), lineWidth: 2)
                )
                .scaleEffect(isSelected ? 0.94 : 1)
                .animation(.easeOut(duration: 0.1), value: isSelected)
        }
        .buttonStyle(.plain)
        .disabled(model.outcome != .playing)
    }

    /// Uses a real minus sign so negatives read clearly.
    static func format(_ value: Int, signed: Bool) -> String {
        if value < 0 { return "\u{2212}\(-value)" }
        return signed ? "+\(value)" : "\(value)"
    }
}
