package com.mgibson.loopinggame.core

import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin

/**
 * Synthesised sound effects, so the app ships no audio files. Every sound is rendered once into a
 * buffer and handed to the platform's [SoundBackend], which plays it with low latency.
 *
 * `Haptics.tap()`, `thud()`, `success()`, `failure()` and `warning()` also play their matching sound,
 * so most games get sound for free. Call `Sound.play` directly for anything else.
 */
object Sound {
    enum class Effect {
        /** A light click for button presses and taps. */
        TAP,
        /** A dull knock for impacts and mistakes. */
        THUD,
        /** A short rising two-note chime for a win. */
        SUCCESS,
        /** A falling buzz for a loss. */
        FAILURE,
        /** A single high blip, e.g. a countdown or a gate passed. */
        TICK,
        /** A soft bubble pop, e.g. a tile or shape cleared. */
        POP,
        /** A filtered-noise rush, e.g. a swing or a ski turn. */
        WHOOSH,
        /** A rising arpeggio for the "Getting harder" splash. */
        TIER_UP,
        /** A slow falling phrase for the end of a run. */
        GAME_OVER,
        /** A bright, quick sparkle for a bonus earned inside a game. */
        BONUS,
        /** A short fanfare for every 5 wins in a row. */
        STREAK,
    }

    /** Plays rendered sounds. [load] is called once per sound before it's first played. */
    interface Backend {
        fun load(key: String, samples: FloatArray, sampleRate: Int)
        fun play(key: String)
    }

    const val SAMPLE_RATE = 44_100
    private const val ENABLED_KEY = "soundEnabled"

    var backend: Backend? = null
        set(value) {
            field = value
            loaded.clear()
        }
    private val loaded = mutableSetOf<String>()

    /** The player's setting (on by default). */
    var isEnabled: Boolean
        get() = Storage.store.getBoolean(ENABLED_KEY) ?: true
        set(value) = Storage.store.putBoolean(ENABLED_KEY, value)

    fun play(effect: Effect) {
        if (!isEnabled) return
        playKey("fx.${effect.name}") { render(effect) }
    }

    /** C major from C4 to E5: C D E F G A B C D E. */
    val noteFrequencies = listOf(261.63, 293.66, 329.63, 349.23, 392.0, 440.0, 493.88, 523.25, 587.33, 659.25)

    /** Number of piano notes available to [note]. */
    val noteCount: Int get() = noteFrequencies.size

    /** Plays piano key `index` (0 = C4, then the white keys up to E5 in a C major scale). */
    fun note(index: Int) {
        if (!isEnabled || index !in noteFrequencies.indices) return
        playKey("note.$index") { piano(noteFrequencies[index]) }
    }

    /** Plays the piano tone for MIDI note `midi` (60 = C4, 61 = C♯4, ...), any key including the sharps. */
    fun tone(midi: Int) {
        if (!isEnabled) return
        playKey("tone.$midi") { piano(toneFrequency(midi)) }
    }

    /** Renders these MIDI notes now, so the first `tone(midi)` of each is on time. */
    fun prepareTones(midiNotes: List<Int>) {
        for (midi in midiNotes) ensureLoaded("tone.$midi") { piano(toneFrequency(midi)) }
    }

    /** Renders every effect and note ahead of time, so the first of each is on time. */
    fun prepare() {
        for (effect in Effect.entries) ensureLoaded("fx.${effect.name}") { render(effect) }
        for ((index, frequency) in noteFrequencies.withIndex()) ensureLoaded("note.$index") { piano(frequency) }
    }

    private fun toneFrequency(midi: Int) = 440 * 2.0.pow((midi - 69) / 12.0)

    private fun playKey(key: String, render: () -> FloatArray) {
        val backend = backend ?: return
        ensureLoaded(key, render)
        backend.play(key)
    }

    private fun ensureLoaded(key: String, render: () -> FloatArray) {
        val backend = backend ?: return
        if (loaded.add(key)) backend.load(key, render(), SAMPLE_RATE)
    }

    // Synthesis

    /** A soft electric-piano tone: a few decaying harmonics with a quick attack. */
    fun piano(frequency: Double): FloatArray = makeBuffer(0.7) { t ->
        val attack = min(1.0, t / 0.006)
        val body = sin(2 * PI * frequency * t) * exp(-t / 0.35) +
            0.35 * sin(2 * PI * frequency * 2 * t) * exp(-t / 0.18) +
            0.12 * sin(2 * PI * frequency * 3 * t) * exp(-t / 0.09)
        attack * body * 0.32
    }

