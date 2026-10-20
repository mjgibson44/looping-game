import Foundation
import Observation

struct RunConfig {
    var startingTime: TimeInterval = 60
    /// The bank never holds more than this, so a strong start can't bank a cushion that lasts for
    /// ages. The HUD bar is full at this many seconds.
    var maxBank: TimeInterval = 90
    var interstitialDuration: TimeInterval = 0.6
    /// The next game is shown frozen for this long before it starts. The clock is paused.
    var readyDuration: TimeInterval = 0.8
    /// "Getting harder" splash shown when the tier goes up. The clock is paused.
    var tierUpDuration: TimeInterval = 2
    var pool: [MiniGameID] = MiniGameID.allCases
    /// Every `streakBonusEvery` wins in a row adds a bonus. It stacks: the 10th win in a row adds
    /// twice `streakBonusSeconds`, the 15th three times, and so on.
    var streakBonusEvery = 5
    var streakBonusSeconds: TimeInterval = 3
    /// Save per-game results, the run log and the game rotation between runs (off in tests).
    var recordsStats = true
}

/// One run: the time bank, the score, and which mini game is up.
@Observable
final class RunSession {
    enum Phase: Equatable {
        /// The game is on screen but frozen, so the player can read the headline. Clock paused.
        case ready
        case playing
        /// Brief result card between games. The clock is paused here.
        case result(MiniGameResult, delta: TimeInterval)
        /// The streak just reached a new tier.
        case tierUp(Tier)
        case over
    }

    struct TimeFlash: Equatable {
        let id: Int
        /// Negative for a penalty, positive for a bonus.
        let delta: TimeInterval
    }

    /// What the last finished game added, for the result card.
    struct RoundSummary: Equatable {
        /// Bonus seconds earned while the game was played. Paid with the win; a loss forfeits them.
        var gameBonus: TimeInterval = 0
        /// Wins in a row, when this win completed a streak step (5, 10, 15...).
        var streakStep: Int?
        var streakBonus: TimeInterval = 0
    }

    let config: RunConfig
    private(set) var timeRemaining: TimeInterval
    private(set) var score = 0
    private(set) var phase: Phase = .ready
    private(set) var current: MiniGameDescriptor
    /// Increments every time a new game starts; views use it as their identity.
    private(set) var round = 0
    private(set) var roundSeed: UInt64
    /// Most recent mid-game penalty, for the HUD to flash.
    private(set) var flash: TimeFlash?
    private(set) var isNewBest = false
    /// The player paused the run from the menu: the clock and the game are frozen.
    private(set) var isPaused = false
    /// Every game played and the time bank over time, for the game over summary.
    private(set) var history: RunHistory
    /// Wins in a row (a loss resets it). Different from `score`, which counts every win in the run.
    private(set) var winsInARow = 0
    /// Bonuses from the game that just finished.
    private(set) var lastRound = RoundSummary()

    private var selector: GameSelector
    private var rng: SeededRNG
    private var interstitialRemaining: TimeInterval = 0
    private var readyRemaining: TimeInterval
    private var tierUpRemaining: TimeInterval = 0
    /// Set when a win crosses a tier threshold; shown after the result card.
    private var pendingTierUp: Tier?
    /// Seconds the current game has been playable (excludes the Ready beat).
    private(set) var currentGameElapsed: TimeInterval = 0
    /// `history.playTime` when the current game became playable.
    private var currentGameStartedAt: TimeInterval = 0
    private var flashCounter = 0
    /// Bonus seconds the current game has earned so far. They're held until the game is won.
    private var currentGameBonus: TimeInterval = 0
    private var tickTask: Task<Void, Never>?

    init(config: RunConfig = RunConfig(), seed: UInt64 = UInt64.random(in: .min ... .max)) {
        self.config = config
        var rng = SeededRNG(seed: seed)
        var selector = config.recordsStats ? RotationStore.load(pool: config.pool) : GameSelector(pool: config.pool)
        current = MiniGameRegistry.descriptor(for: selector.next(using: &rng))
        roundSeed = rng.next()
        // The cycle is saved only when a game actually starts (see `advance`), so a session that's
        // created and thrown away (SwiftUI can build views more than once) never uses up a game.
        self.selector = selector
        self.rng = rng
        timeRemaining = config.startingTime
        history = RunHistory(startingBank: config.startingTime)
        readyRemaining = config.readyDuration
    }

    var difficulty: Double { DifficultyCurve.difficulty(forScore: score) }
    var tier: Tier { Tier.forScore(score) }
    /// What winning the current game adds: its reward, scaled down by the tier.
    var currentReward: TimeInterval { tier.reward(current.reward) }
    /// What losing the current game costs. A loss costs more than an honest attempt at a game you're
    /// weak at usually does, so failing on purpose to skip a game never pays; it grows with the tier.
    var currentPenalty: TimeInterval { tier.failurePenalty }

    /// Context for the current round. Calls from a stale round are ignored.
    func context() -> MiniGameContext {
        let round = round
        return MiniGameContext(
            difficulty: difficulty,
            seed: roundSeed,
            finish: { [weak self] result in self?.finish(round: round, result: result) },
            penalize: { [weak self] seconds in self?.penalize(round: round, seconds: seconds) },
            bonus: { [weak self] seconds in self?.bonus(round: round, seconds: seconds) }
        )
    }

