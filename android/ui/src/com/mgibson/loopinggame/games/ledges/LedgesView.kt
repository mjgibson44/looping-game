package com.mgibson.loopinggame.games.ledges

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.SportsScore
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.games.ledges.LedgesModel.Outcome
import com.mgibson.loopinggame.ui.components.CONTROL_ROW_HEIGHT
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGameEdgeToEdge
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlinx.coroutines.delay

/**
 * Columns visible across the board, and where the car's front bumper is (in columns from the
 * left edge): the moment an edge reaches it is the moment the heights must match. A course with a
 * fork shows a little more, so the dead end comes into view 1.5 columns before you must choose.
 */
private fun visibleColumns(puzzle: LedgesPuzzle): Float = if (puzzle.fork == null) 2.4f else 3.0f
private const val PLAYER_COLUMNS = 0.5f

@Composable
fun LedgesView(ctx: MiniGameContext) {
    val game = rememberModel { LedgesModel(LedgesGenerator.make(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val lastEdges = remember { mutableIntStateOf(0) }
    val model = game.model
    val isPlaying = model.outcome == Outcome.PLAYING

    GameLoop(running = isPlaying) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.edgesCrossed) {
        if (model.edgesCrossed != lastEdges.intValue) {
            lastEdges.intValue = model.edgesCrossed
            Sound.play(Sound.Effect.TICK)
        }
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (outcome == Outcome.LOST) Haptics.thud()
        delay(if (outcome == Outcome.LOST) 450 else 150)
        ctx.finish(if (outcome == Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    fun tryMove(direction: Int) {
        if (game.update { move(direction) }) Haptics.tap()
    }

    MiniGameScaffold("Line up the ledges") {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Column(
                Modifier.miniGamePlayArea().fillMaxWidth().weight(1f),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                EdgePips(game)
                // No card: the scene runs out to the screen's sides.
                Canvas(
                    Modifier
                        .weight(1f)
                        .miniGameEdgeToEdge()
                        .fillMaxWidth()
                        .clipToBounds(),
                ) { drawBoard(game.model) }
            }
            Row(Modifier.height(CONTROL_ROW_HEIGHT), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                PressButton("Down", Modifier.weight(1f), icon = Icons.Filled.ArrowDownward, isEnabled = isPlaying, fillsHeight = true, iconOnly = true) { tryMove(-1) }
                PressButton("Up", Modifier.weight(1f), icon = Icons.Filled.ArrowUpward, isEnabled = isPlaying, fillsHeight = true, iconOnly = true) { tryMove(1) }
            }
        }
    }
}

/** One pip per edge: ink once crossed, red where you crashed. */
@Composable
private fun EdgePips(game: ModelState<LedgesModel>) {
    val model = game.model
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        for (index in 0 until model.lastColumn) {
            val colour = when {
                index < model.edgesCrossed -> Theme.success
                index == model.crashedEdge -> Theme.failure
                else -> Theme.surfaceStrong
            }
            Box(Modifier.width(14.dp).height(8.dp).background(colour, RoundedCornerShape(4.dp)))
        }
        Icon(
            Icons.Filled.SportsScore,
            "Finish",
            tint = if (model.outcome == Outcome.WON) Theme.success else Theme.mutedInk,
            modifier = Modifier.size(16.dp),
        )
    }
}

private fun DrawScope.drawBoard(model: LedgesModel) {
    val puzzle = model.puzzle
    val width = size.width
    val columnWidth = width / visibleColumns(puzzle)
    val playerX = columnWidth * PLAYER_COLUMNS
    val floor = size.height
    val top = size.height * 0.16f
    val levelHeight = (floor - top) / puzzle.levels
    /** Screen x of an edge that reaches you at `time`. */
    fun x(time: Double) = playerX + ((time - model.time) / puzzle.columnTime).toFloat() * columnWidth
    /** Screen y of a column's top at a (possibly fractional) level. */
    fun y(level: Double) = floor - (level + 1).toFloat() * levelHeight * 0.92f

    // Faint guides at each level, so heights are easy to compare.
    val guide = Theme.mutedInk.copy(alpha = Theme.mutedInk.alpha * 0.18f)
    val dash = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 5.dp.toPx()))
    for (level in 0 until puzzle.levels) {
        val gy = y(level.toDouble())
        drawLine(guide, Offset(0f, gy), Offset(width, gy), strokeWidth = 1.dp.toPx(), pathEffect = dash)
    }

    // At a fork the high lane's columns float as slabs, their undersides well clear of a car on the low
    // lane, so the two lanes read apart.
    val fork = puzzle.fork
    val slabBottom = if (fork != null) y(fork.upperBottom - 1.5) else floor

    // Columns, flush against each other: the one you ride in the accent colour, the rest neutral.
    for (index in puzzle.heights.indices) {
        val left = if (index == 0) -columnWidth * 3 else x(puzzle.edgeTime(index - 1))
        val right = if (index == model.lastColumn) width + columnWidth else x(puzzle.edgeTime(index))
        if (right <= 0 || left >= width) continue
        val crashedHere = model.crashedEdge?.let { it + 1 == index } ?: false
        if (fork == null || !fork.contains(index)) {
            drawColumn(model, index, false, left, right, y(model.drawnHeight(index)), floor, crashedHere)
            continue
        }
        // Both lanes. A crash at the split itself (a height in neither lane) marks both.
        for (dead in listOf(false, true)) {
            val upper = fork.isUpper(dead)
            if (dead && index == fork.wallColumn) {
                // The dead end: a wall filling the lane.
                val colour = if (crashedHere && model.onDeadEnd) Theme.failure else Theme.ink
                val wallTop = if (upper) -1f else slabBottom
                val wallBottom = if (upper) slabBottom else floor
                drawRect(colour, Offset(left, wallTop), Size(right - left, wallBottom - wallTop))
                continue
            }
            val crashed = crashedHere && (dead == model.onDeadEnd || index == fork.column)
            drawColumn(model, index, dead, left, right, y(model.drawnHeight(index, dead)), if (upper) slabBottom else floor, crashed)
        }
    }

    drawCar(model, playerX, y(model.drawnHeight(model.column, model.onDeadEnd)), min(levelHeight * 0.75f, columnWidth * 0.25f))
}

private fun DrawScope.drawColumn(
    model: LedgesModel, index: Int, dead: Boolean, left: Float, right: Float, top: Float, bottom: Float, crashed: Boolean,
) {
    val inLanes = model.puzzle.fork?.contains(index) == true
    val isYours = index == model.column && (!inLanes || dead == model.onDeadEnd)
    val fill = when {
        crashed -> Theme.failure.copy(alpha = 0.55f)
        isYours -> Theme.accent.copy(alpha = 0.45f)
        else -> Theme.mutedInk.let { it.copy(alpha = it.alpha * if (index < model.column) 0.18f else 0.38f) }
    }
    drawRect(fill, Offset(left, top), Size(right - left, max(0f, bottom - top)))
}

/**
 * A flat side-on car driving right along your platform, its front bumper at `frontX`: a body,
 * a cabin with a window, and two wheels that spin. It turns red if it crashes.
 */
private fun DrawScope.drawCar(model: LedgesModel, frontX: Float, groundY: Float, h: Float) {
    val colour = if (model.outcome == Outcome.LOST) Theme.failure else Theme.accent
    val paper = Theme.background
    val length = h * 1.6f
    val back = frontX - length
    val wheel = h * 0.21f
    val wheelY = groundY - wheel

    drawRoundRect(colour, Offset(back, groundY - h * 0.62f), Size(length, h * 0.62f - wheel * 0.7f), CornerRadius(h * 0.16f))
    val cabinX = back + length * 0.24f
    val cabinY = groundY - h
    val cabinW = length * 0.5f
    val cabinH = h * 0.45f
    drawRoundRect(colour, Offset(cabinX, cabinY), Size(cabinW, cabinH), CornerRadius(h * 0.18f))
    val inset = h * 0.08f
    drawRoundRect(
        paper,
        Offset(cabinX + inset, cabinY + inset + h * 0.02f),
        Size(cabinW - inset * 2, cabinH - inset * 2),
        CornerRadius(h * 0.1f),
    )

    // Wheels, with one spoke so you can see them turn.
    val spin = if (model.outcome == Outcome.PLAYING) model.time * 18 else 0.0
    val dx = (cos(spin) * wheel * 0.6).toFloat()
    val dy = (sin(spin) * wheel * 0.6).toFloat()
    for (cx in listOf(back + length * 0.24f, frontX - length * 0.22f)) {
        drawCircle(Theme.ink, wheel, Offset(cx, wheelY))
        drawLine(
            paper,
            Offset(cx - dx, wheelY - dy),
            Offset(cx + dx, wheelY + dy),
            strokeWidth = max(1.5f * density, wheel * 0.25f),
            cap = StrokeCap.Round,
        )
    }
}