    fun render(effect: Effect): FloatArray {
        val noise = NoiseSource()
        return when (effect) {
            Effect.TAP -> makeBuffer(0.04) { t -> sin(2 * PI * 1_400 * t) * exp(-t / 0.008) * 0.25 }
            Effect.THUD -> makeBuffer(0.16) { t ->
                val tone = sin(2 * PI * 140 * exp(-t / 0.08) * t)
                (0.8 * tone + 0.2 * noise.next() * exp(-t / 0.015)) * exp(-t / 0.05) * 0.5
            }
            Effect.SUCCESS -> makeBuffer(0.32) { t ->
                val frequency = if (t < 0.1) 659.25 else 987.77 // E5 then B5
                val local = if (t < 0.1) t else t - 0.1
                bell(frequency, local) * 0.35
            }
            Effect.FAILURE -> makeBuffer(0.38) { t ->
                val frequency = 220 - 90 * t / 0.38
                val square = if (sin(2 * PI * frequency * t) >= 0) 1.0 else -1.0
                square * exp(-t / 0.18) * 0.16
            }
            Effect.TICK -> makeBuffer(0.06) { t -> sin(2 * PI * 1_760 * t) * exp(-t / 0.018) * 0.22 }
            Effect.POP -> makeBuffer(0.09) { t ->
                val frequency = 500 + 900 * t / 0.09
                sin(2 * PI * frequency * t) * exp(-t / 0.03) * 0.3
            }
            Effect.WHOOSH -> {
                var smoothed = 0.0
                makeBuffer(0.25) { t ->
                    // Low-passed noise that swells and fades.
                    smoothed += (noise.next() - smoothed) * 0.08
                    smoothed * sin(PI * t / 0.25) * 0.9
                }
            }
            Effect.TIER_UP -> makeBuffer(0.6) { t ->
                val steps = listOf(523.25, 659.25, 783.99, 1_046.5) // C E G C
                val index = min((t / 0.12).toInt(), steps.size - 1)
                bell(steps[index], t - index * 0.12) * 0.3
            }
            Effect.GAME_OVER -> makeBuffer(0.9) { t ->
                val steps = listOf(392.0, 329.63, 261.63) // G E C
                val index = min((t / 0.22).toInt(), steps.size - 1)
                bell(steps[index], t - index * 0.22) * 0.32
            }
            Effect.BONUS -> makeBuffer(0.34) { t ->
                val steps = listOf(1_318.5, 1_568.0, 2_093.0) // E6 G6 C7, fast
                val index = min((t / 0.055).toInt(), steps.size - 1)
                bell(steps[index], t - index * 0.055) * 0.24
            }
            Effect.STREAK -> makeBuffer(0.75) { t ->
                // "Da-da-DAA": two short G5s, then a held C6 with a fifth above it.
                if (t < 0.2) {
                    bell(783.99, t % 0.1) * 0.3
                } else {
                    val local = t - 0.2
                    (bell(1_046.5, local, 0.25) + 0.5 * bell(1_568.0, local, 0.25)) * 0.24
                }
            }
        }
    }

    /** A struck tone with a quick attack and a soft overtone. */
    private fun bell(frequency: Double, t: Double, decay: Double = 0.12): Double {
        val attack = min(1.0, t / 0.004)
        return attack * (sin(2 * PI * frequency * t) + 0.3 * sin(2 * PI * frequency * 2.01 * t)) * exp(-t / decay)
    }

    private inline fun makeBuffer(duration: Double, sample: (Double) -> Double): FloatArray {
        val frames = (duration * SAMPLE_RATE).toInt()
        val buffer = FloatArray(frames) { i -> sample(i.toDouble() / SAMPLE_RATE).toFloat() }
        // Fade the last few milliseconds so nothing clicks.
        val fade = min(frames, (0.004 * SAMPLE_RATE).toInt())
        for (k in 0 until fade) buffer[frames - 1 - k] *= k.toFloat() / fade
        return buffer
    }

    /** A tiny deterministic noise generator for synthesis (xorshift32). */
    private class NoiseSource {
        private var state = 0x1234_5678

        /** White noise in -1...1. */
        fun next(): Double {
            state = state xor (state shl 13)
            state = state xor (state ushr 17)
            state = state xor (state shl 5)
            return (state.toLong() and 0xFFFF_FFFFL).toDouble() / 0xFFFF_FFFFL.toDouble() * 2 - 1
        }
    }
}
