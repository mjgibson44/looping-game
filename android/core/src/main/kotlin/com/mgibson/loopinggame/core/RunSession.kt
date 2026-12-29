package com.mgibson.loopinggame.core

import kotlin.math.max
import kotlin.math.min

data class RunConfig(
    /** Style and difficulty. */
    val mode: RunMode = RunMode.standard,
    val startingTime: Double = 60.0,
    /**
     * The bank never holds more than this, so a strong start can't bank a cushion that lasts for ages.
     * The HUD bar is full at this many seconds.
     */
    val maxBank: Double = 90.0,
    /** Long enough for the result card's thumbs to fly in and settle. */
    val interstitialDuration: Double = 0.9,
    /** The next game is shown frozen for this long before it starts. The clock is paused. */
    val readyDuration: Double = 0.8,
    /** "Getting harder" splash shown when the tier goes up. The clock is paused. */
    val tierUpDuration: Double = 2.0,
    /** Limits the run to these games (the debug `-pool` argument); null plays every game. */
    val pool: List<MiniGameID>? = null,
    /**
     * Every `streakBonusEvery` wins in a row adds a bonus. It stacks: the 10th win in a row adds twice
     * `streakBonusSeconds`, the 15th three times, and so on.
     */
    val streakBonusEvery: Int = 5,
    val streakBonusSeconds: Double = 3.0,
    /** Lives style: lives at the start, which is also the most the run can hold. */
    val startingLives: Int = 3,
    /** Lives style: every this many wins in a row wins back a lost life. */
    val lifeBackEvery: Int = 10,
    /** Save per-game results, the run log and the game rotation between runs (off in tests). */
    val recordsStats: Boolean = true,
    /**
     * The score (and wins in a row) the run starts with. Only the debug `-startingScore` argument sets
     * it, for store screenshots; such a run records nothing.
     */
    val startingScore: Int = 0,
    /**
     * The daily challenge this run is a try at: its games, their layouts and how the tiers climb come
     * from the challenge, and the score is saved as the day's. Null for an ordinary run. Set it with
     * [playing], which also sets the style and lives.
     */
    val daily: DailyChallenge? = null,
    /**
     * Practice's High score: the one game the run plays over and over, a tier harder every
     * [HighScorePractice.WINS_PER_TIER] wins, up to level 12. Its best is kept per game, apart from the
     * modes' bests. Make one with [highScore].
     */
    val highScoreGame: MiniGameID? = null,
) {
    /** The games the run draws from. */
    val games: List<MiniGameID> get() = pool ?: daily?.kind?.games ?: MiniGameID.entries
    /** A debug pool or a daily leaves the saved cycle alone. */
    val usesRotation: Boolean get() = recordsStats && pool == null && daily == null
    /** The rules the run's games play by. */
    val rules: MiniGameRules get() = daily?.kind?.rules ?: mode.rules

    /** This config as a try at a daily challenge, with the challenge's style, lives and games. */
    fun playing(challenge: DailyChallenge): RunConfig =
        copy(daily = challenge, mode = challenge.kind.mode, pool = null, startingLives = challenge.kind.lives)

    companion object {
        /** A High score practice of one game, in the Classic Timed style. */
        fun highScore(game: MiniGameID): RunConfig = RunConfig(highScoreGame = game, pool = listOf(game))
    }
}

/** Practice's High score: one game played over and over on the clock. */
object HighScorePractice {
    /**
     * Every this many wins the game moves up a tier, through tier 6 and on to the faster levels up to
     * [RunLevel.TOP] (12, at 33 wins).
     */
    const val WINS_PER_TIER = 3

    fun level(score: Int): RunLevel = RunLevel(1 + score / WINS_PER_TIER)
}

/**
 * One run: the time bank, the score, and which mini game is up. The UI drives the clock by calling
 * [advance] every frame, and observes changes through [onChange].
 */
class RunSession(val config: RunConfig = RunConfig(), seed: Long = kotlin.random.Random.nextLong()) {
    sealed class Phase {
        /** The game is on screen but frozen, so the player can read the headline. Clock paused. */
        data object Ready : Phase()
        data object Playing : Phase()
        /** Brief result card between games. The clock is paused here. */
        data class Result(val result: MiniGameResult, val delta: Double) : Phase()
        /** The streak just reached a new tier. */
        data class TierUp(val tier: Tier) : Phase()
        data object Over : Phase()
    }

    /** A mid-game penalty or bonus, for the HUD to flash. Negative for a penalty. */
    data class TimeFlash(val id: Int, val delta: Double)

