import Foundation
import Observation

struct RunConfig {
    /// Pack, style and difficulty.
    var mode = RunMode.standard
    var startingTime: TimeInterval = 60
    /// The bank never holds more than this, so a strong start can't bank a cushion that lasts for
    /// ages. The HUD bar is full at this many seconds.
    var maxBank: TimeInterval = 90
    var interstitialDuration: TimeInterval = 0.6
    /// The next game is shown frozen for this long before it starts. The clock is paused.
    var readyDuration: TimeInterval = 0.8
    /// "Getting harder" splash shown when the tier goes up. The clock is paused.
    var tierUpDuration: TimeInterval = 2
    /// Limits the run to these games (the debug `-pool` argument); nil plays the whole pack.
    var pool: [MiniGameID]?
    /// Every `streakBonusEvery` wins in a row adds a bonus. It stacks: the 10th win in a row adds
    /// twice `streakBonusSeconds`, the 15th three times, and so on.
    var streakBonusEvery = 5
    var streakBonusSeconds: TimeInterval = 3
    /// Lives style: lives at the start, which is also the most the run can hold.
    var startingLives = 3
    /// Lives style: every this many wins in a row wins back a lost life.
    var lifeBackEvery = 10
    /// Save per-game results, the run log and the game rotation between runs (off in tests).
    var recordsStats = true
}

