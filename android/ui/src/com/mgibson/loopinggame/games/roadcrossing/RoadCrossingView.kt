package com.mgibson.loopinggame.games.roadcrossing

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.East
import androidx.compose.material.icons.filled.Flag
import androidx.compose.material.icons.filled.West
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.VectorPainter
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.CONTROL_ROW_HEIGHT
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import androidx.compose.ui.graphics.Color
import kotlinx.coroutines.delay
import kotlin.math.PI
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/** Rows on screen at once. Longer roads scroll, keeping the player near the middle. */
private const val VISIBLE_ROWS = 10

@Composable
fun RoadCrossingView(ctx: MiniGameContext) {
    val game = rememberModel {
        RoadCrossingModel(RoadCrossingGenerator.generate(ctx.difficulty, ctx.makeRNG(), ctx.rules.bonuses))
    }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val measurer = rememberTextMeasurer()
    val flag = rememberVectorPainter(Icons.Filled.Flag)
    val shownRows = min(model.puzzle.rowCount, VISIBLE_ROWS).toDouble()

    GameLoop(running = model.outcome == RoadCrossingModel.Outcome.PLAYING) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.bonusCollected) {
        if (model.bonusCollected) ctx.bonus(RoadCrossingTuning.BONUS_SECONDS)
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == RoadCrossingModel.Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (outcome == RoadCrossingModel.Outcome.LOST) Haptics.thud()
        delay(if (outcome == RoadCrossingModel.Outcome.LOST) 450 else 150)
        ctx.finish(if (outcome == RoadCrossingModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold("Get across") {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                Column(
                    Modifier.miniGamePlayArea(),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    ProgressBar((model.visualRow / model.puzzle.goalRow).toFloat(), model.outcome == RoadCrossingModel.Outcome.WON)
                    Canvas(
                        Modifier
                            .aspectRatio((RoadCrossingTuning.WIDTH / shownRows).toFloat())
                            .clip(RoundedCornerShape(Theme.cornerRadius))
                            .background(Theme.surface),
                    ) { drawRoad(game.model, shownRows, measurer, flag) }
                }
            }
            val playing = model.outcome == RoadCrossingModel.Outcome.PLAYING
            // Step left, hop forward, step right, all the same width. There's no going back.
            Row(Modifier.fillMaxWidth().height(CONTROL_ROW_HEIGHT), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                MoveButton(playing, "Left", Icons.Filled.West, Modifier.weight(1f)) { game.update { move(RoadCrossingMove.LEFT) } }
                MoveButton(playing, "Hop", Icons.Filled.ArrowUpward, Modifier.weight(1f)) { game.update { move(RoadCrossingMove.FORWARD) } }
                MoveButton(playing, "Right", Icons.Filled.East, Modifier.weight(1f)) { game.update { move(RoadCrossingMove.RIGHT) } }
            }
        }
    }
}

@Composable
private fun MoveButton(isEnabled: Boolean, label: String, icon: ImageVector, modifier: Modifier, onPress: () -> Unit) {
    PressButton(label, modifier, icon = icon, isEnabled = isEnabled,
        fillsHeight = true, iconOnly = true, onPress = onPress)
}

/** How far across the road you are. */
@Composable
private fun ProgressBar(share: Float, won: Boolean) {
    BoxWithConstraints(Modifier.fillMaxWidth().height(6.dp).background(Theme.surfaceStrong, RoundedCornerShape(50))) {
        Box(
            Modifier
                .fillMaxHeight()
                .width(max(maxHeight.value, maxWidth.value * share).dp)
                .background(if (won) Theme.success else Theme.accent, RoundedCornerShape(50)),
        )
    }
}

