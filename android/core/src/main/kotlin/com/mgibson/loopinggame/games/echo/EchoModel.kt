package com.mgibson.loopinggame.games.echo

/**
 * Watch phase: the sequence plays itself, one lit pad per step, driven by `step(dt)`. Repeat phase: the
 * player taps it back. Wins the moment the whole sequence is entered; a wrong pad loses at once.
 */
class EchoModel(val puzzle: EchoPuzzle) {
    enum class Phase { WATCHING, REPEATING }
    enum class Outcome { PLAYING, WON, LOST }

    var time: Double = 0.0
        private set
    var phase: Phase = Phase.WATCHING
        private set
    /** How many steps of the sequence have started playing. The view plays a note each time it grows. */
    var stepsStarted = 0
        private set
    /** Pads the player has entered correctly so far. */
    var entered: List<Int> = emptyList()
        private set
    /** The pad tapped out of turn, if the round was lost. */
    var wrongPad: Int? = null
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set
    private var lastPressPad: Int? = null
    private var lastPressTime: Double = 0.0

    fun copy(): EchoModel = EchoModel(puzzle).also {
        it.time = time
        it.phase = phase
        it.stepsStarted = stepsStarted
        it.entered = entered
        it.wrongPad = wrongPad
        it.outcome = outcome
        it.lastPressPad = lastPressPad
        it.lastPressTime = lastPressTime
    }

    /** The pad the player should have tapped, once a wrong pad has lost the round. */
    val expectedPad: Int?
        get() {
            if (outcome != Outcome.LOST || entered.size >= puzzle.sequence.size) return null
            return puzzle.sequence[entered.size]
        }

    /** The pad lit right now: the sequence's current step while watching, the last tap while repeating. */
    val litPad: Int?
        get() = when (phase) {
            Phase.WATCHING -> puzzle.litStep(time)?.let { puzzle.sequence[it] }
            Phase.REPEATING -> {
                val pad = lastPressPad
                if (pad != null && time - lastPressTime < PRESS_FLASH) pad else null
            }
        }

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING) return
        time += dt
        if (phase != Phase.WATCHING) return
        while (stepsStarted < puzzle.sequence.size && time >= puzzle.onset(stepsStarted)) {
            stepsStarted += 1
        }
        if (time >= puzzle.playbackDuration) {
            stepsStarted = puzzle.sequence.size
            phase = Phase.REPEATING
        }
    }

    /**
     * The player tapped `pad`. Returns false when the tap is ignored (still watching, or the round is
     * over), so the view only sounds taps that count.
     */
    fun press(pad: Int): Boolean {
        if (phase != Phase.REPEATING || outcome != Outcome.PLAYING || pad !in 0 until EchoPuzzle.PAD_COUNT) return false
        lastPressPad = pad
        lastPressTime = time
        if (pad == puzzle.sequence[entered.size]) {
            entered = entered + pad
            if (entered.size == puzzle.sequence.size) outcome = Outcome.WON
        } else {
            wrongPad = pad
            outcome = Outcome.LOST
        }
        return true
    }

    companion object {
        /** Seconds a pad the player tapped stays lit. */
        const val PRESS_FLASH = 0.25
        /** Seconds between a win and the round reporting (all pads lit). It counts against the bank. */
        const val WIN_HOLD = 0.45
    }
}

/** Grid geometry shared by the view and its tests. */
object EchoLayout {
    /**
     * The pad under (x, y) in a square 2×2 grid `side` wide. A touch in the gap between pads goes to the
     * nearer one.
     */
    fun pad(x: Double, y: Double, side: Double): Int {
        if (side <= 0) return 0
        val column = if (x < side / 2) 0 else 1
        val row = if (y < side / 2) 0 else 1
        return row * 2 + column
    }
}
