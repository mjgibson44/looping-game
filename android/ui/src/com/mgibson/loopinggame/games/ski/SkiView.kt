package com.mgibson.loopinggame.games.ski

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.DownhillSkiing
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
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.rotateRad
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.ui.components.EDGE_TO_EDGE_EXTRA
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.SteerSlider
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGameEdgeToEdge
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlinx.coroutines.delay

@Composable
fun SkiView(ctx: MiniGameContext) {
    val game = rememberModel { SkiModel(SkiGenerator.generate(ctx.difficulty, ctx.makeRNG(), bonuses = ctx.rules.bonuses)) }
    val reported = remember { mutableStateOf(false) }
    val paidDiamonds = remember { mutableIntStateOf(0) }
    val model = game.model

    GameLoop(running = model.outcome == SkiModel.Outcome.PLAYING) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.passedGates) { if (model.passedGates > 0) Sound.play(Sound.Effect.TICK) }
    LaunchedEffect(model.collectedDiamonds.size) {
        val count = model.collectedDiamonds.size
        if (!ctx.rules.bonuses) return@LaunchedEffect
        repeat(max(0, count - paidDiamonds.intValue)) { ctx.bonus(SkiTuning.DIAMOND_SECONDS) }
        paidDiamonds.intValue = max(paidDiamonds.intValue, count)
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == SkiModel.Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (outcome == SkiModel.Outcome.LOST) Haptics.thud()
        delay(if (outcome == SkiModel.Outcome.LOST) 450L else 150L)
        if (ctx.rules.scored) ctx.score(model.quality)
        ctx.finish(if (outcome == SkiModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold("Ski through the gates") {
        Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            GatePips(game)
            // The canvas fills the screen out to the sides; the course keeps its proportions in the middle.
            Canvas(Modifier.weight(1f).miniGameEdgeToEdge().fillMaxWidth().clipToBounds()) {
                drawCourse(game.model, ctx.rules.scored)
            }
            SteerSlider(game.model.targetFraction, symbol = Icons.Filled.DownhillSkiing) { value -> game.update { steer(value) } }
        }
    }
}

/** One pip per gate: ink once passed, red if missed. */
@Composable
private fun GatePips(game: ModelState<SkiModel>) {
    val model = game.model
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
        for (index in model.puzzle.gates.indices) {
            val color = when {
                index < model.nextGate -> Theme.success
                index == model.missedGate -> Theme.failure
                else -> Theme.surfaceStrong
            }
            Box(Modifier.size(16.dp, 8.dp).background(color, RoundedCornerShape(50)))
        }
        Icon(
            Icons.Filled.SportsScore, null,
            tint = if (model.outcome == SkiModel.Outcome.WON) Theme.success else Theme.mutedInk,
            modifier = Modifier.size(16.dp),
        )
    }
}

// Drawing

/**
 * Snow is the screen's own paper, with no card behind the course; trees and rocks are ink, like every
 * other hazard.
 */
private fun DrawScope.drawCourse(model: SkiModel, scored: Boolean) {
    // The course is WIDTH × VIEW_HEIGHT units, as large as fits inside the side gaps, centred.
    val s = min((size.width - EDGE_TO_EDGE_EXTRA.toPx()) / SkiTuning.WIDTH.toFloat(), size.height / SkiTuning.VIEW_HEIGHT.toFloat())
    val left = (size.width - SkiTuning.WIDTH.toFloat() * s) / 2
    val top = (size.height - SkiTuning.VIEW_HEIGHT.toFloat() * s) / 2
    val distance = model.distance
    fun screen(x: Double, y: Double) =
        Offset(left + x.toFloat() * s, top + (SkiTuning.LOOKAHEAD - (y - distance)).toFloat() * s)
    fun isVisible(y: Double) = y > distance - SkiTuning.SKIER_FROM_BOTTOM - 1.5 && y < distance + SkiTuning.LOOKAHEAD + 1.5

    // Finish line.
    val finishY = screen(0.0, model.puzzle.finishY).y
    drawLine(
        Theme.success, Offset(0f, finishY), Offset(size.width, finishY), max(1.5f * density, 0.04f * s),
        pathEffect = PathEffect.dashPathEffect(floatArrayOf(8 * density, 6 * density)),
    )

    // Gates: two orange poles joined by a faint line. Passed gates fade; a missed gate turns red.
    for ((index, gate) in model.puzzle.gates.withIndex()) {
        if (!isVisible(gate.y)) continue
        val color = if (model.missedGate == index) Theme.failure else Theme.accent
        val opacity = if (index < model.nextGate) 0.35f else 1f
        val leftPole = screen(gate.leftPole, gate.y)
        val rightPole = screen(gate.rightPole, gate.y)
        drawLine(color.copy(alpha = color.alpha * 0.6f * opacity), leftPole, rightPole, max(1.5f * density, 0.04f * s))
        val pole = 0.11f * s
        drawCircle(color.copy(alpha = color.alpha * opacity), pole, leftPole)
        drawCircle(color.copy(alpha = color.alpha * opacity), pole, rightPole)
        // Points duel: a dot at the centre of the gate to aim for.
        if (scored) {
            val muted = Theme.mutedInk
            drawCircle(muted.copy(alpha = muted.alpha * 0.7f * opacity), SkiTuning.AIM_DOT_RADIUS.toFloat() * s, screen(gate.x, gate.y))
        }
    }

    // Trees along the edges (scenery), then the obstacles, each inside its collision circle.
    for (tree in model.puzzle.decor) if (isVisible(tree.y)) drawObstacle(tree, screen(tree.x, tree.y), s, hit = false, scenery = true)
    for ((index, obstacle) in model.puzzle.obstacles.withIndex()) {
        if (isVisible(obstacle.y)) drawObstacle(obstacle, screen(obstacle.x, obstacle.y), s, hit = model.hitObstacle == index, scenery = false)
    }

    // Bonus diamonds, until picked up.
    for ((index, diamond) in model.puzzle.diamonds.withIndex()) {
        if (!isVisible(diamond.y) || index in model.collectedDiamonds) continue
        val c = screen(diamond.x, diamond.y)
        val w = SkiTuning.DIAMOND_RADIUS.toFloat() * s
        val h = w * 1.35f
        val shape = Path().apply {
            moveTo(c.x, c.y - h)
            lineTo(c.x + w, c.y)
            lineTo(c.x, c.y + h)
            lineTo(c.x - w, c.y)
            close()
        }
        drawPath(shape, Theme.warning)
    }

    drawSkier(model, screen(model.x, distance), s)
}

