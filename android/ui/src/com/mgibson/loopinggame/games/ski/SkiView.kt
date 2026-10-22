package com.mgibson.loopinggame.games.ski

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotateRad
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.SteerSlider
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlinx.coroutines.delay
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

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
            BoxWithConstraints(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                val ratio = (SkiTuning.WIDTH / SkiTuning.VIEW_HEIGHT).toFloat()
                val width = min(maxWidth.value, maxHeight.value * ratio).dp
                Canvas(
                    Modifier
                        .size(width, width / ratio)
                        .clip(RoundedCornerShape(Theme.cornerRadius))
                        .background(Theme.surface),
                ) { drawCourse(game.model, ctx.rules.scored) }
            }
            SteerSlider(game.model.targetFraction, symbol = Icons.Filled.DownhillSkiing, thumb = 64.dp) { value -> game.update { steer(value) } }
        }
    }
}

/** One pip per gate: green once passed, red if missed. */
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
 * Snow: near-white in light mode, a dark blue-grey night slope in dark mode, so the gates, skier and
 * obstacles (which brighten in dark mode) stand out as much as they do by day.
 */
private val snow get() = Theme.dynamic(Color(0xFFF2F7FF), Color(0xFF303847))
/** Shading on the snow: mounds and ski tracks. */
private val snowShade = Color(0xFF8CA6CC).copy(alpha = 0.25f)
/** Pines: dark green on white snow, a lighter green on the night slope. */
private val pine get() = Theme.dynamic(Color(0xFF217345), Color(0xFF529E6B))
/** Rocks: mid grey by day, a lighter grey at night. */
private val rock get() = Theme.dynamic(Color(0xFF8C8C8C), Color(0xFFA8A8A8))

private fun DrawScope.drawCourse(model: SkiModel, scored: Boolean) {
    val s = size.width / SkiTuning.WIDTH.toFloat()
    val distance = model.distance
    fun screen(x: Double, y: Double) = Offset(x.toFloat() * s, (SkiTuning.LOOKAHEAD - (y - distance)).toFloat() * s)
    fun isVisible(y: Double) = y > distance - SkiTuning.SKIER_FROM_BOTTOM - 1.5 && y < distance + SkiTuning.LOOKAHEAD + 1.5

    // Snow, with soft mounds and the skier's tracks pressed into it.
    drawRect(snow)
    val moundColor = snowShade.copy(alpha = snowShade.alpha * 0.6f)
    for (bump in model.puzzle.bumps) {
        if (!isVisible(bump.y)) continue
        val c = screen(bump.x, bump.y)
        val w = bump.size.toFloat() * s
        drawOval(moundColor, Offset(c.x - w, c.y - w * 0.35f), Size(w * 2, w * 0.7f))
    }
    val trail = model.trail + SkiPoint(model.x, distance)
    if (trail.size > 1) {
        val tracks = Path()
        for (side in listOf(-0.07, 0.07)) {
            for ((index, point) in trail.withIndex()) {
                val p = screen(point.x + side, point.y)
                if (index == 0) tracks.moveTo(p.x, p.y) else tracks.lineTo(p.x, p.y)
            }
        }
        drawPath(tracks, snowShade, style = Stroke(max(1f * density, 0.035f * s), cap = StrokeCap.Round))
    }

    // Finish line.
    val finishY = screen(0.0, model.puzzle.finishY).y
    drawLine(
        Theme.success, Offset(0f, finishY), Offset(size.width, finishY), max(1.5f * density, 0.04f * s),
        pathEffect = PathEffect.dashPathEffect(floatArrayOf(8 * density, 6 * density)),
    )

    // Gates: two poles joined by a faint line. Passed gates fade; a missed gate turns red.
    for ((index, gate) in model.puzzle.gates.withIndex()) {
        if (!isVisible(gate.y)) continue
        val color = if (model.missedGate == index) Theme.failure else Theme.success
        val opacity = if (index < model.nextGate) 0.35f else 1f
        val left = screen(gate.leftPole, gate.y)
        val right = screen(gate.rightPole, gate.y)
        drawLine(color.copy(alpha = color.alpha * 0.6f * opacity), left, right, max(1.5f * density, 0.04f * s))
        val pole = 0.11f * s
        drawCircle(color.copy(alpha = color.alpha * opacity), pole, left)
        drawCircle(color.copy(alpha = color.alpha * opacity), pole, right)
        // Points duel: a dot at the centre of the gate to aim for.
        if (scored) {
            val muted = Theme.mutedInk
            drawCircle(muted.copy(alpha = muted.alpha * 0.7f * opacity), SkiTuning.AIM_DOT_RADIUS.toFloat() * s, screen(gate.x, gate.y))
        }
    }

    // Trees along the edges (scenery), then the obstacles, each inside its collision circle.
    for (tree in model.puzzle.decor) if (isVisible(tree.y)) drawObstacle(tree, screen(tree.x, tree.y), s, false)
    for ((index, obstacle) in model.puzzle.obstacles.withIndex()) {
        if (isVisible(obstacle.y)) drawObstacle(obstacle, screen(obstacle.x, obstacle.y), s, model.hitObstacle == index)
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

/** A tree is a pine seen from above: a star of branches round a darker centre. A rock is a flat lump. */
private fun DrawScope.drawObstacle(obstacle: SkiObstacle, c: Offset, s: Float, hit: Boolean) {
    val r = obstacle.radius.toFloat() * s
    when (obstacle.kind) {
        SkiObstacleKind.TREE -> {
            val star = Path()
            val points = 8
            for (i in 0 until points * 2) {
                val a = i.toDouble() / (points * 2) * 2 * PI
                val length = if (i % 2 == 0) r else r * 0.62f
                val px = c.x + cos(a).toFloat() * length
                val py = c.y + sin(a).toFloat() * length
                if (i == 0) star.moveTo(px, py) else star.lineTo(px, py)
            }
            star.close()
            drawPath(star, if (hit) Theme.failure else pine)
            drawCircle(Color.Black.copy(alpha = 0.25f), r * 0.3f, c)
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
            drawPath(lump, if (hit) Theme.failure else rock)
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
