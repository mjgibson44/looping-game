package com.mgibson.loopinggame.games.gridmemory

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.InlineTextContent
import androidx.compose.foundation.text.appendInlineContent
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.Placeholder
import androidx.compose.ui.text.PlaceholderVerticalAlign
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.games.gridmemory.GridMemoryModel.Outcome
import com.mgibson.loopinggame.games.gridmemory.GridMemoryModel.Phase
import com.mgibson.loopinggame.games.gridmemory.GridMemoryModel.TapResult
import com.mgibson.loopinggame.games.gridmemory.GridMemoryModel.TileState
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlinx.coroutines.delay

@Composable
fun GridMemoryView(ctx: MiniGameContext) {
    val game = rememberModel { GridMemoryModel(GridMemoryGenerator.make(ctx.difficulty, ctx.makeRNG()), ctx.rules.untimedStudy) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val isStudying = model.phase == Phase.STUDYING

    GameLoop(running = isStudying) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.phase) {
        if (model.phase == Phase.RECALL) Sound.play(Sound.Effect.WHOOSH)
    }
    LaunchedEffect(model.found.size) {
        if (model.found.isNotEmpty()) Haptics.backend(Haptics.Kind.TAP)
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (outcome == Outcome.LOST) Haptics.thud()
        // Long enough to see the found tiles turn green, or the wrong and missed tiles.
        delay(if (outcome == Outcome.LOST) 900 else 400)
        ctx.finish(if (outcome == Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    // Shows the tile to look for, drawn in its orange ("Memorize the ■").
    val headline = buildAnnotatedString {
        append(if (isStudying) "Memorize the " else "Tap the ")
        appendInlineContent("tile", "orange squares")
    }
    val tile = InlineTextContent(Placeholder(0.9.em, 0.9.em, PlaceholderVerticalAlign.TextCenter)) {
        Box(Modifier.fillMaxSize().padding(1.dp).background(Theme.accent, RoundedCornerShape(4.dp)))
    }

    MiniGameScaffold(headline, mapOf("tile" to tile)) {
        BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            // The study bar sits on top of the board, and the headline right above both. The bar, the
            // tiles and the button below all line up along the same sides.
            val gap = 16.dp
            val side = max(0f, min(maxWidth.value, (maxHeight - 6.dp - CONTROLS_HEIGHT - gap * 2).value)).dp
            // Read here, not captured from outside: the model is the same object every frame.
            val current = game.model
            val studying = current.phase == Phase.STUDYING
            Column(verticalArrangement = Arrangement.spacedBy(gap), horizontalAlignment = Alignment.CenterHorizontally) {
                // With no time limit there's nothing to count down, but the bar keeps its space.
                StudyBar(
                    current.studyRemainingFraction, studying && !ctx.rules.untimedStudy,
                    Modifier.width(side).miniGamePlayArea(),
                )
                Board(game, side) { index ->
                    when (game.update { tap(index) }) {
                        TapResult.FOUND -> Sound.play(Sound.Effect.POP)
                        else -> Unit // a wrong tap thuds when the outcome is reported
                    }
                }
                Box(Modifier.width(side).height(CONTROLS_HEIGHT), contentAlignment = Alignment.Center) {
                    ProgressPips(current.found.size, current.puzzle.lit.size, visible = !studying)
                    StartButton(visible = studying, enabled = current.isPatternVisible) {
                        Haptics.tap()
                        game.update { startEarly() }
                    }
                }
            }
        }
    }
}

private val CONTROLS_HEIGHT = 40.dp

/** Gap between tiles, as a fraction of the board side. */
private fun spacingFraction(size: Int): Float = if (size <= 4) 0.028f else 0.024f

@Composable
private fun Board(game: ModelState<GridMemoryModel>, side: Dp, onTap: (Int) -> Unit) {
    // Read through the holder so the board redraws on every change (the model is the same instance).
    val model = game.model
    val size = model.puzzle.size
    // No margin round the tiles, so they line up with the bar and the button.
    val padding = 0.dp
    val inner = side - padding * 2
    val spacing = inner * spacingFraction(size)
    val tile = (inner - spacing * (size - 1)) / size
    val won = model.outcome == Outcome.WON
    val accepting = model.phase == Phase.RECALL && model.outcome == Outcome.PLAYING
    val density = LocalDensity.current
    val tap by rememberUpdatedState(onTap)
    val enabled by rememberUpdatedState(accepting)
    val metrics by rememberUpdatedState(Triple(with(density) { padding.toPx() }, with(density) { spacing.toPx() }, with(density) { tile.toPx() }))

    Column(
        Modifier
            .size(side)
            // Raw touches, so a tile reacts the moment a finger lands.
            .pointerInput(size) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    if (!enabled) return@awaitEachGesture
                    val (pad, gap, t) = metrics
                    val pitch = t + gap
                    val column = floor((down.position.x - pad + gap / 2) / pitch).toInt()
                    val row = floor((down.position.y - pad + gap / 2) / pitch).toInt()
                    if (column in 0 until size && row in 0 until size) {
                        down.consume()
                        tap(row * size + column)
                    }
                }
            }
            .padding(padding),
        verticalArrangement = Arrangement.spacedBy(spacing),
    ) {
        for (row in 0 until size) {
            Row(horizontalArrangement = Arrangement.spacedBy(spacing)) {
                for (column in 0 until size) {
                    Tile(model.state(row * size + column), won, tile)
                }
            }
        }
    }
}

