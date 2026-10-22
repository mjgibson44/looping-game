package com.mgibson.loopinggame.games.sandwich

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier

enum class SandwichIngredient {
    LETTUCE, TOMATO, CHEESE, PATTY, BACON, ONION, PICKLES, EGG, HAM, AVOCADO;

    /** "Lettuce", "Tomato", ... (Swift's `rawValue.capitalized`). */
    val title: String get() = name.lowercase().replaceFirstChar { it.uppercase() }
}

/** One sandwich to rebuild: the fillings from the bottom bun up, and the ingredients on offer. */
data class SandwichPuzzle(
    /** Fillings in order, bottom to top. The buns are implied. */
    val layers: List<SandwichIngredient>,
    /** The ingredient grid, row by row. */
    val grid: List<SandwichIngredient>,
    /** Seconds the finished sandwich is shown before it's taken apart. */
    val studyDuration: Double,
) {
    companion object {
        const val COLUMNS = 3
    }
}

object SandwichGenerator {
    data class Settings(
        /** Fillings between the buns. */
        val layers: Int,
        /** Ingredients in the grid (a multiple of 3). */
        val gridSize: Int,
        /** Whether a filling can appear twice (never twice in a row). */
        val repeats: Boolean,
        val studyDuration: Double,
    )

    /**
     * Per-tier settings. Edit here to tune. Six fillings at most: seven was too many to hold in mind at a
     * glance.
     */
    fun settings(tier: Tier): Settings = tier.pick(
        //       layers grid repeats study
        Settings(4, 6, false, 4.5),
        Settings(5, 6, false, 4.5),
        Settings(5, 9, true, 5.0),
        Settings(6, 9, true, 5.5),
        Settings(6, 9, true, 5.0),
        Settings(6, 9, true, 4.5),
    )

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    fun make(difficulty: Double, rng: SeededRNG): SandwichPuzzle {
        val settings = settings(difficulty)
        val grid = rng.shuffled(SandwichIngredient.entries).take(settings.gridSize)
        val layers: List<SandwichIngredient>
        if (settings.repeats) {
            val built = mutableListOf<SandwichIngredient>()
            while (built.size < settings.layers) {
                val options = grid.filter { it != built.lastOrNull() }
                built.add(rng.pick(options))
            }
            layers = built
        } else {
            layers = rng.shuffled(grid).take(settings.layers)
        }
        return SandwichPuzzle(layers, grid, settings.studyDuration)
    }
}