    /** What the last finished game added, for the result card. */
    data class RoundSummary(
        /** Bonus seconds earned while the game was played. Paid with the win; a loss forfeits them. */
        val gameBonus: Double = 0.0,
        /** Wins in a row, when this win completed a streak step (5, 10, 15... or in Lives 10, 20, 30...). */
        val streakStep: Int? = null,
        val streakBonus: Double = 0.0,
        /** Lives style: the streak step won back a lost life. */
        val gainedLife: Boolean = false,
    )

    /** Called after anything observable changes. */
    var onChange: (() -> Unit)? = null
    /** Called when a game earns a bonus (for its sound). */
    var onBonus: (() -> Unit)? = null

    var timeRemaining: Double = config.startingTime
        private set
    var score = config.startingScore
        private set
    var phase: Phase = Phase.Ready
        private set
    var current: MiniGameInfo
        private set
    /** Increments every time a new game starts; views use it as their identity. */
    var round = 0
        private set
    var roundSeed: Long
        private set
    /** Most recent mid-game penalty, for the HUD to flash. */
    var flash: TimeFlash? = null
        private set
    var isNewBest = false
        private set
    /** The player paused the run from the menu: the clock and the game are frozen. */
    var isPaused = false
        private set
    /** Every game played and the time bank over time, for the game over summary. */
    val history = RunHistory(config.startingTime)
    /** Wins in a row (a loss resets it). Different from `score`, which counts every win in the run. */
    var winsInARow = config.startingScore
        private set
    /** Bonuses from the game that just finished. */
    var lastRound = RoundSummary()
        private set
    /** The bank ran out mid-game. From here on no game adds time and the first loss ends the run. */
    var isSuddenDeath = false
        private set
    /**
     * In sudden death each game must be won within its reward in seconds, so a puzzle can't be studied
     * forever. This counts down the current game's limit; running out ends the run.
     */
    var suddenDeathTimeLeft = 0.0
        private set
    /** The current game's full sudden death limit, for the HUD bar. */
    var suddenDeathLimit = 0.0
        private set
    /** Lives style: losses left before the run ends. */
    var lives: Int = config.startingLives
        private set

    private val selector: GameSelector = if (config.usesRotation) RotationStore.load() else GameSelector(config.games)
    /** A daily challenge is the same for everyone: its games are drawn from the day, not from chance. */
    private val rng = SeededRNG(config.daily?.seed ?: seed)
    private var interstitialRemaining = 0.0
    private var readyRemaining = config.readyDuration
    private var tierUpRemaining = 0.0
    /** Set when a win crosses a tier threshold; shown after the result card. */
    private var pendingTierUp: Tier? = null
    /** Seconds the current game has been playable (excludes the Ready beat). */
    var currentGameElapsed = 0.0
        private set
    /** `history.playTime` when the current game became playable. */
    private var currentGameStartedAt = 0.0
    private var flashCounter = 0
    /** Bonus seconds the current game has earned so far. They're held until the game is won. */
    private var currentGameBonus = 0.0

    init {
        current = MiniGameRegistry.info(selector.next(rng))
        roundSeed = rng.next()
        // The cycle is saved only when a game actually starts (see `advance`), so a session that's
        // created and thrown away never uses up a game.
    }

    /** Lives style: no clock, and the run ends when the lives run out. */
    val usesLives: Boolean get() = config.mode.style == RunStyle.LIVES
    val difficulty: Double get() = tier.difficulty
    /**
     * How hard the run is now. Expert starts at a higher tier and climbs from there with the same gaps
     * between tiers; a daily challenge climbs like the solo run of its name.
     */
    val level: RunLevel
        get() = when {
            config.highScoreGame != null -> HighScorePractice.level(score)
            config.daily != null -> config.daily.kind.level(score)
            else -> RunLevel(Tier.forScore(score + Tier.thresholds.getValue(config.mode.difficulty.startTier)))
        }
    /** The tier the games read their settings from. */
    val tier: Tier get() = level.tier
    /** What winning the current game adds: its reward, scaled down by the level. */
    val currentReward: Double get() = level.reward(current.reward)
    /**
     * What losing the current game costs. A loss costs more than an honest attempt at a game you're
     * weak at usually does, so failing on purpose to skip a game never pays; it grows with the level.
     */
    val currentPenalty: Double get() = level.failurePenalty

    /** Context for the current round. Calls from a stale round are ignored. */
    fun context(): MiniGameContext {
        val round = round
        return MiniGameContext(
            difficulty = difficulty,
            seed = roundSeed,
            finish = { finish(round, it) },
            penalize = { penalize(round, it) },
            bonus = { bonus(round, it) },
            rules = config.rules,
        )
    }

