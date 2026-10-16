import SwiftUI

struct RunView: View {
    @State private var session: RunSession
    let config: RunConfig
    let onExit: () -> Void

    init(config: RunConfig = RunConfig(), onExit: @escaping () -> Void) {
        _session = State(initialValue: RunSession(config: config))
        self.config = config
        self.onExit = onExit
    }

    var body: some View {
        VStack(spacing: 0) {
            RunHUD(
                timeRemaining: session.timeRemaining,
                score: session.score,
                flash: session.flash,
                fullScale: session.config.startingTime
            )

            ZStack {
                switch session.phase {
                case .ready, .playing:
                    // One branch for both phases so the game keeps its identity when it starts.
                    let isReady = session.phase == .ready
                    session.current.makeView(session.context())
                        .id(session.round)
                        .environment(\.gameLoopPaused, isReady)
                        .allowsHitTesting(!isReady)
                        .overlay {
                            if isReady { ReadyBadge(game: session.current) }
                        }
                        .transition(.opacity)
                case .result(let result, let delta):
                    ResultCard(result: result, delta: delta)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                case .tierUp(let tier):
                    TierUpCard(tier: tier)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                case .over:
                    GameOverView(
                        score: session.score,
                        isNewBest: session.isNewBest,
                        history: session.history,
                        onPlayAgain: playAgain,
                        onExit: onExit
                    )
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.15), value: session.phase)
        }
        .background(AppBackground())
        .onAppear { session.startClock() }
        .onDisappear { session.stopClock() }
        .onChange(of: session.phase) { _, phase in
            switch phase {
            case .result(.success, _): Haptics.success()
            case .result(.failure, _): Haptics.failure()
            case .over:
                Haptics.failure(.gameOver)
                GameCenter.shared.submit(score: session.score)
            case .tierUp: Haptics.success(.tierUp)
            case .ready, .playing: break
            }
        }
    }
}

extension RunView {
    private func playAgain() {
        session.stopClock()
        session = RunSession(config: config)
        session.startClock()
    }
}

private struct ReadyBadge: View {
    let game: MiniGameDescriptor

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: game.id.symbol)
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Circle().fill(game.id.tint.deepGradient))
            VStack(alignment: .leading, spacing: 0) {
                Text(game.title)
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                Text("Ready…")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.mutedInk)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 20)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
        .transition(.scale(scale: 0.85).combined(with: .opacity))
    }
}

/// Shown for a couple of seconds when the streak reaches a new tier.
private struct TierUpCard: View {
    let tier: Tier

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "flame.fill")
                .font(.system(size: 64))
                .foregroundStyle(LinearGradient(colors: [.yellow, Theme.warning, Theme.failure], startPoint: .top, endPoint: .bottom))
                .shadow(color: Theme.warning.opacity(0.6), radius: 16)
                .symbolEffect(.bounce, value: tier)
            Text("Getting harder")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
            Text("Tier \(tier.rawValue)")
                .font(.title2.weight(.bold))
                .foregroundStyle(Theme.mutedInk)
            HStack(spacing: 8) {
                ForEach(Tier.allCases) { step in
                    Capsule()
                        .fill(step <= tier ? AnyShapeStyle(Theme.warning.deepGradient) : AnyShapeStyle(Theme.surfaceStrong))
                        .frame(width: 36, height: 8)
                }
            }
            .padding(.top, 4)
        }
    }
}

struct ResultCard: View {
    let result: MiniGameResult
    let delta: TimeInterval

    @State private var appeared = false

    private var color: Color { result == .success ? Theme.success : Theme.failure }

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(color.opacity(0.18))
                    .frame(width: 150, height: 150)
                    .scaleEffect(appeared ? 1 : 0.5)
                Circle()
                    .fill(color.deepGradient)
                    .frame(width: 104, height: 104)
                    .shadow(color: color.opacity(0.5), radius: 16, y: 6)
                Image(systemName: result == .success ? "checkmark" : "xmark")
                    .font(.system(size: 50, weight: .heavy))
                    .foregroundStyle(.white)
                    .scaleEffect(appeared ? 1 : 0.3)
            }
            Text(String(format: "%+.0fs", delta))
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .foregroundStyle(color)
        }
        .onAppear {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { appeared = true }
        }
    }
}
