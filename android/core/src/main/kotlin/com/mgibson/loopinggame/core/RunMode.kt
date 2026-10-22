package com.mgibson.loopinggame.core

/** How a run is lost. */
enum class RunStyle(val rawValue: String, val title: String) {
    /** The time bank: wins add time, losses cost it, and the run ends when it runs out. */
    TIMED("timed", "Timed"),
    /** No clock. Every loss costs one of three lives; a long enough streak wins one back. */
    LIVES("lives", "Lives");

    companion object {
        /** A saved style from a newer build (or the retired Infinite style) falls back to Timed. */
        fun fromRaw(raw: String?): RunStyle = entries.firstOrNull { it.rawValue == raw } ?: TIMED
    }
}

/** The tier a run starts at. */
enum class RunDifficulty(val rawValue: String, val title: String, val startTier: Tier) {
    CLASSIC("classic", "Classic", Tier.ONE),
    EXPERT("expert", "Expert", Tier.FOUR);

    companion object {
        fun fromRaw(raw: String?): RunDifficulty = entries.firstOrNull { it.rawValue == raw } ?: CLASSIC
    }
}

/** The settings picked before a run. Each mode has its own best score. */
data class RunMode(val style: RunStyle = RunStyle.TIMED, val difficulty: RunDifficulty = RunDifficulty.CLASSIC) {
    /** "Classic Timed". */
    val title: String get() = "${difficulty.title} ${style.title}"

    /**
     * "all.timed.classic", for storage keys. The "all." matches the iOS app, which kept it from when
     * runs could be limited to a pack of games.
     */
    val key: String get() = "all.${style.rawValue}.${difficulty.rawValue}"

    /** The rules this mode's games play by. */
    val rules: MiniGameRules
        get() = when (style) {
            RunStyle.TIMED -> MiniGameRules(expert = difficulty == RunDifficulty.EXPERT)
            RunStyle.LIVES -> MiniGameRules(
                bonuses = false,
                hardcore = difficulty == RunDifficulty.EXPERT,
                expert = difficulty == RunDifficulty.EXPERT,
            )
        }

    companion object {
        /** Classic Timed: the original game. */
        val standard = RunMode()

        /** The four modes, in the order the Play menu lists them. */
        val all: List<RunMode> = RunDifficulty.entries.flatMap { difficulty ->
            RunStyle.entries.map { RunMode(it, difficulty) }
        }

        fun fromKey(key: String?): RunMode? = all.firstOrNull { it.key == key }
    }
}

/** Remembers the last settings picked, so Play starts with them. */
object RunModeStore {
    private const val KEY = "runMode"

    var last: RunMode
        get() = RunMode.fromKey(Storage.store.getString(KEY)) ?: RunMode.standard
        set(value) = Storage.store.putString(KEY, value.key)
}
