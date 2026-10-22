package com.mgibson.loopinggame.games.pictureselect

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.roundToIntAway
import kotlin.math.min

class PictureSelectPuzzle(
    val rule: PictureSelectRule,
    val tiles: List<PictureSelectItem>,
    val columns: Int,
    val goal: Goal,
) {
    sealed class Goal {
        /** Tile indices that match the rule (tap all of them, in any order). */
        data class Filter(val matches: Set<Int>) : Goal()

        /** Tile indices in the order they must be tapped. */
        data class Order(val order: List<Int>) : Goal()
    }
}

object PictureSelectGenerator {
    class Parameters(difficulty: Double) {
        private val tier = Tier.of(difficulty)

        /** Filter rounds: 3 columns x this many rows. */
        val filterRows: Int = tier.pick(4, 4, 5, 5, 6, 6)
        /** How many tiles match in a filter round (fewer when the rule has fewer matches). */
        val matches: IntRange = tier.pick(2..4, 3..4, 3..5, 3..5, 4..6, 4..6)
        /** Share of filter-round distractors drawn from the rule's "tempting" pool. */
        val temptingShare: Double = tier.pick(0.75, 0.85, 0.85, 0.9, 0.95, 1.0)
        /** Order rounds: this many items. */
        val orderCount: Int = tier.pick(5, 5, 6, 6, 6, 7)
        /** Minimum ratio between consecutive values in an order round. Never below 3. */
        val orderRatio: Double = 3.0
        /** Chance a round uses an order rule rather than a filter rule. */
        val orderChance: Double = 0.3
        /** Share of filter rounds that use a two-attribute ("combined") rule. */
        val combinedShare: Double = tier.pick(0.4, 0.5, 0.5, 0.6, 0.6, 0.7)
        /** Share of combined rounds whose second half is negated ("animals that can't fly"). */
        val negatedShare: Double = tier.pick(0.0, 0.0, 0.3, 0.4, 0.5, 0.5)

        // Tier table (tune here)
        //
        // Tier 1 is the old top tier. Grid is rows × columns (always 3 columns).
        // | Tier | Grid | Matches | Tricky decoys | Order rounds       | Combined rules | Of those, "not" rules |
        // |------|------|---------|---------------|--------------------|----------------|-----------------------|
        // | 1    | 4×3  | 2–4     | 0.75          | 5 items, ≥3× apart | 40%            | none                  |
        // | 2    | 4×3  | 3–4     | 0.85          | 5 items, ≥3× apart | 50%            | none                  |
        // | 3    | 5×3  | 3–5     | 0.85          | 6 items, ≥3× apart | 50%            | 30%                   |
        // | 4    | 5×3  | 3–5     | 0.9           | 6 items, ≥3× apart | 60%            | 40%                   |
        // | 5    | 6×3  | 4–6     | 0.95          | 6 items, ≥3× apart | 60%            | 50%                   |
        // | 6    | 6×3  | 4–6     | 1.0           | 7 items, ≥3× apart | 70%            | 50%                   |
        //
        // Player-paced: the biggest round (read the rule, scan 18 tiles, tap 6) takes a quick player
        // about 6s, inside the 8s reward.
    }

    const val FILTER_COLUMNS = 3

    fun make(difficulty: Double, rng: SeededRNG): PictureSelectPuzzle {
        val params = Parameters(difficulty)
        val pool = if (rng.chance(params.orderChance)) {
            PictureSelectRules.all.filter { it.isOrder }
        } else {
            val combined = rng.chance(params.combinedShare)
            val negated = combined && rng.chance(params.negatedShare)
            PictureSelectRules.all.filter { !it.isOrder && it.isCombined == combined && it.isNegated == negated }
        }
        val rule = pool[rng.nextInt(pool.size)]
        return make(rule, difficulty, rng)
    }

    fun make(rule: PictureSelectRule, difficulty: Double, rng: SeededRNG): PictureSelectPuzzle {
        val params = Parameters(difficulty)
        return when (val kind = rule.kind) {
            is PictureSelectRule.Kind.Filter -> makeFilter(rule, kind.matches, kind.tempting, params, rng)
            is PictureSelectRule.Kind.Order -> makeOrder(rule, kind.value, kind.ascending, params, rng)
        }
    }

    // Filter

    private fun makeFilter(
        rule: PictureSelectRule,
        matches: (PictureSelectItem) -> Boolean?,
        tempting: ((PictureSelectItem) -> Boolean)?,
        params: Parameters,
        rng: SeededRNG,
    ): PictureSelectPuzzle {
        val catalog = PictureSelectCatalog.all
        val matchPool = catalog.filter { matches(it) == true }
        val nonMatches = catalog.filter { matches(it) == false }
        check(matchPool.size >= 2) { "Rule ${rule.id} has too few matches" }

        val tileCount = FILTER_COLUMNS * params.filterRows
        val matchCount = rng.nextInt(matchRange(params.matches, matchPool.size))
        val distractorCount = tileCount - matchCount

        val chosenMatches = rng.shuffled(matchPool).take(matchCount)

        val isTempting = tempting ?: defaultTempting(chosenMatches)
        var temptingPool = rng.shuffled(nonMatches.filter(isTempting))
        if (rule.decoyHalves.isNotEmpty()) temptingPool = interleaved(temptingPool, rule.decoyHalves)
        val plainPool = rng.shuffled(nonMatches.filter { !isTempting(it) })
        val temptingCount = min(temptingPool.size, (params.temptingShare * distractorCount).roundToIntAway())

        val distractors = temptingPool.take(temptingCount).toMutableList()
        distractors += plainPool.take(distractorCount - distractors.size)
        if (distractors.size < distractorCount) {
            distractors += temptingPool.drop(temptingCount).take(distractorCount - distractors.size)
        }

        val tiles = rng.shuffled(chosenMatches + distractors)
        val matchNames = chosenMatches.map { it.name }.toSet()
        val matchIndices = tiles.indices.filter { tiles[it].name in matchNames }.toSet()
        return PictureSelectPuzzle(rule, tiles, FILTER_COLUMNS, PictureSelectPuzzle.Goal.Filter(matchIndices))
    }

