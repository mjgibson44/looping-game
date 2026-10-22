package com.mgibson.loopinggame.games.unscramble

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import androidx.compose.ui.unit.sp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.PI
import kotlin.math.sin

private val GAP = 6.dp
private val PANEL_PADDING = 16.dp
private val VERTICAL_PADDING = 28.dp
private val ROW_SPACING = 20.dp
private val ARROW_SIZE = 30.dp

/** SwiftUI's `.spring(response: 0.28, dampingFraction: 0.82)`. */
private fun <T> moveSpring() = spring<T>(dampingRatio = 0.82f, stiffness = 503f)

@Composable
fun UnscrambleView(ctx: MiniGameContext) {
    val game = rememberModel { UnscrambleModel(UnscrambleGenerator.make(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val shake = remember { Animatable(0f) }

    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == UnscrambleModel.Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (outcome == UnscrambleModel.Outcome.LOST) {
            Haptics.thud()
            launch { shake.animateTo(1f, tween(400, easing = LinearEasing)) }
            launch {
                delay((UnscrambleModel.REVEAL_DELAY * 1000).toLong())
                game.update { revealAnswer() }
            }
        }
        val hold = if (outcome == UnscrambleModel.Outcome.WON) UnscrambleModel.WIN_HOLD else UnscrambleModel.LOSE_HOLD
        delay((hold * 1000).toLong())
        ctx.finish(if (outcome == UnscrambleModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold(if (model.isRevealed) "The word was" else "Unscramble the word") {
        BoxWithConstraints(Modifier.fillMaxWidth().align(Alignment.Center)) {
            val count = model.puzzle.length
            val side = min(56.dp, (maxWidth - PANEL_PADDING * 2 - GAP * (count - 1)) / count)
            Cluster(game, side, maxWidth, shake.value) { tile ->
                if (game.update { tapTile(tile) }) Haptics.tap()
            }
        }
    }
}

/** The answer slots, an arrow pointing up at them, and the scrambled tiles, on one panel. */
@Composable
private fun Cluster(game: ModelState<UnscrambleModel>, side: Dp, width: Dp, shake: Float, onTap: (Int) -> Unit) {
    val model = game.model
    val count = model.puzzle.length
    val rowWidth = side * count + GAP * (count - 1)
    val startX = (width - rowWidth) / 2
    val answerY = VERTICAL_PADDING
    val arrowY = answerY + side + ROW_SPACING
    val scrambleY = arrowY + ARROW_SIZE + ROW_SPACING
    val height = scrambleY + side + VERTICAL_PADDING
    fun x(index: Int) = startX + (side + GAP) * index
    // A quick side-to-side shake of the answer row when the round is lost.
    val shakeX = (9 * sin(shake * PI * 6)).dp
    val corner = side * 0.22f

    Box(
        Modifier
            .miniGamePlayArea()
            .fillMaxWidth()
            .height(height)
            .background(Theme.surface, RoundedCornerShape(Theme.cornerRadius)),
    ) {
        // Answer slots.
        for (slot in 0 until count) {
            Box(Modifier.offset(x(slot) + shakeX, answerY).size(side).background(Theme.surfaceStrong, RoundedCornerShape(corner)))
        }
        Icon(
            Icons.Filled.ArrowUpward, null, tint = Theme.mutedInk,
            modifier = Modifier.offset((width - ARROW_SIZE) / 2, arrowY).size(ARROW_SIZE),
        )
        // Each tile leaves a dashed outline behind when it moves up.
        for (tile in 0 until count) {
            if (!model.isPlaced(tile)) continue
            val outline = Theme.mutedInk.copy(alpha = Theme.mutedInk.alpha * 0.4f)
            Canvas(Modifier.offset(x(tile), scrambleY).size(side)) {
                val w = 1.5.dp.toPx()
                drawRoundRect(
                    outline,
                    topLeft = androidx.compose.ui.geometry.Offset(w / 2, w / 2),
                    size = androidx.compose.ui.geometry.Size(size.width - w, size.height - w),
                    cornerRadius = CornerRadius(corner.toPx()),
                    style = Stroke(w, pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 4.dp.toPx()))),
                )
            }
        }
        // The tiles themselves glide between the scrambled row and the answer.
        for (tile in 0 until count) {
            val slot = model.slots.indexOf(tile)
            val placed = slot >= 0
            val targetX by animateDpAsState(if (placed) x(slot) else x(tile), moveSpring(), label = "tileX")
            val targetY by animateDpAsState(if (placed) answerY else scrambleY, moveSpring(), label = "tileY")
            val fill = if (placed) fill(model, slot) else Theme.ink
            val label = if (placed) Color.White else Theme.background
            Box(
                Modifier
                    .offset(targetX + if (placed) shakeX else 0.dp, targetY)
                    .size(side)
                    .background(fill, RoundedCornerShape(corner))
                    .then(if (placed) Modifier else Modifier.pointerInput(tile) { detectTapGestures { onTap(tile) } }),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    model.puzzle.letters[tile].uppercase(),
                    fontSize = (side.value * 0.56f).sp,
                    fontWeight = FontWeight.ExtraBold,
                    color = label,
                )
            }
        }
    }
}

/**
 * Letters to read are ink; placed ones take the accent, green once the word is done, and the
 * out-of-sequence letter that lost the round is red until the answer is shown in green.
 */
private fun fill(model: UnscrambleModel, slot: Int): Color = when {
    model.outcome == UnscrambleModel.Outcome.WON || model.isRevealed -> Theme.success
    slot == model.wrongSlot -> Theme.failure
    else -> Theme.accent
}
