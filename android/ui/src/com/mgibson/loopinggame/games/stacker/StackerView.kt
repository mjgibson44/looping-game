package com.mgibson.loopinggame.games.stacker

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.rotateRad
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MIN_HEIGHT
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlinx.coroutines.delay

@Composable
fun StackerView(ctx: MiniGameContext) {
    val game = rememberModel { StackerModel(StackerGenerator.make(ctx.difficulty, ctx.makeRNG()), ctx.rules) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    /** The "+3" perfect-run hint is only shown where bonuses are paid. */
    val showsHint = ctx.rules.bonuses

    GameLoop(running = model.isAnimating) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (reported.value || outcome == StackerModel.Outcome.PLAYING) return@LaunchedEffect
        reported.value = true
        if (model.ranOff) Haptics.thud()
        // A perfect stack's bonus lands the moment the last row does.
        if (ctx.rules.bonuses && model.earnedBonus > 0) ctx.bonus(model.earnedBonus)
        // A short beat so the final drop is visible before the result card.
        delay(400)
        if (ctx.rules.scored) ctx.score(model.quality)
        ctx.finish(if (outcome == StackerModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold("Stack to the top") {
        // The board is as big as fits above a button of the minimum height; the button fills the rest.
        BoxWithConstraints {
            // Read here, not captured from outside: the model is the same object every frame, so a
            // captured copy would let Compose skip this block.
            val model = game.model
            val bezel = 6.dp
            val hint = if (showsHint) HINT_HEIGHT + 8.dp else 0.dp
            val cell = floor(min(
                ((maxWidth - bezel * 2) / StackerPuzzle.COLUMNS).value,
                ((maxHeight - MIN_HEIGHT - 12.dp - bezel * 2 - hint) / StackerPuzzle.ROWS).value,
            )).dp
            Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Canvas(
                        Modifier
                            .miniGamePlayArea()
                            .padding(bezel)
                            .size(cell * StackerPuzzle.COLUMNS, cell * StackerPuzzle.ROWS)
                            .clipToBounds(),
                    ) { drawBoard(game.model, cell.toPx()) }
                    if (showsHint) PerfectHint(model.isPerfect)
                }
                // As wide as the grid above it.
                PressButton("Drop", Modifier.weight(1f).width(cell * StackerPuzzle.COLUMNS), isEnabled = model.outcome == StackerModel.Outcome.PLAYING, fillsHeight = true) {
                    val result = game.update { drop() } ?: return@PressButton
                    if (result.trimmed > 0) Haptics.thud()
                }
            }
        }
    }
}

private val HINT_HEIGHT = 22.dp

/** The perfect-run bonus on offer: shown until a drop trims a cell. */
@Composable
private fun PerfectHint(isPerfect: Boolean) {
    val alpha by animateFloatAsState(if (isPerfect) 1f else 0f, tween(250), label = "hint")
    Row(Modifier.height(HINT_HEIGHT).alpha(alpha), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Icon(Icons.Filled.Star, null, tint = Theme.warning, modifier = Modifier.size(16.dp))
        Text("+${StackerModel.PERFECT_BONUS.toInt()}", style = AppFont.subheadline, fontWeight = AppFont.heavy, color = Theme.warning)
    }
}

private fun DrawScope.drawBoard(model: StackerModel, cell: Float) {
    val rows = StackerPuzzle.ROWS
    val columns = StackerPuzzle.COLUMNS
    fun center(column: Int, row: Int) = Offset((column + 0.5f) * cell, (rows - 1 - row + 0.5f) * cell)

    // Empty cells, with the goal row tinted.
    for (row in 0 until rows) {
        for (column in 0 until columns) {
            block(center(column, row), cell, if (row == rows - 1) Theme.success.copy(alpha = 0.3f) else Theme.surfaceStrong)
        }
    }

    // Placed blocks (all green once it's won), then the moving row.
    val won = model.outcome == StackerModel.Outcome.WON
    for ((row, segment) in model.placed.withIndex()) {
        for (column in segment.left..segment.right) {
            block(center(column, row), cell, if (won) Theme.success else Theme.accent.copy(alpha = 0.55f))
        }
    }
    if (model.outcome == StackerModel.Outcome.PLAYING) {
        val segment = model.current
        for (column in segment.left..segment.right) block(center(column, model.row), cell, Theme.accent)
    }

    // Trimmed cells fall away from the tower and fade.
    for (piece in model.trimmed) {
        val progress = (piece.age / StackerModel.TRIM_LIFETIME).toFloat()
        val away = if (piece.row < model.placed.size) {
            if (piece.column < model.placed[piece.row].left) -1f else 1f
        } else {
            if (piece.column < columns / 2) -1f else 1f
        }
        val c = center(piece.column, piece.row)
        val drop = progress * progress * cell * 3
        val drift = away * progress * cell * 0.6f
        translate(c.x + drift, c.y + drop) {
            rotateRad(away * progress * 0.9f, pivot = Offset.Zero) {
                block(Offset.Zero, cell, Theme.failure.copy(alpha = max(0f, 1 - progress)))
            }
        }
    }
}

/** A flat rounded square filling one cell, centred on `center`. */
private fun DrawScope.block(center: Offset, cell: Float, color: Color) {
    val inset = max(1.5f * density, cell * 0.06f)
    val side = cell - inset * 2
    drawRoundRect(color, Offset(center.x - side / 2, center.y - side / 2), Size(side, side), CornerRadius(cell * 0.18f))
}