    // Clock

    /** The player left a run that isn't over. A daily try, and a High score practice, keep what it scored. */
    fun abandon() {
        if (phase == Phase.Over || !config.recordsStats) return
        config.highScoreGame?.let { PracticeBestStore.record(score, it) }
        config.daily?.let { DailyStore.record(score, it) }
    }

    fun pause() {
        if (phase == Phase.Over || isPaused) return
        isPaused = true
        changed()
    }

    fun resume() {
        if (!isPaused) return
        isPaused = false
        changed()
    }

    /** Moves the clock on by `dt` seconds. The UI calls it every frame unless paused. */
    fun advance(dt: Double) {
        if (isPaused) return
        step(dt)
        changed()
    }

    private fun step(dt: Double) {
        when (phase) {
            Phase.Ready -> {
                readyRemaining -= dt
                if (readyRemaining <= 0) {
                    phase = Phase.Playing
                    // This game now counts as played in the cycle.
                    if (config.usesRotation) RotationStore.save(selector)
                }
            }
            Phase.Playing -> {
                if (usesLives) {
                    currentGameElapsed += dt
                    history.advance(dt)
                    return
                }
                // Don't count time past either clock's zero, so the history ends exactly when it ran out.
                if (isSuddenDeath) {
                    val used = min(dt, suddenDeathTimeLeft)
                    suddenDeathTimeLeft -= used
                    currentGameElapsed += used
                    history.advance(used)
                    if (suddenDeathTimeLeft <= 0) {
                        recordStats(GameStats.Outcome.TIMEOUT)
                        recordRound(GameStats.Outcome.TIMEOUT, level)
                        endRun()
                    }
                    return
                }
                val used = min(dt, timeRemaining)
                timeRemaining -= used
                currentGameElapsed += used
                history.advance(used)
                if (timeRemaining <= 0) {
                    startSuddenDeath()
                    step(dt - used) // the rest of the step counts against the sudden death limit
                }
            }
            is Phase.Result -> {
                interstitialRemaining -= dt
                if (interstitialRemaining <= 0) {
                    val tier = pendingTierUp
                    if (tier != null) {
                        pendingTierUp = null
                        tierUpRemaining = config.tierUpDuration
                        phase = Phase.TierUp(tier)
                    } else {
                        startNextGame()
                    }
                }
            }
            is Phase.TierUp -> {
                tierUpRemaining -= dt
                if (tierUpRemaining <= 0) startNextGame()
            }
            Phase.Over -> {}
        }
    }

    // Game events

    fun finish(round: Int, result: MiniGameResult) {
        if (round != this.round || phase != Phase.Playing) return
        val outcome = if (result == MiniGameResult.SUCCESS) GameStats.Outcome.WIN else GameStats.Outcome.LOSS
        recordStats(outcome)
        val played = level
        when {
            usesLives -> finishWithLives(result, played)
            isSuddenDeath -> finishInSuddenDeath(result, played)
            else -> finishTimed(result, outcome, played)
        }
        changed()
    }

    private fun finishTimed(result: MiniGameResult, outcome: GameStats.Outcome, played: RunLevel) {
        val delta: Double
        var summary = RoundSummary()
        when (result) {
            MiniGameResult.SUCCESS -> {
                delta = currentReward
                val before = level
                score += 1
                winsInARow += 1
                if (level > before) pendingTierUp = tier
                summary = summary.copy(gameBonus = currentGameBonus)
                if (config.streakBonusEvery > 0 && winsInARow % config.streakBonusEvery == 0) {
                    summary = summary.copy(
                        streakStep = winsInARow,
                        streakBonus = config.streakBonusSeconds * (winsInARow / config.streakBonusEvery),
                    )
                }
            }
            MiniGameResult.FAILURE -> {
                winsInARow = 0
                delta = -currentPenalty
            }
        }
        lastRound = summary
        val bankBefore = timeRemaining
        timeRemaining = min(config.maxBank, timeRemaining + delta + summary.gameBonus + summary.streakBonus)
        history.recordJump(bankBefore, max(0.0, timeRemaining))
        recordRound(outcome, played)
        if (timeRemaining <= 0) {
            endRun()
            return
        }
        phase = Phase.Result(result, delta)
        interstitialRemaining = config.interstitialDuration
    }

    fun penalize(round: Int, seconds: Double) {
        if (round != this.round || phase != Phase.Playing || isSuddenDeath || usesLives) return
        val bankBefore = timeRemaining
        timeRemaining = max(0.0, timeRemaining - seconds)
        history.recordJump(bankBefore, timeRemaining)
        flashCounter += 1
        flash = TimeFlash(flashCounter, -seconds)
        if (timeRemaining <= 0) startSuddenDeath()
        changed()
    }