private fun DrawScope.drawRoad(model: RoadCrossingModel, shown: Double, measurer: TextMeasurer, flag: VectorPainter) {
    val puzzle = model.puzzle
    val width = size.width
    val s = width / RoadCrossingTuning.WIDTH.toFloat()
    val rows = puzzle.rowCount
    val line = max(1.5f * density, s * 0.04f)
    // The lowest row on screen follows the player (smoothly, mid-hop), stopping at either end.
    val bottom = min(max(model.visualRow - (shown - 1) / 2, 0.0), rows - shown)
    fun rowTop(row: Double): Float = ((bottom + shown - 1 - row) * s).toFloat()

    // Ground: the play area shows through on safe rows, road lanes are a stronger fill.
    for ((index, lane) in puzzle.lanes.withIndex()) {
        val top = rowTop(index.toDouble())
        if (index == puzzle.goalRow) {
            drawRect(Theme.success.copy(alpha = 0.18f), Offset(0f, top), Size(width, s))
        } else if (!lane.isSafe) {
            drawRect(Theme.surfaceStrong, Offset(0f, top), Size(width, s))
        }
    }

    // Dashed line between neighbouring traffic lanes.
    val dash = PathEffect.dashPathEffect(floatArrayOf(s * 0.3f, s * 0.25f))
    for (index in 0 until rows - 1) {
        if (puzzle.lanes[index].isSafe || puzzle.lanes[index + 1].isSafe) continue
        val y = rowTop(index.toDouble())
        drawLine(Theme.mutedInk.copy(alpha = Theme.mutedInk.alpha * 0.4f), Offset(0f, y), Offset(width, y), line, pathEffect = dash)
    }

    // Traffic: one rounded rect per car, with a small marker on its front. Same rect as the hitbox basis.
    val ink = Theme.ink
    val front = Theme.background.copy(alpha = 0.5f)
    for ((index, lane) in puzzle.lanes.withIndex()) {
        if (lane.isSafe) continue
        val y = rowTop(index.toDouble())
        for (car in lane.cars) {
            val x = lane.carX(car, model.time)
            for (k in -1..0) {
                val left = x + k * lane.period
                if (left >= RoadCrossingTuning.WIDTH || left + car.length <= 0) continue
                val rx = left.toFloat() * s + 1
                val ry = y + s * 0.15f
                val rw = car.length.toFloat() * s - 2
                val rh = s * 0.7f
                drawRoundRect(ink, Offset(rx, ry), Size(rw, rh), CornerRadius(s * 0.18f))
                val markerX = if (lane.speed > 0) rx + rw - s * 0.22f else rx + s * 0.12f
                drawRoundRect(front, Offset(markerX, ry + s * 0.16f), Size(s * 0.1f, rh - s * 0.32f), CornerRadius(s * 0.05f))
            }
        }
    }

    // Bonus diamond riding with the traffic, until it's picked up.
    val bonusRow = puzzle.bonusRow
    val bonus = bonusRow?.let { puzzle.lanes[it].bonus }
    if (bonusRow != null && bonus != null && !model.bonusCollected) {
        val lane = puzzle.lanes[bonusRow]
        val x = lane.carX(bonus, model.time)
        val half = bonus.length.toFloat() / 2 * s
        val style = TextStyle(color = Color.White, fontSize = (s * 0.26f).toSp(), fontWeight = AppFont.heavy)
        val label = measurer.measure("+${RoadCrossingTuning.BONUS_SECONDS.toInt()}", style)
        for (k in -1..0) {
            val centreX = (x + k * lane.period + bonus.length / 2).toFloat() * s
            if (centreX <= -half || centreX >= width + half) continue
            val c = Offset(centreX, rowTop(bonusRow.toDouble()) + s / 2)
            val r = s * 0.4f
            val diamond = Path().apply {
                moveTo(c.x, c.y - r)
                lineTo(c.x + half, c.y)
                lineTo(c.x, c.y + r)
                lineTo(c.x - half, c.y)
                close()
            }
            drawPath(diamond, Theme.warning)
            drawText(label, topLeft = Offset(c.x - label.size.width / 2f, c.y - label.size.height / 2f))
        }
    }

    // Goal flag.
    val flagSize = 18.dp.toPx()
    translate(width - s * 0.5f - flagSize / 2, rowTop(puzzle.goalRow.toDouble()) + s / 2 - flagSize / 2) {
        with(flag) { draw(Size(flagSize, flagSize), colorFilter = ColorFilter.tint(Theme.success)) }
    }

    // Player: a circle that swells slightly mid-hop.
    val lift = if (model.isMoving) sin(model.hopProgress * PI).toFloat() else 0f
    val diameter = RoadCrossingTuning.PLAYER_WIDTH.toFloat() * s * (1 + lift * 0.18f)
    val center = Offset(model.visualX.toFloat() * s, rowTop(model.visualRow) + s / 2)
    drawCircle(if (model.outcome == RoadCrossingModel.Outcome.LOST) Theme.failure else Theme.accent, diameter / 2, center)
}
