package com.mgibson.loopinggame.games.piano

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Hearing
import androidx.compose.material.icons.filled.MusicNote
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.changedToDown
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlinx.coroutines.delay
import kotlin.math.min

@Composable
fun PianoView(ctx: MiniGameContext) {
    val game = rememberModel { PianoModel(PianoGenerator.make(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    var celebrate by remember { mutableStateOf(false) }
    val model = game.model
    val isListening = model.phase == PianoModel.Phase.LISTENING
    val isPlaying = model.outcome == PianoModel.Outcome.PLAYING

    // Runs through the input phase too, so a pressed key's flash fades on the game clock.
    GameLoop(running = isPlaying) { dt ->
        val started = game.model.notesStarted
        game.update { step(dt) }
        val current = game.model
        for (index in started until current.notesStarted) Sound.note(current.puzzle.notes[index])
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == PianoModel.Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (outcome == PianoModel.Outcome.WON) celebrate = true else Haptics.thud()
        // Long enough on a loss to see the wrong key and the right one.
        delay(if (outcome == PianoModel.Outcome.LOST) 900 else 450)
        ctx.finish(if (outcome == PianoModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    // Listening: the pip for the sounding note lights up, and played ones dim. Playing back: each entered
    // note fills a pip, the next one is tinted, and a wrong one turns red.
    val lit = model.puzzle.litNote(model.time)
    val pips = List(model.puzzle.notes.size) { index ->
        if (isListening) {
            when {
                lit == index -> Theme.accent
                index < model.notesStarted -> Theme.ink.copy(alpha = 0.25f)
                else -> Theme.surfaceStrong
            }
        } else {
            when {
                index < model.entered.size -> Theme.accent
                index == model.entered.size ->
                    if (model.outcome == PianoModel.Outcome.LOST) Theme.failure else Theme.accent.copy(alpha = 0.3f)
                else -> Theme.surfaceStrong
            }
        }
    }

    MiniGameScaffold(if (isListening) "Listen" else "Play it back") {
        Column(Modifier.fillMaxSize()) {
            StatusCard(model.outcome, isListening, pips)
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.BottomCenter) {
                PianoKeyboard(
                    keyCount = model.puzzle.keyCount,
                    flash = if (isPlaying) model.flash else null,
                    wrongKey = model.wrongKey,
                    expectedKey = model.expectedKey,
                    celebrate = celebrate,
                    modifier = Modifier.padding(top = 12.dp).fillMaxWidth().heightIn(max = 400.dp).fillMaxHeight(),
                ) { key -> if (game.update { press(key) }) Sound.note(key) }
            }
        }
    }
}

/** A listening / playing icon and one pip per note. */
@Composable
private fun StatusCard(outcome: PianoModel.Outcome, isListening: Boolean, pips: List<Color>) {
    val symbol = when (outcome) {
        PianoModel.Outcome.WON -> Icons.Filled.CheckCircle
        PianoModel.Outcome.LOST -> Icons.Filled.Cancel
        PianoModel.Outcome.PLAYING -> if (isListening) Icons.Filled.Hearing else Icons.Filled.TouchApp
    }
    val color = when (outcome) {
        PianoModel.Outcome.WON -> Theme.success
        PianoModel.Outcome.LOST -> Theme.failure
        PianoModel.Outcome.PLAYING -> Theme.mutedInk
    }
    Column(
        Modifier
            .fillMaxWidth()
            .background(Theme.surface, RoundedCornerShape(Theme.cornerRadius))
            .padding(vertical = 16.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Box(Modifier.height(40.dp), contentAlignment = Alignment.Center) {
            Icon(symbol, null, tint = color, modifier = Modifier.size(38.dp))
        }
        Row(Modifier.height(22.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            for (fill in pips) Box(Modifier.size(16.dp).background(fill, CircleShape))
        }
    }
}

private val KEY_SPACING = 5.dp
private val KEY_INSET = 10.dp
private val LANE_HEIGHT = 44.dp

/**
 * The keyboard on a flat panel, with a lane above it where a note rises from a lit key. Touches go to the
 * white key under the finger the moment they land (several fingers at once).
 */
@Composable
private fun PianoKeyboard(
    keyCount: Int,
    flash: PianoModel.Flash?,
    wrongKey: Int?,
    expectedKey: Int?,
    celebrate: Boolean,
    modifier: Modifier,
    onPress: (Int) -> Unit,
) {
    val press by rememberUpdatedState(onPress)
    Column(modifier) {
        // The note lane: slots line up with the keys below (same inset and spacing).
        Row(
            Modifier.fillMaxWidth().height(LANE_HEIGHT).padding(horizontal = KEY_INSET),
            horizontalArrangement = Arrangement.spacedBy(KEY_SPACING),
        ) {
            for (key in 0 until keyCount) {
                Box(Modifier.weight(1f).fillMaxHeight(), contentAlignment = Alignment.Center) {
                    if (flash != null && flash.key == key && wrongKey == null) FloatingNote(flash.progress)
                }
            }
        }
        Box(
            Modifier
                .fillMaxWidth()
                .weight(1f)
                .background(Theme.surface, RoundedCornerShape(Theme.cornerRadius))
                .padding(KEY_INSET),
        ) {
            BoxWithConstraints(
                Modifier
                    .fillMaxSize()
                    .pointerInput(keyCount) {
                        awaitPointerEventScope {
                            while (true) {
                                val event = awaitPointerEvent()
                                for (change in event.changes) {
                                    if (!change.changedToDown()) continue
                                    change.consume()
                                    press(PianoLayout.key(change.position.x.toDouble(), size.width.toDouble(),
                                        KEY_SPACING.toPx().toDouble(), keyCount))
                                }
                            }
                        }
                    },
            ) {
                val keyWidth = (maxWidth - KEY_SPACING * (keyCount - 1)) / keyCount
                Row(Modifier.fillMaxSize(), horizontalArrangement = Arrangement.spacedBy(KEY_SPACING)) {
                    for (key in 0 until keyCount) {
                        val mode = when (key) {
                            wrongKey -> KeyMode.WRONG
                            expectedKey -> KeyMode.EXPECTED
                            flash?.key -> KeyMode.LIT
                            else -> KeyMode.IDLE
                        }
                        PianoKey(key, mode, celebrate, Modifier.weight(1f).fillMaxHeight())
                    }
                }
                // Black keys (decorative, not playable).
                for (index in 0 until keyCount - 1) {
                    if (!PianoLayout.hasBlackKey(index)) continue
                    val width = keyWidth * 0.56f
                    Box(
                        Modifier
                            .offset(x = (keyWidth + KEY_SPACING) * (index + 1) - KEY_SPACING / 2 - width / 2)
                            .size(width, maxHeight * 0.52f)
                            .background(Color.Black, RoundedCornerShape(2.dp, 2.dp, 6.dp, 6.dp)),
                    )
                }
            }
        }
    }
}

/** A note that rises out of the key and fades, driven by the game clock (no Compose animation). */
@Composable
private fun FloatingNote(progress: Double) {
    val fadeIn = min(1.0, progress * 8)
    val fadeOut = min(1.0, (1 - progress) * 2.5)
    Icon(
        Icons.Filled.MusicNote, null, tint = Theme.accent,
        modifier = Modifier
            .offset(y = (LANE_HEIGHT - 14.dp) * (0.5f - progress.toFloat()))
            .size(26.dp)
            .alpha(fadeIn.toFloat() * fadeOut.toFloat()),
    )
}

private enum class KeyMode { IDLE, LIT, WRONG, EXPECTED }

/**
 * One white key with its note name. Lit, it fills with the accent; wrong is red with a cross, expected
 * green with a tick, and every key turns green on a win.
 */
@Composable
private fun PianoKey(key: Int, mode: KeyMode, celebrate: Boolean, modifier: Modifier) {
    val target = when (mode) {
        KeyMode.WRONG -> Theme.failure
        KeyMode.EXPECTED -> Theme.success
        KeyMode.LIT -> Theme.accent
        KeyMode.IDLE -> if (celebrate) Theme.success else Color.White
    }
    val fill by animateColorAsState(target, tween(100), label = "key")
    val isOn = mode != KeyMode.IDLE || celebrate
    val shape = RoundedCornerShape(topStart = 4.dp, topEnd = 4.dp, bottomEnd = 10.dp, bottomStart = 10.dp)
    // The keys are white in both light and dark mode, so the label is a fixed grey.
    val labelColor = if (isOn) Color.White else Color.Black.copy(alpha = 0.4f)
    Box(
        modifier
            .background(fill, shape)
            .border(1.dp, Color.Black.copy(alpha = 0.12f), shape)
            .padding(bottom = 12.dp),
        contentAlignment = Alignment.BottomCenter,
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (mode == KeyMode.WRONG || mode == KeyMode.EXPECTED) {
                Icon(if (mode == KeyMode.WRONG) Icons.Filled.Close else Icons.Filled.Check, null, tint = labelColor,
                    modifier = Modifier.size(18.dp))
            }
            Text(
                PianoLayout.noteNames[key % PianoLayout.noteNames.size],
                style = AppFont.footnote, fontWeight = FontWeight.Bold, color = labelColor,
            )
        }
    }
}
