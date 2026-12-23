package com.mgibson.loopinggame.ui.components

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.withFrameNanos
import kotlin.math.abs
import kotlin.math.min
import kotlin.math.roundToInt

/** Set by the run to freeze every mini game's simulation (e.g. during the "Ready" beat). */
val LocalGameLoopPaused = compositionLocalOf { false }

/**
 * How fast every mini game's simulation runs; 1 is normal. A run past tier 6 (`RunLevel`) sets it above
 * 1, which makes each step count for that much more time.
 */
val LocalGameSpeed = compositionLocalOf { 1.0 }

/**
 * Calls `step(dt)` at a fixed 120 Hz rate while `running` is true, the game isn't paused by the run
 * ([LocalGameLoopPaused]) and the composable is on screen. Swift's `.gameLoop(running:step:)`.
 */
@Composable
fun GameLoop(running: Boolean = true, step: (Double) -> Unit) {
    val paused = LocalGameLoopPaused.current
    val currentStep by rememberUpdatedState(step)
    val speed by rememberUpdatedState(LocalGameSpeed.current)
    val shouldRun = running && !paused
    LaunchedEffect(shouldRun) {
        if (!shouldRun) return@LaunchedEffect
        val fixedStep = 1.0 / 120.0
        val maxFrame = 0.1
        // A frame this close to a whole number of steps counts as exactly that many, so frame times
        // that wobble around a step don't alternate between 0 and 2 steps.
        val snapTolerance = 0.002
        var last: Long? = null
        var accumulator = 0.0
        while (true) {
            withFrameNanos { now ->
                val previous = last
                last = now
                if (previous == null) return@withFrameNanos
                val delta = min((now - previous) / 1e9, maxFrame)
                val wholeSteps = (delta / fixedStep).roundToInt()
                if (wholeSteps >= 1 && abs(delta - wholeSteps * fixedStep) < snapTolerance) {
                    repeat(wholeSteps) { currentStep(fixedStep * speed) }
                } else {
                    accumulator += delta
                    while (accumulator >= fixedStep) {
                        currentStep(fixedStep * speed)
                        accumulator -= fixedStep
                    }
                }
            }
        }
    }
}

/**
 * Holds a game's model (a plain mutable class ported from a Swift struct) and redraws whatever reads
 * it after every [update]. Read [model] in composition or inside a `Canvas`; change it only through
 * [update] (or [set]), which is what makes Compose redraw.
 */
class ModelState<T>(initial: T) {
    private val version = mutableIntStateOf(0)
    private var value: T = initial

    /** The model. Reading it subscribes the reader to changes. */
    val model: T
        get() {
            version.intValue
            return value
        }

    /** Mutates the model in place, then redraws. Returns what the block returns. */
    fun <R> update(block: T.() -> R): R {
        val result = value.block()
        version.intValue += 1
        return result
    }

    /** Replaces the model, then redraws. */
    fun set(newValue: T) {
        value = newValue
        version.intValue += 1
    }
}

/** `remember`s a [ModelState] built once from `init` (Swift's `_model = State(initialValue: ...)`). */
@Composable
fun <T> rememberModel(init: () -> T): ModelState<T> = remember { ModelState(init()) }

/** Freezes (or unfreezes) every [GameLoop] inside [content], and sets how fast they run. */
@Composable
fun GameLoopPaused(paused: Boolean, speed: Double = 1.0, content: @Composable () -> Unit) {
    CompositionLocalProvider(LocalGameLoopPaused provides paused, LocalGameSpeed provides speed, content = content)
}