    /**
     * Holds the bonus until the game is won (`finish` pays it with the reward); a loss forfeits it.
     * Sudden death and the styles without a clock pay no time, so bonuses are ignored there.
     */
    fun bonus(round: Int, seconds: Double) {
        if (round != this.round || phase != Phase.Playing || seconds <= 0 || isSuddenDeath || !config.rules.bonuses) return
        currentGameBonus += seconds
        onBonus?.invoke()
        changed()
    }

    /**
     * The bank stays at zero: the game on screen carries on, and every game after it must be won within
     * its limit. The game on screen gets a full limit from now.
     */
    private fun startSuddenDeath() {
        timeRemaining = 0.0
        isSuddenDeath = true
        suddenDeathLimit = currentReward
        suddenDeathTimeLeft = suddenDeathLimit
        history.startSuddenDeath()
    }

    /** A win scores but adds no time; a loss ends the run. */
    private fun finishInSuddenDeath(result: MiniGameResult, played: RunLevel) {
        lastRound = RoundSummary()
        when (result) {
            MiniGameResult.SUCCESS -> {
                val before = level
                score += 1
                winsInARow += 1
                if (level > before) pendingTierUp = tier
                recordRound(GameStats.Outcome.WIN, played)
                phase = Phase.Result(MiniGameResult.SUCCESS, 0.0)
                interstitialRemaining = config.interstitialDuration
            }
            MiniGameResult.FAILURE -> {
                winsInARow = 0
                recordRound(GameStats.Outcome.LOSS, played)
                endRun()
            }
        }
    }

    /**
     * A win scores, and every `lifeBackEvery` wins in a row win back a lost life. A loss costs a life;
     * losing the last one ends the run.
     */
    private fun finishWithLives(result: MiniGameResult, played: RunLevel) {
        var summary = RoundSummary()
        when (result) {
            MiniGameResult.SUCCESS -> {
                val before = level
                score += 1
                winsInARow += 1
                if (level > before) pendingTierUp = tier
                if (config.lifeBackEvery > 0 && winsInARow % config.lifeBackEvery == 0) {
                    summary = summary.copy(streakStep = winsInARow)
                    if (lives < config.startingLives) {
                        lives += 1
                        summary = summary.copy(gainedLife = true)
                    }
                }
                recordRound(GameStats.Outcome.WIN, played)
            }
            MiniGameResult.FAILURE -> {
                winsInARow = 0
                lives -= 1
                recordRound(GameStats.Outcome.LOSS, played)
                if (lives <= 0) {
                    endRun()
                    return
                }
            }
        }
        lastRound = summary
        phase = Phase.Result(result, 0.0)
        interstitialRemaining = config.interstitialDuration
    }

    private fun recordStats(outcome: GameStats.Outcome) {
        // A daily's games can run faster than normal, so their times don't go into the stats. Practice
        // stays out of the stats too.
        if (!config.recordsStats || config.daily != null || config.highScoreGame != null) return
        GameStatsStore.record(current.id, outcome, currentGameElapsed)
    }

    /** `level` is the one the game was played at; a win may already have moved the run on. */
    private fun recordRound(outcome: GameStats.Outcome, level: RunLevel) {
        history.recordRound(round, current, level.tier, outcome, currentGameStartedAt, max(0.0, timeRemaining), level.number)
    }

    private fun startNextGame() {
        current = MiniGameRegistry.info(selector.next(rng))
        if (isSuddenDeath) {
            suddenDeathLimit = currentReward
            suddenDeathTimeLeft = suddenDeathLimit
        }
        currentGameBonus = 0.0
        roundSeed = rng.next()
        round += 1
        readyRemaining = config.readyDuration
        currentGameElapsed = 0.0
        currentGameStartedAt = history.playTime
        phase = Phase.Ready
    }

    /** Called once the losing game is recorded. */
    private fun endRun() {
        timeRemaining = 0.0
        history.end()
        phase = Phase.Over
        if (!config.recordsStats) return
        config.daily?.let {
            isNewBest = DailyStore.record(score, it)
            return
        }
        config.highScoreGame?.let {
            isNewBest = PracticeBestStore.record(score, it)
            return
        }
        isNewBest = HighScoreStore.record(score, config.mode)
        RunLogStore.record(score, history.rounds.size, config.mode)
    }

    private fun changed() {
        onChange?.invoke()
    }
}
