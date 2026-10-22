package com.mgibson.loopinggame.games.echo

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.changedToDown
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlinx.coroutines.delay
import kotlin.math.min

private val SPACING = 10.dp
private val INSET = 10.dp

private enum class PadMode { IDLE, LIT, WRONG, EXPECTED }

@Composable
fun EchoView(ctx: MiniGameContext) {
    val game = rememberModel { EchoModel(EchoGenerator.make(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val isWatching = model.phase == EchoModel.Phase.WATCHING
    val isPlaying = model.outcome == EchoModel.Outcome.PLAYING

    // Runs through the repeat phase too, so a tapped pad's flash fades on the game clock.
    GameLoop(running = isPlaying) { dt ->
        game.update {
            val started = stepsStarted
            step(dt)
            for (index in started until stepsStarted) Sound.note(EchoPuzzle.padNotes[puzzle.sequence[index]])
        }
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == EchoModel.Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (outcome == EchoModel.Outcome.LOST) Haptics.thud()
        // Long enough on a loss to see the wrong pad and the right one.
        delay(if (outcome == EchoModel.Outcome.LOST) 900L else (EchoModel.WIN_HOLD * 1000).toLong())
        ctx.finish(if (outcome == EchoModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold(if (isWatching) "Watch" else "Repeat it") {
        Column(
            Modifier.fillMaxSize(),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically),
        ) {
            Pips(game, Modifier.miniGamePlayArea())
            Board(game, Modifier.weight(1f, fill = false))
        }
    }
}

/**
 * One pip per step. Watching: the sounding step lights up and played ones dim. Repeating: each entered
 * step fills a pip, the next one is tinted, and a wrong one turns red.
 */
@Composable
private fun Pips(game: ModelState<EchoModel>, modifier: Modifier) {
    // Read here, not passed in: the model is one mutable object, so a parameter would never look changed.
    val model = game.model
    Row(modifier.height(22.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        for (index in model.puzzle.sequence.indices) {
            Box(Modifier.size(16.dp).background(pipFill(model, index), CircleShape))
        }
    }
}

private fun pipFill(model: EchoModel, index: Int): Color {
    if (model.phase == EchoModel.Phase.WATCHING) {
        if (model.puzzle.litStep(model.time) == index) return Theme.accent
        if (index < model.stepsStarted) return Theme.ink.copy(alpha = 0.25f)
        return Theme.surfaceStrong
    }
    if (index < model.entered.size) return Theme.accent
    if (index == model.entered.size) {
        return if (model.outcome == EchoModel.Outcome.LOST) Theme.failure else Theme.accent.copy(alpha = 0.3f)
    }
    return Theme.surfaceStrong
}

@Composable
private fun Board(game: ModelState<EchoModel>, modifier: Modifier) {
    BoxWithConstraints(modifier, contentAlignment = Alignment.Center) {
        val side = min(maxWidth.value, maxHeight.value).dp
        Box(
            Modifier
                .size(side)
                .background(Theme.surface, RoundedCornerShape(Theme.cornerRadius))
                .padding(INSET)
                // Reports every finger's landing point immediately, so nothing waits for it to move or lift.
                .pointerInput(Unit) {
                    awaitPointerEventScope {
                        while (true) {
                            val event = awaitPointerEvent()
                            for (change in event.changes) {
                                if (!change.changedToDown()) continue
                                change.consume()
                                val pad = EchoLayout.pad(change.position.x.toDouble(), change.position.y.toDouble(), size.width.toDouble())
                                if (game.update { press(pad) }) Sound.note(EchoPuzzle.padNotes[pad])
                            }
                        }
                    }
                },
        ) {
            val model = game.model
            Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(SPACING)) {
                for (row in 0 until 2) {
                    Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(SPACING)) {
                        for (column in 0 until 2) {
                            Pad(row * 2 + column, mode(model, row * 2 + column), Modifier.weight(1f).fillMaxSize())
                        }
                    }
                }
            }
        }
    }
}

private fun mode(model: EchoModel, pad: Int): PadMode {
    if (pad == model.wrongPad) return PadMode.WRONG
    if (pad == model.expectedPad) return PadMode.EXPECTED
    if (model.outcome == EchoModel.Outcome.WON || (model.outcome == EchoModel.Outcome.PLAYING && model.litPad == pad)) return PadMode.LIT
    return PadMode.IDLE
}

/** Dim until lit. A wrong tap turns its pad red with a cross; the pad that was due gets a tick. */
@Composable
private fun Pad(pad: Int, mode: PadMode, modifier: Modifier) {
    val base = if (mode == PadMode.WRONG) Theme.failure else Color(EchoPalette.colors[pad])
    // Dark mode needs a brighter dim state for the deep blue pad to read against the panel.
    val alpha = if (mode == PadMode.IDLE) (if (Theme.isDark) 0.45f else 0.3f) else 1f
    val fill by animateColorAsState(base.copy(alpha = alpha), tween(80), label = "pad")
    Box(modifier.background(fill, RoundedCornerShape(Theme.cornerRadius)), contentAlignment = Alignment.Center) {
        if (mode == PadMode.WRONG || mode == PadMode.EXPECTED) {
            Icon(
                if (mode == PadMode.WRONG) Icons.Filled.Close else Icons.Filled.Check,
                null,
                tint = if (mode == PadMode.WRONG) Color.White else Color(EchoPalette.iconColors[pad]),
                modifier = Modifier.size(52.dp),
            )
        }
    }
}
