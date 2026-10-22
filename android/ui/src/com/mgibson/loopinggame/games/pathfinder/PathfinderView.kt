package com.mgibson.loopinggame.games.pathfinder

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.DirectionsWalk
import androidx.compose.material.icons.filled.Flag
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.TurnLeft
import androidx.compose.material.icons.filled.TurnRight
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.VectorPainter
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlinx.coroutines.delay
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

@Composable
fun PathfinderView(ctx: MiniGameContext) {
    val game = rememberModel { PathfinderModel(PathfinderGenerator.make(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val flag = rememberVectorPainter(Icons.Filled.Flag)

    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == PathfinderModel.Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (outcome == PathfinderModel.Outcome.LOST) Haptics.thud()
        if (ctx.rules.bonuses && model.madePar) ctx.bonus(PathfinderModel.PAR_BONUS)
        val quality = model.quality
        delay(if (outcome == PathfinderModel.Outcome.LOST) 500 else 200)
        if (ctx.rules.scored) ctx.score(quality)
        ctx.finish(if (outcome == PathfinderModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold("Reach the flag") {
        Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Column(
                Modifier.fillMaxWidth().weight(1f),
                verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Row(Modifier.miniGamePlayArea(), horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                    MovesLeft(game)
                    if (ctx.rules.bonuses || ctx.rules.scored) Par(game, ctx.rules.bonuses)
                }
                Canvas(
                    Modifier
                        .weight(1f, fill = false)
                        .aspectRatio(model.puzzle.columns.toFloat() / model.puzzle.rows),
                ) { drawBoard(game.model, flag) }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                MoveButton(Icons.Filled.TurnLeft, "Left", game) { game.update { move(PathfinderMove.LEFT) } }
                MoveButton(Icons.Filled.ArrowUpward, "Forward", game) { game.update { move(PathfinderMove.FORWARD) } }
                MoveButton(Icons.Filled.TurnRight, "Right", game) { game.update { move(PathfinderMove.RIGHT) } }
            }
        }
    }
}

@Composable
private fun MovesLeft(game: ModelState<PathfinderModel>) {
    val model = game.model
    val low = model.movesLeft <= 2 && model.outcome == PathfinderModel.Outcome.PLAYING
    Label(Icons.Filled.DirectionsWalk, "${model.movesLeft} moves left", if (low) Theme.failure else Theme.mutedInk)
}

/**
 * The fewest moves that reach the flag, and the bonus for matching it (just the par in a Points duel,
 * where it means full marks for moves). Greys out once it's out of reach.
 */
@Composable
private fun Par(game: ModelState<PathfinderModel>, bonuses: Boolean) {
    val model = game.model
    val bonus = if (bonuses) " · +${PathfinderModel.PAR_BONUS.toInt()}s" else ""
    val muted = Theme.mutedInk
    Label(Icons.Filled.Star, "Par ${model.puzzle.shortest}$bonus",
        if (model.canMakePar) Theme.warning else muted.copy(alpha = muted.alpha * 0.5f))
}

@Composable
private fun Label(icon: ImageVector, text: String, color: Color) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Icon(icon, null, tint = color, modifier = Modifier.size(18.dp))
        Text(text, style = AppFont.headline, color = color)
    }
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.MoveButton(
    icon: ImageVector, label: String, game: ModelState<PathfinderModel>, onPress: () -> Unit,
) {
    val model = game.model
    PressButton("", Modifier.weight(1f), icon = icon, isEnabled = model.outcome == PathfinderModel.Outcome.PLAYING, onPress = onPress)
}

// Drawing

private fun DrawScope.drawBoard(model: PathfinderModel, flag: VectorPainter) {
    val puzzle = model.puzzle
    val s = min(size.width / puzzle.columns, size.height / puzzle.rows)
    val boardSize = Size(s * puzzle.columns, s * puzzle.rows)
    val origin = Offset((size.width - boardSize.width) / 2, (size.height - boardSize.height) / 2)
    fun rect(cell: PathfinderPuzzle.Cell, inset: Float = 0f) =
        Rect(origin.x + cell.column * s + inset, origin.y + cell.row * s + inset,
            origin.x + (cell.column + 1) * s - inset, origin.y + (cell.row + 1) * s - inset)

    // The play area.
    drawRoundRect(Theme.surface, origin, boardSize, CornerRadius(Theme.cornerRadius.toPx()))

    // Cells: open ground, rocks and the goal.
    val gap = max(2f * density, s * 0.05f)
    val corner = s * 0.2f
    for (row in 0 until puzzle.rows) {
        for (column in 0 until puzzle.columns) {
            val cell = PathfinderPuzzle.Cell(column, row)
            val fill = when {
                cell == model.crashCell -> Theme.failure
                puzzle.isBlocked(cell) -> Theme.ink
                cell == puzzle.goal -> Theme.success.copy(alpha = 0.3f)
                else -> Theme.surfaceStrong
            }
            val r = rect(cell, gap)
            drawRoundRect(fill, r.topLeft, r.size, CornerRadius(corner))
        }
    }
    val flagRect = rect(puzzle.goal, s * 0.26f)
    translate(flagRect.left, flagRect.top) {
        with(flag) { draw(flagRect.size, colorFilter = ColorFilter.tint(Theme.success)) }
    }

    // Walking off the board: a red bar along the edge the player bumped into.
    val crash = model.crashCell
    if (crash != null && !puzzle.contains(crash)) {
        val tile = rect(model.cell, gap)
        val (a, b) = when (model.heading) {
            PathfinderHeading.UP -> Offset(tile.left + corner, tile.top) to Offset(tile.right - corner, tile.top)
            PathfinderHeading.DOWN -> Offset(tile.left + corner, tile.bottom) to Offset(tile.right - corner, tile.bottom)
            PathfinderHeading.LEFT -> Offset(tile.left, tile.top + corner) to Offset(tile.left, tile.bottom - corner)
            PathfinderHeading.RIGHT -> Offset(tile.right, tile.top + corner) to Offset(tile.right, tile.bottom - corner)
        }
        drawLine(Theme.failure, a, b, strokeWidth = max(3f * density, s * 0.08f), cap = StrokeCap.Round)
    }

    // The player: a disc with a small arrow pointing the way it faces.
    val c = rect(model.cell).center
    val angle = when (model.heading) {
        PathfinderHeading.UP -> -PI / 2
        PathfinderHeading.RIGHT -> 0.0
        PathfinderHeading.DOWN -> PI / 2
        PathfinderHeading.LEFT -> PI
    }
    val r = s * 0.32f
    drawCircle(if (model.loss == PathfinderModel.Loss.CRASHED) Theme.failure else Theme.accent, r, c)
    fun point(a: Double, length: Float) = Offset(c.x + cos(a).toFloat() * length, c.y + sin(a).toFloat() * length)
    val arrow = Path().apply {
        val p0 = point(angle, r * 0.62f)
        val p1 = point(angle + 2.4, r * 0.55f)
        val p2 = point(angle + PI, r * 0.15f)
        val p3 = point(angle - 2.4, r * 0.55f)
        moveTo(p0.x, p0.y); lineTo(p1.x, p1.y); lineTo(p2.x, p2.y); lineTo(p3.x, p3.y); close()
    }
    drawPath(arrow, Color.White)
}
