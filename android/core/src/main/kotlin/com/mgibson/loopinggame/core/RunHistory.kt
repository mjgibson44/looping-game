package com.mgibson.loopinggame.core

/**
 * What happened in one run, for the game over summary: every game played and the time bank over time.
 * Time is "play time": seconds the clock actually ran, so Ready beats, result cards and tier splashes
 * don't count.
 */
class RunHistory(startingBank: Double) {
    /** One game played in the run. */
    data class Round(
        /** The run's round number. */
        val id: Int,
        val game: MiniGameID,
        val title: String,
        /** The tier the game was played at. */
        val tier: Tier,
        /** The run's level then: the tier's number, or more past tier 6 ([RunLevel]). */
        val level: Int,
        val outcome: GameStats.Outcome,
        /** Play time when the game started and ended. */
        val startedAt: Double,
        val endedAt: Double,
        /** The time bank just after the result was applied. */
        val bankAfter: Double,
    ) {
        val seconds: Double get() = endedAt - startedAt
    }

    /**
     * The time bank at a moment of play time. Between samples it drains at 1s per second, so a line
     * through the samples is the exact bank. A jump (win, loss, penalty) is two samples at the same time.
     */
    data class BankSample(val id: Int, val playTime: Double, val bank: Double)

    private val _rounds = mutableListOf<Round>()
    val rounds: List<Round> get() = _rounds
    private val _bankSamples = mutableListOf(BankSample(0, 0.0, startingBank))
    val bankSamples: List<BankSample> get() = _bankSamples
    var playTime = 0.0
        private set
    /** Play time when the bank ran out mid-game and sudden death began; null if it never did. */
    var suddenDeathStart: Double? = null
        private set

    fun advance(dt: Double) {
        playTime += dt
    }

    /** The bank changed instantly from `before` to `after`. */
    fun recordJump(before: Double, after: Double) {
        addSample(before)
        addSample(after)
    }

    fun recordRound(
        round: Int, game: MiniGameInfo, tier: Tier, outcome: GameStats.Outcome, startedAt: Double, bankAfter: Double,
        level: Int = tier.rawValue,
    ) {
        _rounds.add(Round(round, game.id, game.title, tier, level, outcome, startedAt, playTime, bankAfter))
    }

    /** The bank ran out mid-game. It stays at zero from here. */
    fun startSuddenDeath() {
        if (suddenDeathStart != null) return
        suddenDeathStart = playTime
        val last = _bankSamples.last()
        if (last.playTime == playTime && last.bank == 0.0) return
        addSample(0.0)
    }

    /** Games won after sudden death began. */
    val suddenDeathWins: Int
        get() {
            val start = suddenDeathStart ?: return 0
            return rounds.count { it.outcome == GameStats.Outcome.WIN && it.endedAt >= start }
        }

    /** The run ended. */
    fun end() {
        val last = _bankSamples.last()
        if (last.playTime == playTime && last.bank == 0.0) return
        addSample(0.0)
    }

    /** Tiers in the order they were reached. */
    val tiersPlayed: List<Tier> get() = Tier.entries.filter { tier -> rounds.any { it.tier == tier } }

    /** Levels in the order they were reached. */
    val levelsPlayed: List<Int> get() = rounds.map { it.level }.distinct().sorted()

    data class LevelStart(val level: Int, val playTime: Double)

    /** Play time at which each level after the first began. */
    val levelStarts: List<LevelStart>
        get() {
            val starts = mutableListOf<LevelStart>()
            var previous = rounds.firstOrNull()?.level ?: 1
            for (round in rounds) {
                if (round.level != previous) {
                    starts.add(LevelStart(round.level, round.startedAt))
                    previous = round.level
                }
            }
            return starts
        }

    data class TierStart(val tier: Tier, val playTime: Double)

    /** Play time at which each tier after the first began. */
    val tierStarts: List<TierStart>
        get() {
            val starts = mutableListOf<TierStart>()
            var previous = rounds.firstOrNull()?.tier ?: Tier.ONE
            for (round in rounds) {
                if (round.tier != previous) {
                    starts.add(TierStart(round.tier, round.startedAt))
                    previous = round.tier
                }
            }
            return starts
        }

    /** A score reached during the run and the play time it was reached at. */
    data class ScoreMark(val score: Int, val playTime: Double)

    /** Play time of every win, labelled with the score it brought the run to, starting with 0. */
    val scoreMarks: List<ScoreMark>
        get() {
            val marks = mutableListOf(ScoreMark(0, 0.0))
            for (round in rounds) {
                if (round.outcome == GameStats.Outcome.WIN) marks.add(ScoreMark(marks.size, round.endedAt))
            }
            return marks
        }

    private fun addSample(bank: Double) {
        _bankSamples.add(BankSample(_bankSamples.size, playTime, bank))
    }
}