    /** The tier's match range, clamped to how many items match the rule (at least 2). */
    fun matchRange(range: IntRange, poolSize: Int): IntRange = min(range.first, poolSize)..min(range.last, poolSize)

    /**
     * Reorders a shuffled pool so it alternates between groups (first group's first item, second group's
     * first item, ...). Keeps each group's shuffled order; no item appears twice.
     */
    private fun interleaved(pool: List<PictureSelectItem>, groups: List<(PictureSelectItem) -> Boolean>): List<PictureSelectItem> {
        val lists = groups.map { group -> pool.filter(group) }
        val result = mutableListOf<PictureSelectItem>()
        val seen = mutableSetOf<String>()
        for (i in 0 until (lists.maxOfOrNull { it.size } ?: 0)) {
            for (list in lists) {
                if (i < list.size && seen.add(list[i].name)) result += list[i]
            }
        }
        // Anything tempting that fits no group keeps its place at the end.
        result += pool.filter { seen.add(it.name) }
        return result
    }

    /** Without a rule-specific notion, items of the same broad kind as a match are the tempting ones. */
    private fun defaultTempting(matches: List<PictureSelectItem>): (PictureSelectItem) -> Boolean {
        val kinds = matches.map { broadKind(it) }.toSet()
        return { broadKind(it) in kinds }
    }

    private fun broadKind(item: PictureSelectItem): Int = when {
        item.isA(PictureSelectTag.ANIMAL) -> 0
        item.isA(PictureSelectTag.PLANT) -> 1
        item.isA(PictureSelectTag.FOOD) -> 2
        else -> 3
    }

    // Order

    private fun makeOrder(
        rule: PictureSelectRule,
        value: (PictureSelectItem) -> Double?,
        ascending: Boolean,
        params: Parameters,
        rng: SeededRNG,
    ): PictureSelectPuzzle {
        val ratio = params.orderRatio
        val count = params.orderCount
        val eligible = PictureSelectCatalog.all
            .mapNotNull { item -> value(item)?.let { item to it } }
            .sortedBy { it.second }

        // chain[i] = longest chain (each value >= ratio x the previous) starting at eligible[i].
        // Because values are sorted, the best next step is always the first item far enough above.
        val chain = IntArray(eligible.size) { 1 }
        for (i in eligible.indices.reversed()) {
            val next = eligible.indices.firstOrNull { it > i && eligible[it].second >= eligible[i].second * ratio }
            if (next != null) chain[i] = 1 + chain[next]
        }

        // Build a random chain of `count` items, only stepping to items that can still complete it.
        val picked = mutableListOf<Int>()
        var candidates = eligible.indices.filter { chain[it] >= count }
        check(candidates.isNotEmpty()) { "Rule ${rule.id} can't build an order of $count" }
        while (picked.size < count) {
            val index = candidates[rng.nextInt(candidates.size)]
            picked += index
            val remaining = count - picked.size
            val floor = eligible[index].second * ratio
            candidates = eligible.indices.filter { it > index && eligible[it].second >= floor && chain[it] >= remaining }
        }

        val items = picked.map { eligible[it].first }
        val tiles = rng.shuffled(items)
        val sortedNames = (if (ascending) items else items.reversed()).map { it.name }
        val order = sortedNames.map { name -> tiles.indexOfFirst { it.name == name } }
        val columns = if (count == 4) 2 else 3
        return PictureSelectPuzzle(rule, tiles, columns, PictureSelectPuzzle.Goal.Order(order))
    }
}

class PictureSelectModel(val puzzle: PictureSelectPuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    /** Tile indices tapped correctly, in tap order. */
    var selected: List<Int> = emptyList()
        private set
    /** The tile that ended the round, if it was a wrong tap. */
    var wrongTile: Int? = null
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set

    /** 1-based position for order rounds, null if not yet tapped. */
    fun orderNumber(tile: Int): Int? = selected.indexOf(tile).takeIf { it >= 0 }?.plus(1)

    fun tap(tile: Int) {
        if (outcome != Outcome.PLAYING || tile !in puzzle.tiles.indices || tile in selected) return
        val correct = when (val goal = puzzle.goal) {
            is PictureSelectPuzzle.Goal.Filter -> tile in goal.matches
            is PictureSelectPuzzle.Goal.Order -> goal.order[selected.size] == tile
        }
        if (correct) {
            selected = selected + tile
            val total = when (val goal = puzzle.goal) {
                is PictureSelectPuzzle.Goal.Filter -> goal.matches.size
                is PictureSelectPuzzle.Goal.Order -> goal.order.size
            }
            if (selected.size == total) outcome = Outcome.WON
        } else {
            wrongTile = tile
            outcome = Outcome.LOST
        }
    }
}
