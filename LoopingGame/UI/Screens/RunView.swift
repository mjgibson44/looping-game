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
                            if isReady { ReadyBadge() }
                        }
                        .transition(.opacity)
                case .result(let result, let delta):
                    ResultCard(result: result, delta: delta)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                case .tierUp(let tier):
                    TierUpCard(tier: tier)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                case .over:
                    GameOverView(score: session.score, isNewBest: session.isNewBest, onPlayAgain: playAgain, onExit: onExit)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.15), value: session.phase)
        }
        .background(Theme.background)
        .onAppear { session.startClock() }
        .onDisappear { session.stopClock() }
        .onChange(of: session.phase) { _, phase in
            switch phase {
            case .result(.success, _): Haptics.success()
            case .result(.failure, _), .over: Haptics.failure()
            case .tierUp: Haptics.success()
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
    var body: some View {
        Text("Ready…")
            .font(.headline)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule())
            .transition(.opacity)
    }
}

/// Shown for a couple of seconds when the streak reaches a new tier.
private struct TierUpCard: View {
    let tier: Tier

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "flame.fill")
                .font(.system(size: 64))
                .foregroundStyle(Theme.warning)
                .symbolEffect(.bounce, value: tier)
            Text("Getting harder")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
            Text("Tier \(tier.rawValue)")
                .font(.title2.weight(.bold))
                .foregroundStyle(Theme.mutedInk)
            HStack(spacing: 8) {
                ForEach(Tier.allCases) { step in
                    Capsule()
                        .fill(step <= tier ? Theme.warning : Theme.surfaceStrong)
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

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: result == .success ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(result == .success ? Theme.success : Theme.failure)
            Text(String(format: "%+.0fs", delta))
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .foregroundStyle(result == .success ? Theme.success : Theme.failure)
        }
    }
}

struct GameOverView: View {
    let score: Int
    let isNewBest: Bool
    let onPlayAgain: () -> Void
    let onExit: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Text("Time's up")
                .font(.largeTitle.weight(.heavy))
            Text("\(score)")
                .font(.system(size: 96, weight: .heavy, design: .rounded))
                .monospacedDigit()
            Text(isNewBest ? "New best!" : "Best: \(HighScoreStore.best)")
                .font(.title3.weight(.semibold))
                .foregroundStyle(isNewBest ? Theme.warning : Theme.mutedInk)
            VStack(spacing: 12) {
                Button(action: onPlayAgain) {
                    Text("Play again").font(.title3.weight(.bold)).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                Button(action: onExit) {
                    Text("Home").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            .padding(.horizontal, 32)
            .padding(.top, 12)
        }
    }
}
