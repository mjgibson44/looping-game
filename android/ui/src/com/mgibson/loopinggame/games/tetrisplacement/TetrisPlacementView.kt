package com.mgibson.loopinggame.games.tetrisplacement

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MIN_HEIGHT
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlinx.coroutines.delay

/** Queue column width, in board cells. */
private const val QUEUE_COLUMNS = 2.6f
private val QUEUE_SPACING = 8.dp
private val PROGRESS_HEIGHT = 8.dp

@Composable
fun TetrisPlacementView(ctx: MiniGameContext) {
    val game = rememberModel { TetrisPlacementModel(TetrisPlacementGenerator.make(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model

    GameLoop(running = model.outcome == TetrisPlacementModel.Outcome.PLAYING) { dt ->
        val thud = game.update {
            val before = pieceIndex
            step(dt)
            pieceIndex != before || outcome != TetrisPlacementModel.Outcome.PLAYING
        }
        if (thud) Haptics.thud()
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (reported.value || outcome == TetrisPlacementModel.Outcome.PLAYING) return@LaunchedEffect
        reported.value = true
        val result = if (outcome == TetrisPlacementModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE
        val quality = model.quality
        delay(400)
        if (ctx.rules.scored) ctx.score(quality)
        ctx.finish(result)
    }

    MiniGameScaffold("Clear ${model.puzzle.requiredLines} lines") {
        // The board is as big as fits above a button of the minimum height; the button fills the rest.
        BoxWithConstraints {
            val cell = floor(min(
                ((maxWidth - QUEUE_SPACING) / (TetrisPuzzle.WIDTH + QUEUE_COLUMNS)).value,
                ((maxHeight - MIN_HEIGHT - 12.dp - PROGRESS_HEIGHT - 12.dp) / TetrisPuzzle.HEIGHT).value,
            )).dp
            Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Column(
                    Modifier.fillMaxWidth(),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    LinesProgress(game, Modifier.miniGamePlayArea())
                    Row(horizontalArrangement = Arrangement.spacedBy(QUEUE_SPACING)) {
                        Canvas(Modifier.size(cell * TetrisPuzzle.WIDTH, cell * TetrisPuzzle.HEIGHT)) {
                            drawBoard(game.model, cell.toPx())
                        }
                        Box(Modifier.size(cell * QUEUE_COLUMNS, cell * TetrisPuzzle.HEIGHT)) { Queue(game, cell) }
                    }
                }
                val current = game.model
                PressButton(
                    "Drop",
                    // As wide as the board and queue above it.
                    Modifier.weight(1f).width(cell * (TetrisPuzzle.WIDTH + QUEUE_COLUMNS) + QUEUE_SPACING),
                    isEnabled = current.outcome == TetrisPlacementModel.Outcome.PLAYING &&
                        current.phase == TetrisPlacementModel.Phase.Aiming,
                    fillsHeight = true,
                ) { game.update { drop() } }
            }
        }
    }
}

/** One pip per required line, filled as lines are cleared. */
@Composable
private fun LinesProgress(game: ModelState<TetrisPlacementModel>, modifier: Modifier) {
    val model = game.model
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        for (index in 0 until model.puzzle.requiredLines) {
            val fill by animateColorAsState(
                if (index < model.linesCleared) Theme.success else Theme.surfaceStrong, tween(200), label = "pip",
            )
            Box(Modifier.size(28.dp, PROGRESS_HEIGHT).background(fill, RoundedCornerShape(50)))
        }
    }
}

// Drawing

private fun DrawScope.drawBoard(model: TetrisPlacementModel, cell: Float) {
    val height = TetrisPuzzle.HEIGHT
    val inset = max(1f * density, cell * 0.06f)
    fun block(x: Int, y: Double, color: Color) {
        val side = cell - inset * 2
        drawRoundRect(
            color,
            Offset(x * cell + inset, ((height - 1 - y) * cell).toFloat() + inset),
            Size(side, side),
            CornerRadius(side * 0.18f),
        )
    }

    // No well drawn: the blocks sit straight on the paper, below the danger line.
    val wellTop = (height - TetrisPuzzle.DANGER_ROW) * cell

    // Locked blocks.
    val lockedColor = Theme.mutedInk.copy(alpha = Theme.mutedInk.alpha * 0.5f)
    for (y in 0 until height) {
        for (x in 0 until TetrisPuzzle.WIDTH) if (model.board[x, y] != null) block(x, y.toDouble(), lockedColor)
    }

    // Danger line.
    drawLine(
        Theme.failure, Offset(0f, wellTop), Offset(size.width, wellTop), 1.5f * density,
        pathEffect = PathEffect.dashPathEffect(floatArrayOf(6 * density, 4 * density)),
    )

    val piece = model.current ?: return
    if (model.outcome != TetrisPlacementModel.Outcome.PLAYING) return
    for (offset in piece.cells) block(model.x + offset.x, model.pieceY + offset.y, Theme.accent)
}

@Composable
private fun Queue(game: ModelState<TetrisPlacementModel>, cell: Dp) {
    val model = game.model
    val mini = cell * 0.55f
    val contentHeight = model.upcoming.fold(0.dp) { total, piece -> total + mini * piece.height + mini }
    Column(
        Modifier
            .fillMaxWidth()
            .padding(top = cell * 0.3f),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(cell * 0.25f),
    ) {
        Text(
            "NEXT",
            style = TextStyle(fontSize = max(9f, cell.value * 0.36f).sp, fontWeight = FontWeight.ExtraBold),
            color = Theme.mutedInk,
        )
        Canvas(Modifier.fillMaxWidth().height(contentHeight)) {
            val m = mini.toPx()
            val color = Theme.ink.copy(alpha = 0.75f)
            val gap = 1f * density
            var top = 0f
            for (piece in game.model.upcoming) {
                val left = (size.width - piece.width * m) / 2
                for (offset in piece.cells) {
                    val side = m - gap * 2
                    drawRoundRect(
                        color,
                        Offset(left + offset.x * m + gap, top + (piece.height - 1 - offset.y) * m + gap),
                        Size(side, side),
                        CornerRadius(side * 0.18f),
                    )
                }
                top += piece.height * m + m
            }
        }
    }
}