/**
 * A flat tile. Empty while hidden, accent while lit or found (with a tick once found), green when the
 * board is cleared, red with a cross when tapped wrongly, and a faint accent when missed. A decoy is an
 * ink circle (black by day, white at night): a different colour, brightness and shape from the
 * orange lit tiles, so it reads apart from them with any colour vision.
 */
@Composable
private fun Tile(state: TileState, celebrating: Boolean, side: Dp) {
    val target = when (state) {
        TileState.HIDDEN -> Theme.surfaceStrong
        TileState.LIT -> Theme.accent
        TileState.DECOY -> Theme.ink
        TileState.FOUND -> if (celebrating) Theme.success else Theme.accent
        TileState.WRONG -> Theme.failure
        TileState.MISSED -> Theme.accent.copy(alpha = 0.3f)
    }
    val fill by animateColorAsState(target, tween(150), label = "tile")
    val shape = RoundedCornerShape(min(Theme.cornerRadius.value, side.value * 0.2f).dp)
    Box(
        Modifier.size(side).background(if (state == TileState.DECOY) Theme.surfaceStrong else fill, shape),
        contentAlignment = Alignment.Center,
    ) {
        if (state == TileState.DECOY) {
            Box(Modifier.fillMaxSize().padding(side * 0.1f).background(fill, CircleShape))
        }
        val icon = when (state) {
            TileState.FOUND -> Icons.Filled.Check
            TileState.WRONG -> Icons.Filled.Close
            else -> null
        }
        if (icon != null) Icon(icon, null, tint = Theme.background, modifier = Modifier.size(side * 0.5f))
    }
}

/** Study time left. Fades out once the tiles flip over. */
@Composable
private fun StudyBar(fraction: Double, visible: Boolean, modifier: Modifier) {
    val alpha by animateFloatAsState(if (visible) 1f else 0f, tween(250), label = "bar")
    BoxWithConstraints(modifier.height(6.dp).alpha(alpha).background(Theme.surfaceStrong, CircleShape)) {
        val width = max(maxHeight.value, maxWidth.value * fraction.toFloat()).dp
        Box(Modifier.width(width).height(6.dp).background(Theme.accent, CircleShape))
    }
}

/** Ends the study time early, like Memory Sequence's "Start typing". Shown in the pips' place while studying. */
@Composable
private fun StartButton(visible: Boolean, enabled: Boolean, onClick: () -> Unit) {
    val alpha by animateFloatAsState(if (visible) 1f else 0f, tween(200), label = "start")
    val shape = RoundedCornerShape(10.dp)
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 40.dp)
            .alpha(alpha * if (enabled) 1f else 0.5f)
            .background(Theme.accent.copy(alpha = 0.15f), shape)
            .then(if (visible && enabled) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Filled.TouchApp, null, tint = Theme.accent, modifier = Modifier.size(20.dp))
        Text("Start tapping", style = AppFont.headline, color = Theme.accent)
    }
}

/** One pip per lit tile, filling as they're found. */
@Composable
private fun ProgressPips(found: Int, total: Int, visible: Boolean) {
    val alpha by animateFloatAsState(if (visible) 1f else 0f, tween(250), label = "pips")
    Row(
        Modifier.height(14.dp).alpha(alpha),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        for (index in 0 until total) {
            Box(Modifier.size(11.dp).background(if (index < found) Theme.accent else Theme.surfaceStrong, CircleShape))
        }
    }
}
