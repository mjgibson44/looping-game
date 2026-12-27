import SwiftUI

struct RunView: View {
    @State private var session: RunSession
    let config: RunConfig
    let onExit: () -> Void
    @State private var unlock: UnlockReason?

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
        .sheet(item: $unlock) { UnlockView(reason: $0) }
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
        // A new Solo run costs a free play.
        if config.costsPlay, !PlayStore.shared.spendPlay() {
            unlock = .outOfPlays
            return
        }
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

struct ReadyBadge: View {
    let game: MiniGameDescriptor

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: game.id.symbol)
                .font(.title3.weight(.bold))
                .foregroundStyle(Theme.background)
                .frame(width: 38, height: 38)
                .background(Circle().fill(Theme.ink))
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
        .background(Capsule().fill(Theme.surface))
        .transition(.scale(scale: 0.85).combined(with: .opacity))
    }
}

/// Shown for a couple of seconds when the streak reaches a new tier, or past tier 6 a new level.
private struct TierUpCard: View {
    let level: RunLevel

    var body: some View {
        VStack(spacing: 6) {
            Text("Tier \(level.number)")
                .font(.system(size: 76, weight: .heavy, design: .rounded))
            Text(level.over > 0 ? "Getting faster" : "Getting harder")
                .font(.system(.title2, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.mutedInk)
            // The brand bar, one segment per tier.
            HStack(spacing: 6) {
                ForEach(Tier.allCases) { step in
                    Capsule()
                        .fill(step <= level.tier ? Theme.highlight : Theme.surfaceStrong)
                        .frame(width: 36, height: 12)
                }
            }
            .padding(.top, 8)
            // And one per step past tier 6.
            if level.over > 0 {
                HStack(spacing: 6) {
                    ForEach(1...(RunLevel.top - Tier.six.rawValue), id: \.self) { step in
                        Capsule()
                            .fill(step <= level.over ? Theme.ink : Theme.surfaceStrong)
                            .frame(width: 36, height: 12)
                    }
                }
            }
        }
    }
}

struct ResultCard: View {
    let result: MiniGameResult
    let delta: TimeInterval
    var summary = RunSession.RoundSummary()
    /// Wins in a row after this game; nil hides the streak pips (Practice).
    var winsInARow: Int?
    var streakEvery = 5
    /// A sudden death win adds no time, so the card says "Sudden death" instead of "+0s".
    var isSuddenDeath = false
    /// Lives style: lives left after this game, shown as hearts instead of the time change.
    var lives: Int?
    var maxLives = 3

    @State private var appeared = false

    private var color: Color { result == .success ? Theme.success : Theme.failure }

    var body: some View {
        VStack(spacing: 14) {
            // The logo's hands fly in: thumbs up for a win, thumbs down for a loss.
            BrandMark(animatesEntrance: true, thumbsDown: result == .failure, replays: true)
                .frame(maxWidth: .infinity)
                .frame(height: 180)
                .allowsHitTesting(false)
                .padding(.bottom, 56)
            if let lives {
                if result == .failure {
                    Text("−1 life")
                        .font(.system(size: 40, weight: .heavy, design: .rounded))
                        .foregroundStyle(color)
                }
                hearts(lives)
            } else {
                Text(isSuddenDeath ? "Sudden death" : String(format: "%+.0fs", delta))
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundStyle(isSuddenDeath ? Theme.failure : color)
            }
            if summary.gameBonus > 0 {
                bonusLine("Bonus \(seconds(summary.gameBonus))", symbol: "star.fill")
            }
            if let step = summary.streakStep {
                if lives == nil {
                    bonusLine("\(step) in a row \(seconds(summary.streakBonus))", symbol: "flame.fill")
                } else {
                    bonusLine(summary.gainedLife ? "\(step) in a row +1 life" : "\(step) in a row",
                              symbol: summary.gainedLife ? "heart.fill" : "flame.fill")
                }
            }
            // In the Lives style the pips count towards a life back, so they show only when one is lost.
            if let winsInARow, result == .success, summary.streakStep == nil, winsInARow > 0,
               (lives ?? 0) < maxLives {
                streakPips(winsInARow % streakEvery)
            }
        }
        // Sit in the upper part of the screen, with room to breathe below.
        .frame(maxHeight: .infinity)
        .padding(.bottom, 160)
        .onAppear {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { appeared = true }
        }
    }

    private func seconds(_ seconds: TimeInterval) -> String { String(format: "%+.0fs", seconds) }

    private func hearts(_ lives: Int) -> some View {
        HStack(spacing: 10) {
            ForEach(0..<maxLives, id: \.self) { index in
                Image(systemName: index < lives ? "heart.fill" : "heart")
                    .foregroundStyle(index < lives ? Theme.ink : Theme.mutedInk.opacity(0.5))
            }
        }
        .font(.system(size: 34, weight: .bold))
        .accessibilityElement()
        .accessibilityLabel("\(lives) of \(maxLives) lives left")
    }

    private func bonusLine(_ title: String, symbol: String) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
        }
        .font(.system(.title3, design: .rounded).weight(.heavy))
        .foregroundStyle(Theme.highlight)
        .scaleEffect(appeared ? 1 : 0.6)
    }

    /// Progress towards the next streak bonus: one pip per win in a row.
    private func streakPips(_ filled: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<streakEvery, id: \.self) { index in
                Capsule()
                    .fill(index < filled ? Theme.highlight : Theme.surfaceStrong)
                    .frame(width: streakEvery > 5 ? 18 : 26, height: 10)
            }
        }
        .accessibilityLabel("\(filled) of \(streakEvery) in a row")
    }
}
