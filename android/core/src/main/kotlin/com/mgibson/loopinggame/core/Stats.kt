package com.mgibson.loopinggame.core

import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer

/** Per-game results from real runs (not Practice). */
@Serializable
data class GameStats(
    val wins: Int = 0,
    val losses: Int = 0,
    /** The run's clock hit zero while this game was on screen. */
    val timeouts: Int = 0,
    /** Total seconds spent in games that ended in a win or loss (timeouts excluded). */
    val finishedSeconds: Double = 0.0,
) {
    val plays: Int get() = wins + losses + timeouts
    val winRate: Double? get() = if (plays > 0) wins.toDouble() / plays else null
    val averageSeconds: Double?
        get() {
            val finished = wins + losses
            return if (finished > 0) finishedSeconds / finished else null
        }

    enum class Outcome { WIN, LOSS, TIMEOUT }

    fun recording(outcome: Outcome, seconds: Double): GameStats = when (outcome) {
        Outcome.WIN -> copy(wins = wins + 1, finishedSeconds = finishedSeconds + seconds)
        Outcome.LOSS -> copy(losses = losses + 1, finishedSeconds = finishedSeconds + seconds)
        Outcome.TIMEOUT -> copy(timeouts = timeouts + 1)
    }

    companion object {
        /** Several games' results added together, as if they were one game. */
        fun total(all: Iterable<GameStats>): GameStats = all.fold(GameStats()) { total, s ->
            GameStats(total.wins + s.wins, total.losses + s.losses, total.timeouts + s.timeouts,
                total.finishedSeconds + s.finishedSeconds)
        }
    }
}

object GameStatsStore {
    private const val KEY = "gameStats"
    private val serializer = MapSerializer(String.serializer(), GameStats.serializer())

    fun all(): Map<MiniGameID, GameStats> {
        val text = Storage.store.getString(KEY) ?: return emptyMap()
        val decoded = runCatching { Storage.json.decodeFromString(serializer, text) }.getOrNull() ?: return emptyMap()
        return decoded.mapNotNull { (raw, stats) -> MiniGameID.fromRaw(raw)?.let { it to stats } }.toMap()
    }

    fun record(id: MiniGameID, outcome: GameStats.Outcome, seconds: Double) {
        val stats = all().toMutableMap()
        stats[id] = (stats[id] ?: GameStats()).recording(outcome, seconds)
        Storage.store.putString(KEY, Storage.json.encodeToString(serializer, stats.mapKeys { it.key.rawValue }))
    }
}

/** The best score for each run mode. */
object HighScoreStore {
    /** The original mode keeps the key it had before there were modes. */
    fun key(mode: RunMode): String = if (mode == RunMode.standard) "bestScore" else "bestScore.${mode.key}"

    fun best(mode: RunMode): Int = Storage.store.getInt(key(mode)) ?: 0

    /** Saves `score` if it beats the mode's best. Returns true when it's a new best. */
    fun record(score: Int, mode: RunMode): Boolean {
        if (score <= best(mode)) return false
        Storage.store.putInt(key(mode), score)
        return true
    }
}

/** The best score of each game's High score practice. */
object PracticeBestStore {
    fun key(game: MiniGameID): String = "practiceBest.${game.rawValue}"

    fun best(game: MiniGameID): Int = Storage.store.getInt(key(game)) ?: 0

    /** Saves `score` if it beats the game's best. Returns true when it's a new best. */
    fun record(score: Int, game: MiniGameID): Boolean {
        if (score <= best(game)) return false
        Storage.store.putInt(key(game), score)
        return true
    }
}

/**
 * Every finished run's score, for the home screen graph. Keeps the most recent [LIMIT] runs plus
 * running totals of all of them.
 */
@Serializable
data class RunLog(
    /** The most recent runs, oldest first. */
    val recent: List<Entry> = emptyList(),
    val totalRuns: Int = 0,
    val totalGames: Int = 0,
) {
    @Serializable
    data class Entry(
        val score: Int,
        val games: Int,
        /** Milliseconds since the epoch. */
        val date: Long,
        /** [RunMode.key]. */
        val mode: String = RunMode.standard.key,
    ) {
        val runMode: RunMode get() = RunMode.fromKey(mode) ?: RunMode.standard
    }

    fun recording(entry: Entry): RunLog =
        RunLog((recent + entry).takeLast(LIMIT), totalRuns + 1, totalGames + entry.games)

    companion object {
        const val LIMIT = 100
    }
}

object RunLogStore {
    private const val KEY = "runLog"

    fun load(): RunLog {
        val text = Storage.store.getString(KEY) ?: return RunLog()
        return runCatching { Storage.json.decodeFromString(RunLog.serializer(), text) }.getOrNull() ?: RunLog()
    }

    fun record(score: Int, games: Int, mode: RunMode, date: Long = System.currentTimeMillis()) {
        val log = load().recording(RunLog.Entry(score, games, date, mode.key))
        Storage.store.putString(KEY, Storage.json.encodeToString(RunLog.serializer(), log))
    }
}

/** One-off resets of saved data when the game changes enough that old numbers no longer compare. */
object StatsMigration {
    private const val VERSION_KEY = "statsVersion"
    /** Matches the iOS app's version 3 (a capped bank, sooner tiers and tier-scaled rewards). */
    const val CURRENT = 3

    fun run() {
        val store = Storage.store
        if ((store.getInt(VERSION_KEY) ?: 0) >= CURRENT) return
        val bestScores = RunMode.all.map { HighScoreStore.key(it) }
        for (key in listOf("gameStats", "runLog", "rotation.played", "rotation.last") + bestScores) {
            store.remove(key)
        }
        store.putInt(VERSION_KEY, CURRENT)
    }
}
