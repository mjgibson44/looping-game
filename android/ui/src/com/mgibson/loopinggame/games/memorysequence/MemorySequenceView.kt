package com.mgibson.loopinggame.games.memorysequence

import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Keyboard
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.games.memorysequence.MemorySequenceModel.Outcome
import com.mgibson.loopinggame.games.memorysequence.MemorySequenceModel.Phase
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.NumberPad
import com.mgibson.loopinggame.ui.components.PadTokenView
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.rememberModel

@Composable
fun MemorySequenceView(ctx: MiniGameContext) {
    val game = rememberModel { MemorySequenceModel(MemorySequenceGenerator.generate(ctx.difficulty, ctx.makeRNG()), ctx.rules.untimedStudy) }
    val model = game.model
    val isShowing = model.phase == Phase.SHOWING

    GameLoop(running = isShowing) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.outcome) {
        when (model.outcome) {
            Outcome.WON -> ctx.finish(MiniGameResult.SUCCESS)
            Outcome.LOST -> ctx.finish(MiniGameResult.FAILURE)
            Outcome.PLAYING -> Unit
        }
    }

    MiniGameScaffold(if (isShowing) "Memorize this" else "Enter it") {
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                SequenceCard(game, isShowing, showsBar = !ctx.rules.untimedStudy)
            }
            EntrySlots(game, isShowing)
            val padAlpha by animateFloatAsState(if (isShowing) 0.35f else 1f, tween(200), label = "pad")
            val padEnabled = !isShowing && model.outcome == Outcome.PLAYING
            Box(Modifier.alpha(padAlpha)) {
                NumberPad(
                    entry = model.entry,
                    modifier = Modifier.heightIn(max = 260.dp),
                    symbolKey = MemorySequenceGenerator.separator,
                    showsConfirm = false,
                    showsDisplay = false,
                    onDelete = { game.update { delete() } },
                ) { token -> game.update { enter(token) } }
                // Swallows every touch while the pad is off (SwiftUI's `allowsHitTesting(false)`).
                if (!padEnabled) Box(Modifier.matchParentSize().pointerInput(Unit) { swallowTouches() })
            }
        }
    }
}

private suspend fun androidx.compose.ui.input.pointer.PointerInputScope.swallowTouches() {
    awaitEachGesture {
        do {
            val event = awaitPointerEvent()
            event.changes.forEach { it.consume() }
        } while (event.changes.any { it.pressed })
    }
}

/** Glyph sizes shrink for longer sequences so 12 tokens fit one line on an iPhone SE (343pt of content width). */
private fun sequenceTokenSize(length: Int) = if (length <= 8) 34f else if (length <= 10) 30f else 25f
private fun slotTokenSize(length: Int) = if (length <= 10) 20f else 17f
private fun slotSpacing(length: Int) = if (length <= 10) 6.dp else 4.dp

/** The full sequence on one line, with a bar showing how much study time is left. */
@Composable
private fun SequenceCard(game: ModelState<MemorySequenceModel>, isShowing: Boolean, showsBar: Boolean) {
    val model = game.model
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        SequencePanel(model.puzzle, isShowing)
        // With no time limit there's nothing to count down, but the bar keeps its space.
        StudyBar(model.studyRemainingFraction, Modifier.alpha(if (isShowing && showsBar) 1f else 0f))
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 40.dp)
                .alpha(if (isShowing) 1f else 0f)
                .background(Theme.accent.copy(alpha = 0.15f), RoundedCornerShape(8.dp))
                .clickable(remember { MutableInteractionSource() }, indication = null, enabled = isShowing) {
                    Haptics.tap()
                    game.update { startEarly() }
                },
            horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(Icons.Filled.Keyboard, null, tint = Theme.accent, modifier = Modifier.size(20.dp))
            Text("Start typing", style = AppFont.headline, color = Theme.accent)
        }
    }
}

/** The sequence while studying, then a hidden-eye symbol. */
@Composable
private fun SequencePanel(puzzle: MemorySequencePuzzle, isShowing: Boolean) {
    val tokenSize = sequenceTokenSize(puzzle.length)
    Box(
        Modifier
            .fillMaxWidth()
            .height(110.dp),
        contentAlignment = Alignment.Center,
    ) {
        Crossfade(isShowing, animationSpec = tween(200), label = "sequence") { showing ->
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                if (showing) {
                    Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                        for (token in puzzle.tokens) {
                            Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                                PadTokenView(token, tokenSize, Theme.ink)
                            }
                        }
                    }
                } else {
                    Icon(Icons.Filled.VisibilityOff, "Hidden", tint = Theme.mutedInk, modifier = Modifier.size(48.dp))
                }
            }
        }
    }
}

/** Study time left, as a bar that drains. */
@Composable
private fun StudyBar(fraction: Double, modifier: Modifier) {
    val track = Theme.surfaceStrong
    val fill = Theme.accent
    Canvas(modifier.fillMaxWidth().height(6.dp)) {
        val r = CornerRadius(size.height / 2)
        drawRoundRect(track, cornerRadius = r)
        drawRoundRect(fill, size = Size(size.width * fraction.toFloat(), size.height), cornerRadius = r)
    }
}

/** The player's entry, one slot per token. The next slot to fill is tinted with the accent. */
@Composable
private fun EntrySlots(game: ModelState<MemorySequenceModel>, isShowing: Boolean) {
    // Reads the model through its state holder, so this recomposes when the entry changes.
    val model = game.model
    val length = model.puzzle.length
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(slotSpacing(length))) {
        for (index in 0 until length) {
            val isCursor = index == model.entry.size && !isShowing
            Box(
                Modifier
                    .weight(1f)
                    .height(36.dp)
                    .background(if (isCursor) Theme.accent.copy(alpha = 0.25f) else Theme.surfaceStrong, RoundedCornerShape(7.dp)),
                contentAlignment = Alignment.Center,
            ) {
                if (index < model.entry.size) PadTokenView(model.entry[index], slotTokenSize(length), Theme.ink)
            }
        }
    }
}