    // MARK: Clock

    func startClock() {
        guard tickTask == nil else { return }
        tickTask = Task { [weak self] in
            let clock = ContinuousClock()
            var last = clock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                let now = clock.now
                let elapsed = now - last
                last = now
                let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
                guard let self else { return }
                self.advance(by: seconds)
                if self.phase == .over { return }
            }
        }
    }

    func stopClock() {
        tickTask?.cancel()
        tickTask = nil
    }

    func pause() {
        guard phase != .over, !isPaused else { return }
        isPaused = true
        stopClock()
    }

    func resume() {
        guard isPaused else { return }
        isPaused = false
        startClock()
    }

    func advance(by dt: TimeInterval) {
        switch phase {
        case .ready:
            readyRemaining -= dt
            if readyRemaining <= 0 {
                phase = .playing
                // This game now counts as played in the cycle.
                if config.recordsStats { RotationStore.save(selector) }
            }
        case .playing:
            // Don't count time past zero, so the history ends exactly when the bank ran out.
            let used = min(dt, timeRemaining)
            timeRemaining -= used
            currentGameElapsed += used
            history.advance(by: used)
            if timeRemaining <= 0 { endRun() }
        case .result:
            interstitialRemaining -= dt
            if interstitialRemaining <= 0 {
                if let tier = pendingTierUp {
                    pendingTierUp = nil
                    tierUpRemaining = config.tierUpDuration
                    phase = .tierUp(tier)
                } else {
                    startNextGame()
                }
            }
        case .tierUp:
            tierUpRemaining -= dt
            if tierUpRemaining <= 0 { startNextGame() }
        case .over:
            break
        }
    }

    // MARK: Game events

    func finish(round: Int, result: MiniGameResult) {
        guard round == self.round, phase == .playing else { return }
        let outcome: GameStats.Outcome = result == .success ? .win : .loss
        recordStats(outcome)
        let tierPlayed = tier
        let delta: TimeInterval
        var summary = RoundSummary()
        switch result {
        case .success:
            delta = currentReward
            let before = tier
            score += 1
            winsInARow += 1
            if tier > before { pendingTierUp = tier }
            summary.gameBonus = currentGameBonus
            if config.streakBonusEvery > 0, winsInARow % config.streakBonusEvery == 0 {
                summary.streakStep = winsInARow
                summary.streakBonus = config.streakBonusSeconds * Double(winsInARow / config.streakBonusEvery)
            }
        case .failure:
            winsInARow = 0
            delta = -currentPenalty
        }
        lastRound = summary
        let bankBefore = timeRemaining
        timeRemaining = min(config.maxBank, timeRemaining + delta + summary.gameBonus + summary.streakBonus)
        history.recordJump(from: bankBefore, to: max(0, timeRemaining))
        recordRound(outcome, tier: tierPlayed)
        if timeRemaining <= 0 {
            endRun(gameOnScreen: false)  // already recorded above
            return
        }
        phase = .result(result, delta: delta)
        interstitialRemaining = config.interstitialDuration
    }

    func penalize(round: Int, seconds: TimeInterval) {
        guard round == self.round, phase == .playing else { return }
        let bankBefore = timeRemaining
        timeRemaining -= seconds
        history.recordJump(from: bankBefore, to: max(0, timeRemaining))
        flashCounter += 1
        flash = TimeFlash(id: flashCounter, delta: -seconds)
        if timeRemaining <= 0 { endRun() }
    }

    /// Holds the bonus until the game is won (`finish` pays it with the reward); a loss forfeits it.
    func bonus(round: Int, seconds: TimeInterval) {
        guard round == self.round, phase == .playing, seconds > 0 else { return }
        currentGameBonus += seconds
        Sound.play(.bonus)
    }

    private func recordStats(_ outcome: GameStats.Outcome) {
        guard config.recordsStats else { return }
        GameStatsStore.record(current.id, outcome: outcome, seconds: currentGameElapsed)
    }

    private func recordRound(_ outcome: GameStats.Outcome, tier: Tier) {
        history.recordRound(
            round: round, game: current, tier: tier, outcome: outcome,
            startedAt: currentGameStartedAt, bankAfter: max(0, timeRemaining)
        )
    }

    private func startNextGame() {
        current = MiniGameRegistry.descriptor(for: selector.next(using: &rng))
        currentGameBonus = 0
        roundSeed = rng.next()
        round += 1
        readyRemaining = config.readyDuration
        currentGameElapsed = 0
        currentGameStartedAt = history.playTime
        phase = .ready
    }

    /// `gameOnScreen` is true when the clock ran out mid-game, which counts as a timeout for that game.
    private func endRun(gameOnScreen: Bool = true) {
        if gameOnScreen, phase == .playing {
            recordStats(.timeout)
            recordRound(.timeout, tier: tier)
        }
        timeRemaining = 0
        history.end()
        phase = .over
        stopClock()
        isNewBest = HighScoreStore.record(score)
        if config.recordsStats { RunLogStore.record(score: score, games: history.rounds.count) }
    }
}