extension RunConfig {
    /// The games the run draws from. Infinite plays its one game.
    var games: [MiniGameID] { mode.style == .infinite ? [mode.infiniteGame] : pool ?? mode.pack.games }
    /// Infinite doesn't play the game cycle, so it neither reads nor moves it.
    var usesRotation: Bool { recordsStats && mode.style != .infinite }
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
        /// Wins in a row, when this win completed a streak step (5, 10, 15... or in the Lives style
        /// 10, 20, 30...).
        var streakStep: Int?
        var streakBonus: TimeInterval = 0
        /// Lives style: the streak step won back a lost life.
        var gainedLife = false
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
    /// The bank ran out mid-game. From here on no game adds time and the first loss ends the run.
    private(set) var isSuddenDeath = false
    /// In sudden death each game must be won within its reward in seconds, so a puzzle can't be
    /// studied forever. This counts down the current game's limit; running out ends the run.
    private(set) var suddenDeathTimeLeft: TimeInterval = 0
    /// The current game's full sudden death limit, for the HUD bar.
    private(set) var suddenDeathLimit: TimeInterval = 0
    /// Lives style: losses left before the run ends.
    private(set) var lives: Int
    /// Infinite: the score of games already finished (only a game that ends in a win, which an
    /// Infinite game never should, is followed by another). `score` adds the current game's progress.
    private var finishedProgress = 0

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
        var selector = config.usesRotation ? RotationStore.load(pool: config.games) : GameSelector(pool: config.games)
        current = MiniGameRegistry.descriptor(for: selector.next(using: &rng))
        roundSeed = rng.next()
        // The cycle is saved only when a game actually starts (see `advance`), so a session that's
        // created and thrown away (SwiftUI can build views more than once) never uses up a game.
        self.selector = selector
        self.rng = rng
        timeRemaining = config.startingTime
        lives = config.startingLives
        history = RunHistory(startingBank: config.startingTime)
        readyRemaining = config.readyDuration
    }

    /// Lives style: no clock, and the run ends when the lives run out.
    var usesLives: Bool { config.mode.style == .lives }
    /// Infinite: one game until the first loss. No clock; the game reports its own score.
    var isInfinite: Bool { config.mode.style == .infinite }
    /// Infinite games ramp up from `InfiniteRamp.startTier` on their own.
    var difficulty: Double { isInfinite ? InfiniteRamp.startTier.difficulty : tier.difficulty }
    /// Expert starts at a higher tier and climbs from there with the same gaps between tiers.
    var tier: Tier { Tier.forScore(score + Tier.thresholds[config.mode.difficulty.startTier]!) }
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
            bonus: { [weak self] seconds in self?.bonus(round: round, seconds: seconds) },
            rules: config.mode.rules,
            progress: { [weak self] score in self?.progress(round: round, score: score) }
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
                if config.usesRotation { RotationStore.save(selector) }
            }
        case .playing:
            if usesLives || isInfinite {
                currentGameElapsed += dt
                history.advance(by: dt)
                return
            }
            // Don't count time past either clock's zero, so the history ends exactly when it ran out.
            if isSuddenDeath {
                let used = min(dt, suddenDeathTimeLeft)
                suddenDeathTimeLeft -= used
                currentGameElapsed += used
                history.advance(by: used)
                if suddenDeathTimeLeft <= 0 {
                    recordStats(.timeout)
                    recordRound(.timeout, tier: tier)
                    endRun()
                }
                return
            }
            let used = min(dt, timeRemaining)
            timeRemaining -= used
            currentGameElapsed += used
            history.advance(by: used)
            if timeRemaining <= 0 {
                startSuddenDeath()
                advance(by: dt - used)  // the rest of the step counts against the sudden death limit
            }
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
        if isInfinite {
            finishInfinite(result, tierPlayed: tierPlayed)
            return
        }
        if usesLives {
            finishWithLives(result, tierPlayed: tierPlayed)
            return
        }
        if isSuddenDeath {
            finishInSuddenDeath(result, tierPlayed: tierPlayed)
            return
        }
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
            endRun()
            return
        }
        phase = .result(result, delta: delta)
        interstitialRemaining = config.interstitialDuration
    }

    func penalize(round: Int, seconds: TimeInterval) {
        guard round == self.round, phase == .playing, !isSuddenDeath, !usesLives, !isInfinite else { return }
        let bankBefore = timeRemaining
        timeRemaining = max(0, timeRemaining - seconds)
        history.recordJump(from: bankBefore, to: timeRemaining)
        flashCounter += 1
        flash = TimeFlash(id: flashCounter, delta: -seconds)
        if timeRemaining <= 0 { startSuddenDeath() }
    }

    /// Holds the bonus until the game is won (`finish` pays it with the reward); a loss forfeits it.
    /// Sudden death and the styles without a clock pay no time, so bonuses are ignored there.
    func bonus(round: Int, seconds: TimeInterval) {
        guard round == self.round, phase == .playing, seconds > 0, !isSuddenDeath, config.mode.rules.bonuses else { return }
        currentGameBonus += seconds
        Sound.play(.bonus)
    }

    /// Infinite: the current game's score so far.
    func progress(round: Int, score: Int) {
        guard round == self.round, phase == .playing, isInfinite else { return }
        self.score = finishedProgress + max(0, score)
    }

    /// The bank stays at zero: the game on screen carries on, and every game after it must be won
    /// within its limit. The game on screen gets a full limit from now.
    private func startSuddenDeath() {
        timeRemaining = 0
        isSuddenDeath = true
        suddenDeathLimit = currentReward
        suddenDeathTimeLeft = suddenDeathLimit
        history.startSuddenDeath()
    }

    /// A win scores but adds no time; a loss ends the run.
    private func finishInSuddenDeath(_ result: MiniGameResult, tierPlayed: Tier) {
        lastRound = RoundSummary()
        switch result {
        case .success:
            let before = tier
            score += 1
            winsInARow += 1
            if tier > before { pendingTierUp = tier }
            recordRound(.win, tier: tierPlayed)
            phase = .result(.success, delta: 0)
            interstitialRemaining = config.interstitialDuration
        case .failure:
            winsInARow = 0
            recordRound(.loss, tier: tierPlayed)
            endRun()
        }
    }

    /// A win scores, and every `lifeBackEvery` wins in a row win back a lost life. A loss costs a
    /// life; losing the last one ends the run.
    private func finishWithLives(_ result: MiniGameResult, tierPlayed: Tier) {
        var summary = RoundSummary()
        switch result {
        case .success:
            let before = tier
            score += 1
            winsInARow += 1
            if tier > before { pendingTierUp = tier }
            if config.lifeBackEvery > 0, winsInARow % config.lifeBackEvery == 0 {
                summary.streakStep = winsInARow
                if lives < config.startingLives {
                    lives += 1
                    summary.gainedLife = true
                }
            }
            recordRound(.win, tier: tierPlayed)
        case .failure:
            winsInARow = 0
            lives -= 1
            recordRound(.loss, tier: tierPlayed)
            if lives <= 0 {
                endRun()
                return
            }
        }
        lastRound = summary
        phase = .result(result, delta: 0)
        interstitialRemaining = config.interstitialDuration
    }

    /// An Infinite game ends with a loss, which ends the run. Should one end in a win anyway, its score
    /// is kept and a fresh round of the same game carries on.
    private func finishInfinite(_ result: MiniGameResult, tierPlayed: Tier) {
        recordRound(result == .success ? .win : .loss, tier: tierPlayed)
        switch result {
        case .success:
            finishedProgress = score
            lastRound = RoundSummary()
            phase = .result(.success, delta: 0)
            interstitialRemaining = config.interstitialDuration
        case .failure:
            endRun()
        }
    }

    /// The home screen's table is win rates, which Infinite (always a loss in the end) would skew.
    private func recordStats(_ outcome: GameStats.Outcome) {
        guard config.recordsStats, !isInfinite else { return }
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
        if isSuddenDeath {
            suddenDeathLimit = currentReward
            suddenDeathTimeLeft = suddenDeathLimit
        }
        currentGameBonus = 0
        roundSeed = rng.next()
        round += 1
        readyRemaining = config.readyDuration
        currentGameElapsed = 0
        currentGameStartedAt = history.playTime
        phase = .ready
    }

    /// Called once the losing game is recorded.
    private func endRun() {
        timeRemaining = 0
        history.end()
        phase = .over
        stopClock()
        guard config.recordsStats else { return }
        isNewBest = HighScoreStore.record(score, mode: config.mode)
        RunLogStore.record(score: score, games: history.rounds.count, mode: config.mode)
    }
}