/**
 * A tree is a pine, one flat triangle; a rock is a flat lump in muted ink. Edge trees are faded, since
 * they're only scenery.
 */
private fun DrawScope.drawObstacle(obstacle: SkiObstacle, c: Offset, s: Float, hit: Boolean, scenery: Boolean) {
    val r = obstacle.radius.toFloat() * s
    val base = if (obstacle.kind == SkiObstacleKind.TREE) Theme.ink else Theme.mutedInk
    val color = if (hit) Theme.failure else if (scenery) base.copy(alpha = base.alpha * 0.3f) else base
    when (obstacle.kind) {
        SkiObstacleKind.TREE -> {
            val pine = Path().apply {
                moveTo(c.x, c.y - r * 1.15f)
                lineTo(c.x + r, c.y + r * 0.75f)
                lineTo(c.x - r, c.y + r * 0.75f)
                close()
            }
            drawPath(pine, color)
        }
        SkiObstacleKind.ROCK -> {
            val lump = Path()
            for ((i, factor) in obstacle.shape.withIndex()) {
                val a = i.toDouble() / obstacle.shape.size * 2 * PI
                val px = c.x + (cos(a) * factor).toFloat() * r
                val py = c.y + (sin(a) * factor).toFloat() * r
                if (i == 0) lump.moveTo(px, py) else lump.lineTo(px, py)
            }
            lump.close()
            drawPath(lump, color)
        }
    }
}

/**
 * The skier from above, heading up the screen: two skis angled with the turn, poles out to the sides, a
 * jacket and a helmeted head.
 */
private fun DrawScope.drawSkier(model: SkiModel, c: Offset, s: Float) {
    val jacket = if (model.outcome == SkiModel.Outcome.LOST) Theme.failure else Theme.accent
    val lean = max(-1.0, min(1.0, model.lean / SkiTuning.MAX_LATERAL_SPEED))
    val ink = Theme.ink
    translate(c.x, c.y) {
        rotateRad((lean * 0.6).toFloat(), pivot = Offset.Zero) {
            val skiLength = 0.62f * s
            val skiWidth = 0.07f * s
            val skiGap = 0.1f * s
            for (side in listOf(-1f, 1f)) {
                drawRoundRect(
                    ink, Offset(side * skiGap - skiWidth / 2, -skiLength * 0.6f), Size(skiWidth, skiLength),
                    CornerRadius(skiWidth / 2),
                )
            }
            for (side in listOf(-1f, 1f)) {
                drawLine(
                    ink.copy(alpha = ink.alpha * 0.7f), Offset(side * 0.16f * s, -0.02f * s), Offset(side * 0.3f * s, 0.26f * s),
                    max(1f * density, 0.025f * s), StrokeCap.Round,
                )
            }
            drawRoundRect(jacket, Offset(-0.17f * s, -0.1f * s), Size(0.34f * s, 0.22f * s), CornerRadius(0.1f * s))
            drawCircle(ink, 0.085f * s, Offset(0f, -0.06f * s))
        }
    }
}
