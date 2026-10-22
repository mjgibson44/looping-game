package com.mgibson.loopinggame.games.gridmemory

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier

/** A square grid with some tiles lit. Tiles are numbered row-major: `index = row * size + column`. */
data class GridMemoryPuzzle(
    /** Tiles per side. */
    val size: Int,
    /** The lit tiles, sorted ascending, all distinct and inside the grid. */
    val lit: List<Int>,
    /**
     * Decoy tiles shown in a second colour while studying, to be ignored. Sorted, distinct and never
     * lit. Empty below tier 3.
     */
    val decoys: List<Int> = emptyList(),
    /** Seconds the lit tiles stay visible before they flip back over. */
    val studyDuration: Double,
) {
    val cellCount: Int get() = size * size

    fun row(of: Int): Int = of / size
    fun column(of: Int): Int = of % size
}

object GridMemoryGenerator {
    /** The biggest grid any tier uses (the view is sized for this on an iPhone SE). */
    const val MAX_SIZE = 6

    data class Settings(
        /** Tiles per side. */
        val size: Int,
        /** Lit tiles to remember. */
        val litCount: Int,
        /** Decoy tiles in the other colour, shown with the lit ones. */
        val decoyCount: Int,
        /** At most this many lit tiles share one row or one column, so the pattern is never a trivial full line. */
        val maxPerLine: Int,
        val studyDuration: Double,
    )

    /**
     * Tier 1 is the old tier 3. From tier 3, decoys in a second colour join the lit tiles and the
     * player taps only the lit (blue) ones.
     *
     * | Tier | Grid | Lit | Decoys | Max per row/column | Study time |
     * |------|------|-----|--------|--------------------|------------|
     * | 1    | 5×5  | 7   | 0      | 3                  | 1.5s       |
     * | 2    | 5×5  | 8   | 0      | 3                  | 1.6s       |
     * | 3    | 5×5  | 7   | 3      | 3                  | 1.8s       |
     * | 4    | 5×5  | 8   | 4      | 3                  | 1.9s       |
     * | 5    | 6×6  | 9   | 4      | 3                  | 2.0s       |
     * | 6    | 6×6  | 10  | 5      | 3                  | 2.0s       |
     *
     * Study time starts once the tiles have flipped up (the first game loop step), so the run's Ready
     * beat never adds to it. The longest round (2s, then 10 taps) fits well inside the 9s reward.
     */
    fun settings(tier: Tier): Settings = tier.pick(
        Settings(5, 7, 0, 3, 1.5),
        Settings(5, 8, 0, 3, 1.6),
        Settings(5, 7, 3, 3, 1.8),
        Settings(5, 8, 4, 3, 1.9),
        Settings(6, 9, 4, 3, 2.0),
        Settings(6, 10, 5, 3, 2.0),
    )

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    /**
     * Picks the lit tiles one at a time from the tiles whose row and column still have room. With the
     * table above this can never run out of options. Decoys then go on any unlit tiles.
     */
    fun make(difficulty: Double, rng: SeededRNG): GridMemoryPuzzle {
        val settings = settings(difficulty)
        val size = settings.size
        val rowCounts = IntArray(size)
        val columnCounts = IntArray(size)
        val lit = mutableListOf<Int>()

        repeat(settings.litCount) {
            val open = (0 until size * size).filter { index ->
                index !in lit &&
                    rowCounts[index / size] < settings.maxPerLine &&
                    columnCounts[index % size] < settings.maxPerLine
            }
            if (open.isEmpty()) return@repeat
            val pick = open[rng.nextInt(open.size)]
            lit.add(pick)
            rowCounts[pick / size] += 1
            columnCounts[pick % size] += 1
        }

        val unlit = rng.shuffled((0 until size * size).filter { it !in lit })
        val decoys = unlit.take(settings.decoyCount)
        return GridMemoryPuzzle(size, lit.sorted(), decoys.sorted(), settings.studyDuration)
    }
}
