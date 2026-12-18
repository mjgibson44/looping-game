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

    /// The game on screen hides the clock (Inner Clock), from its Ready beat until its result.
    private var clockHidden: Bool {
        guard session.current.hidesClock else { return false }
        return switch session.phase {
        case .ready, .playing: true
        default: false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            RunHUD(
                timeRemaining: session.isSuddenDeath ? session.suddenDeathTimeLeft : session.timeRemaining,
                score: session.score,
                flash: session.flash,
                fullScale: session.isSuddenDeath ? session.suddenDeathLimit : session.config.maxBank,
                isSuddenDeath: session.isSuddenDeath,
                clockHidden: clockHidden,
                lives: session.usesLives ? session.lives : nil,
                maxLives: session.config.startingLives,
                onPause: session.phase == .over || session.isPaused ? nil : { session.pause() }
            )

            ZStack {
                switch session.phase {
                case .ready, .playing:
                    // One branch for both phases so the game keeps its identity when it starts.
                    let isReady = session.phase == .ready
                    session.current.makeView(session.context())
                        .id(session.round)
                        .environment(\.gameLoopPaused, isReady || session.isPaused)
                        .environment(\.gameSpeed, session.level.speed)
                        .allowsHitTesting(!isReady && !session.isPaused)
                        .overlay {
                            if isReady { ReadyBadge(game: session.current) }
                        }
                        .transition(.opacity)
                case .result(let result, let delta):
                    ResultCard(result: result, delta: delta, summary: session.lastRound,
                               winsInARow: session.isSuddenDeath ? nil : session.winsInARow,
                               streakEvery: session.usesLives ? session.config.lifeBackEvery : session.config.streakBonusEvery,
                               isSuddenDeath: session.isSuddenDeath,
                               lives: session.usesLives ? session.lives : nil,
                               maxLives: session.config.startingLives)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                case .tierUp:
                    TierUpCard(level: session.level)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                case .over:
                    GameOverView(
                        mode: session.config.mode,
                        score: session.score,
                        isNewBest: session.isNewBest,
                        history: session.history,
                        daily: config.daily,
                        highScoreGame: config.highScoreGame,
                        onPlayAgain: playAgain,
                        onExit: onExit
                    )
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeOut(duration: 0.15), value: session.phase)
            // Covers the game while paused, so a puzzle can't be studied with the clock stopped.
            .overlay {
                if session.isPaused {
                    PauseMenu(
                        onResume: { session.resume() },
                        // A daily has a few tries, and starting over would use one: that is done
                        // from the game over screen, where it says how many are left.
                        onRestart: restartAction,
                        onHome: {
                            session.abandon()
                            // A daily try left part way keeps its score, so it goes on today's board too.
                            if session.config.recordsStats, let daily = session.config.daily {
                                GameCenter.shared.submit(score: session.score, daily: daily)
                            }
                            onExit()
                        }
                    )
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.15), value: session.isPaused)
        }
        .background(AppBackground())
        .onAppear { session.startClock() }
        .onDisappear { session.stopClock() }
        .animation(.easeOut(duration: 0.2), value: session.isSuddenDeath)
        .onChange(of: session.isSuddenDeath) { _, isSuddenDeath in
            // A buzz mid-game would tell the time the clock is hiding.
            if isSuddenDeath, !clockHidden { Haptics.warning() }
        }
        .onChange(of: session.phase) { _, phase in
            switch phase {
            case .result(.success, _):
                Haptics.success()
                if session.lastRound.streakStep != nil {
                    Task {
                        try? await Task.sleep(for: .milliseconds(260))
                        Sound.play(.streak)
                    }
                }
            case .result(.failure, _): Haptics.failure()
            case .over:
                Haptics.failure(.gameOver)
                // A daily's score goes to today's board for that daily, not the mode's. Practice
                // has no board.
                if session.config.recordsStats, session.config.highScoreGame == nil {
                    if let daily = session.config.daily {
                        GameCenter.shared.submit(score: session.score, daily: daily)
                    } else {
                        GameCenter.shared.submit(score: session.score, mode: session.config.mode)
                    }
                }
            case .tierUp: Haptics.success(.tierUp)
            case .ready, .playing: break
            }
        }
    }
}

extension RunView {
    /// Restart from the pause menu; nil for a daily, which has one try a day.
    private var restartAction: (() -> Void)? {
        guard config.daily == nil else { return nil }
        return { playAgain() }
    }

    private func playAgain() {
        // A daily has one try, so there's no second go at it.
        if let daily = config.daily, config.recordsStats, !DailyStore.beginTry(daily) { return }
        session.stopClock()
        session = RunSession(config: config)
        session.startClock()
    }
}

/// The pause menu: resume the run, start a new one, or leave for the home screen.
private struct PauseMenu: View {
    let onResume: () -> Void
    /// Nil hides Restart.
    let onRestart: (() -> Void)?
    let onHome: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text("Paused")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .padding(.bottom, 10)
            PressButton(title: "Resume", systemImage: "play.fill", onPress: onResume)
            if let onRestart {
                Button(action: onRestart) {
                    Label("Restart", systemImage: "arrow.counterclockwise").frame(maxWidth: .infinity, minHeight: 64)
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            Button(action: onHome) {
                Label("Home", systemImage: "house.fill").frame(maxWidth: .infinity, minHeight: 64)
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }
}
