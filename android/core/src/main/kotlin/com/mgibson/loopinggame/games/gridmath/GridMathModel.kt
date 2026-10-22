package com.mgibson.loopinggame.games.gridmath

/**
 * Tap cells to toggle them. Wins the moment the selected cells sum to the target. Loses the moment a
 * tap leaves a selection that no longer fits inside any winning subset: the sum passes the target, or
 * no mix of the cells left can make up the difference. Deselecting never loses (a subset of a selection
 * that fits a winning subset still fits it).
 */
class GridMathModel(val puzzle: GridMathPuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    var selected: Set<Int> = emptySet()
        private set
    /** The tap that lost the round. */
    var wrongCell: Int? = null
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set

    val selectedSum: Int get() = selected.sumOf { puzzle.values[it] }

    fun copy(): GridMathModel = GridMathModel(puzzle).also {
        it.selected = selected
        it.wrongCell = wrongCell
        it.outcome = outcome
    }

    fun toggle(index: Int) {
        if (outcome != Outcome.PLAYING || index !in puzzle.values.indices) return
        if (index in selected) {
            selected = selected - index
            return
        }
        selected = selected + index
        if (selectedSum == puzzle.target) {
            outcome = Outcome.WON
        } else if (!puzzle.canComplete(selected)) {
            wrongCell = index
            outcome = Outcome.LOST
        }
    }
}
