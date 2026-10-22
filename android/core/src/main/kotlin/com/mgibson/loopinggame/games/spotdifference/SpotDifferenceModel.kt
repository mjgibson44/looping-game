package com.mgibson.loopinggame.games.spotdifference

class SpotDifferenceModel(val puzzle: SpotDifferencePuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    var outcome: Outcome = Outcome.PLAYING
        private set
    var tappedIndex: Int? = null
        private set

    fun tap(index: Int) {
        if (outcome != Outcome.PLAYING || index !in puzzle.cells.indices) return
        tappedIndex = index
        outcome = if (puzzle.cells[index] == puzzle.target) Outcome.WON else Outcome.LOST
    }
}
