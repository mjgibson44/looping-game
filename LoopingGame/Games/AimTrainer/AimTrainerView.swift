import SwiftUI

struct AimTrainerView: View {
    let ctx: MiniGameContext
    @State private var model: AimTrainerModel
    @State private var reported = false

    private static let hitFlashDuration = 0.2

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        let puzzle = AimTrainerGenerator.make(difficulty: ctx.difficulty, rng: &rng)
        _model = State(initialValue: AimTrainerModel(puzzle: puzzle))
    }

    var body: some View {
        MiniGameScaffold(headline: "Tap the dots") {
            VStack(spacing: 12) {
                progress
                GeometryReader { proxy in
                    let columns = AimTrainerPuzzle.columns
                    let rows = AimTrainerPuzzle.rows
                    let spacing: CGFloat = 4
                    let cell = min(
                        (proxy.size.width - spacing * CGFloat(columns - 1)) / CGFloat(columns),
                        (proxy.size.height - spacing * CGFloat(rows - 1)) / CGFloat(rows)
                    )
                    VStack(spacing: spacing) {
                        ForEach(0..<rows, id: \.self) { row in
                            HStack(spacing: spacing) {
                                ForEach(0..<columns, id: \.self) { column in
                                    let index = row * columns + column
                                    AimTrainerCell(size: cell, onPress: { press(index) }) {
                                        dot(in: index, size: cell)
                                    }
                                }
                            }
                        }
                    }
                    .overlay {
                        if model.time < model.puzzle.leadIn {
                            Text("Ready…")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(Theme.mutedInk)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                }
            }
        }
        .gameLoop(running: model.outcome == .playing) { dt in
            model.step(dt: dt)
        }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    /// One pip per dot, showing how many dots have been hit.
    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(0..<model.dots.count, id: \.self) { index in
                Circle()
                    .fill(pipColor(model.dots[index]))
                    .frame(width: 10, height: 10)
            }
        }
    }

    private func pipColor(_ state: AimTrainerModel.DotState) -> Color {
        switch state {
        case .hit: Theme.success
        case .expired: Theme.failure
        case .pending, .live: Theme.surfaceStrong
        }
    }

    /// Padding that leaves a circle of `diameter` (as a fraction of the cell at normal dot size) centred in the cell.
    private func inset(_ diameter: Double, size: CGFloat) -> CGFloat {
        size * CGFloat(1 - diameter * model.puzzle.dotScale) / 2
    }

    @ViewBuilder
    private func dot(in cell: Int, size: CGFloat) -> some View {
        let scale = CGFloat(model.puzzle.dotScale)
        if let index = model.liveDotIndex(at: cell) {
            let fraction = model.remainingFraction(of: index)
            ZStack {
                Circle()
                    .fill(Theme.accent)
                    .padding(inset(0.56, size: size))
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: max(2, size * 0.08 * scale), lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(inset(0.84, size: size))
            }
        } else if let flash = recentHit(at: cell) {
            Circle()
                .fill(Theme.success)
                .padding(inset(0.56, size: size))
                .scaleEffect(1 + 0.4 * (1 - flash))
                .opacity(flash)
        } else if let index = expiredDot(at: cell) {
            Circle()
                .stroke(Theme.failure, lineWidth: 3)
                .padding(inset(0.7, size: size))
                .id(index)
        }
    }

    /// 1 → 0 over the flash duration after a dot in this cell was hit.
    private func recentHit(at cell: Int) -> Double? {
        for (index, state) in model.dots.enumerated() {
            if case .hit(let at) = state, model.puzzle.spawns[index].cell == cell {
                let age = model.time - at
                if age < Self.hitFlashDuration { return 1 - age / Self.hitFlashDuration }
            }
        }
        return nil
    }

    private func expiredDot(at cell: Int) -> Int? {
        model.dots.indices.first { model.dots[$0] == .expired && model.puzzle.spawns[$0].cell == cell }
    }

    private func press(_ cell: Int) {
        switch model.tap(cell: cell) {
        case .hit: Haptics.tap()
        case .miss: ctx.penalize(1)
        case .ignored: break
        }
    }

    private func report(_ outcome: AimTrainerModel.Outcome) {
        guard !reported else { return }
        switch outcome {
        case .playing: return
        case .won: reported = true; ctx.finish(.success)
        case .lost: reported = true; ctx.finish(.failure)
        }
    }
}

/// One grid cell that fires on touch-down. Each cell owns its gesture so two fingers on two cells both register.
private struct AimTrainerCell<Content: View>: View {
    let size: CGFloat
    let onPress: () -> Void
    @ViewBuilder var content: Content

    @State private var isDown = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(Theme.surface)
            content
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isDown else { return }
                    isDown = true
                    onPress()
                }
                .onEnded { _ in isDown = false }
        )
    }
}
