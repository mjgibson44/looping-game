import SwiftUI

struct SnakeView: View {
    let ctx: MiniGameContext
    @State private var model: SnakeModel
    @State private var reported = false

    private static let padHeight: CGFloat = 110

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = SnakeGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: SnakeModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Collect everything") {
            VStack(spacing: 10) {
                progress
                GeometryReader { proxy in
                    let cell = floor(min(proxy.size.width, proxy.size.height) / CGFloat(SnakePuzzle.size))
                    board(cell: cell)
                        .frame(width: cell * CGFloat(SnakePuzzle.size), height: cell * CGFloat(SnakePuzzle.size))
                        .frame(width: proxy.size.width, height: proxy.size.height)
                }
                .contentShape(Rectangle())
                .snakeSwipes { model.turn($0) }
                SnakeSwipePad { model.turn($0) }
                    .frame(height: Self.padHeight)
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in
            let eaten = model.collected.count
            model.step(dt: dt)
            if model.collected.count != eaten { Haptics.tap() }
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    private var progress: some View {
        HStack(spacing: 8) {
            ForEach(0..<model.puzzle.itemsToCollect, id: \.self) { index in
                if index < model.collected.count {
                    Self.icon(model.collected[index])
                        .font(.system(size: 14, weight: .bold))
                        .frame(width: 18, height: 18)
                } else {
                    Circle()
                        .stroke(Theme.surfaceStrong, lineWidth: 2)
                        .frame(width: 14, height: 14)
                        .frame(width: 18, height: 18)
                }
            }
        }
    }

    private func board(cell: CGFloat) -> some View {
        let size = SnakePuzzle.size
        return ZStack(alignment: .topLeading) {
            Canvas { context, canvasSize in
                func rect(_ c: SnakeCell, inset: CGFloat) -> CGRect {
                    CGRect(x: CGFloat(c.x) * cell, y: CGFloat(c.y) * cell, width: cell, height: cell)
                        .insetBy(dx: inset, dy: inset)
                }
                context.fill(
                    Path(roundedRect: CGRect(origin: .zero, size: canvasSize), cornerRadius: 8),
                    with: .color(Theme.surface)
                )
                for obstacle in model.puzzle.obstacles {
                    context.fill(Path(roundedRect: rect(obstacle, inset: 1), cornerRadius: cell * 0.15), with: .color(Color.gray.opacity(0.7)))
                }
                for (index, segment) in model.body.enumerated().reversed() {
                    let color = index == 0 ? Color.green : Color.green.opacity(0.65)
                    context.fill(Path(roundedRect: rect(segment, inset: cell * 0.08), cornerRadius: cell * 0.3), with: .color(color))
                }
                if let crash = model.crashCell, SnakePuzzle.inBounds(crash) {
                    context.fill(Path(roundedRect: rect(crash, inset: cell * 0.08), cornerRadius: cell * 0.3), with: .color(Theme.failure.opacity(0.8)))
                }
            }
            .overlay {
                if model.outcome == .lost {
                    RoundedRectangle(cornerRadius: 8).stroke(Theme.failure, lineWidth: 3)
                }
            }

            ForEach(Array(model.items.enumerated()), id: \.offset) { _, item in
                Self.icon(item.kind)
                    .font(.system(size: cell * 0.62, weight: .bold))
                    .frame(width: cell, height: cell)
                    .offset(x: CGFloat(item.cell.x) * cell, y: CGFloat(item.cell.y) * cell)
            }
        }
        .frame(width: cell * CGFloat(size), height: cell * CGFloat(size), alignment: .topLeading)
    }

    static func icon(_ kind: SnakeItemKind) -> some View {
        let (symbol, color): (String, Color) = switch kind {
        case .apple: ("circle.fill", .red)
        case .star: ("star.fill", .orange)
        case .diamond: ("diamond.fill", .blue)
        case .heart: ("heart.fill", .pink)
        }
        return Image(systemName: symbol).foregroundStyle(color)
    }

    private func report(_ outcome: SnakeModel.Outcome) {
        guard !reported, outcome != .playing else { return }
        reported = true
        let result: MiniGameResult = outcome == .won ? .success : .failure
        if result == .failure { Haptics.thud() }
        Task {
            try? await Task.sleep(for: .seconds(0.4))
            ctx.finish(result)
        }
    }
}

/// Swipe area below the board. The board itself also accepts swipes; this pad is a roomier target.
private struct SnakeSwipePad: View {
    let onSwipe: (SnakeDirection) -> Void

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.cornerRadius)
            .fill(Theme.surface)
            .overlay {
                ZStack {
                    Image(systemName: "chevron.up").frame(maxHeight: .infinity, alignment: .top)
                    Image(systemName: "chevron.down").frame(maxHeight: .infinity, alignment: .bottom)
                    Image(systemName: "chevron.left").frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").frame(maxWidth: .infinity, alignment: .trailing)
                    Image(systemName: "hand.point.up.left").font(.title2)
                }
                .font(.headline)
                .foregroundStyle(Theme.mutedInk.opacity(0.6))
                .padding(12)
            }
            .contentShape(Rectangle())
            .snakeSwipes(onSwipe)
    }
}

/// Emits a direction each time the finger travels past a small threshold,
/// so one continuous drag can chain turns.
private struct SnakeSwipeGesture: ViewModifier {
    let onSwipe: (SnakeDirection) -> Void
    @State private var anchor: CGPoint?

    private static let threshold: CGFloat = 18

    func body(content: Content) -> some View {
        content.gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let start = anchor ?? value.startLocation
                    let dx = value.location.x - start.x
                    let dy = value.location.y - start.y
                    if max(abs(dx), abs(dy)) >= Self.threshold {
                        let direction: SnakeDirection = abs(dx) > abs(dy)
                            ? (dx > 0 ? .right : .left)
                            : (dy > 0 ? .down : .up)
                        onSwipe(direction)
                        anchor = value.location
                    } else if anchor == nil {
                        anchor = start
                    }
                }
                .onEnded { _ in anchor = nil }
        )
    }
}

private extension View {
    func snakeSwipes(_ onSwipe: @escaping (SnakeDirection) -> Void) -> some View {
        modifier(SnakeSwipeGesture(onSwipe: onSwipe))
    }
}
