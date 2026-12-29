package com.mgibson.loopinggame.core

/**
 * Serves games in passes: a run plays every game once, in random order, before any game plays a
 * second time, then every game a second time before any plays a third, and so on. Each pass is
 * shuffled afresh, and the same game never plays twice in a row, including across passes.
 *
 * The order also carries over between runs ([RotationStore]), so a short run doesn't keep showing the
 * same few games: a new run starts with the games the last runs haven't reached yet. That only
 * decides which games come first in a pass; it never lets a game repeat within one.
 */
class GameSelector(val pool: List<MiniGameID>, played: Set<MiniGameID> = emptySet(), last: MiniGameID? = null) {
    /** Games already served in the cycle that carries over between runs. */
    var played: Set<MiniGameID> = played.intersect(pool.toSet())
        private set
    var last: MiniGameID? = last
        private set
    /** Games served in this run's current pass. Not saved: every run starts its first pass fresh. */
    var pass: Set<MiniGameID> = emptySet()
        private set

    init {
        require(pool.isNotEmpty()) { "GameSelector needs at least one game" }
    }

    fun next(rng: SeededRNG): MiniGameID {
        if (pass.containsAll(pool)) pass = emptySet()
        if (played.containsAll(pool)) played = emptySet()
        var remaining = pool.filter { it !in pass }
        // Within the pass, games the carried-over cycle hasn't reached yet go first.
        val unseen = remaining.filter { it !in played }
        if (unseen.isNotEmpty()) remaining = unseen
        if (remaining.size > 1) remaining = remaining.filter { it != last }
        val id = remaining[rng.nextModulo(remaining.size)]
        played = played + id
        pass = pass + id
        last = id
        return id
    }
}

/** Saves the game cycle between runs. Every run shares the one cycle of all the games. */
object RotationStore {
    private const val PLAYED_KEY = "rotation.played"
    private const val LAST_KEY = "rotation.last"

    fun load(): GameSelector {
        val played = Storage.store.getString(PLAYED_KEY).orEmpty().split(",").mapNotNull { MiniGameID.fromRaw(it) }
        val last = Storage.store.getString(LAST_KEY)?.let { MiniGameID.fromRaw(it) }
        return GameSelector(MiniGameID.entries, played.toSet(), last)
    }

    fun save(selector: GameSelector) {
        Storage.store.putString(PLAYED_KEY, selector.played.map { it.rawValue }.sorted().joinToString(","))
        Storage.store.putString(LAST_KEY, selector.last?.rawValue)
    }
}
