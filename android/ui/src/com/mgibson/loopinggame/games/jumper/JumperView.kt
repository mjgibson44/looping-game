package com.mgibson.loopinggame.games.jumper

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.Flag
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.vector.VectorPainter
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.games.jumper.JumperModel.Outcome
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlinx.coroutines.delay
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

@Composable
fun JumperView(ctx: MiniGameContext) {
    val game = rememberModel { JumperModel(JumperGenerator.generate(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val flag = rememberVectorPainter(Icons.Filled.Flag)

    GameLoop(running = model.outcome == Outcome.PLAYING) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (outcome == Outcome.LOST) Haptics.thud()
        delay(if (outcome == Outcome.LOST) 450 else 150)
        ctx.finish(if (outcome == Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold("Don't get hit") {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            ProgressBar(model.progress)
            Canvas(
                Modifier
                    .fillMaxWidth()
                    .aspectRatio((JumperTuning.VIEW_WIDTH / JumperTuning.VIEW_HEIGHT).toFloat())
                    .clip(RoundedCornerShape(Theme.cornerRadius))
                    .background(Theme.surface),
            ) { drawLevel(game.model, flag) }
            Spacer(Modifier.weight(1f))
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                PressButton(
                    "Duck",
                    Modifier.weight(1f),
                    icon = Icons.Filled.ArrowDownward,
                    tint = Theme.warning,
                    isEnabled = model.outcome == Outcome.PLAYING,
                ) { game.update { duck() } }
                PressButton(
                    "Jump",
                    Modifier.weight(1f),
                    icon = Icons.Filled.ArrowUpward,
                    isEnabled = model.outcome == Outcome.PLAYING,
                ) { game.update { jump() } }
            }
        }
    }
}

/** How far through the level. */
@Composable
private fun ProgressBar(progress: Double) {
    val track = Theme.surfaceStrong
    val fill = Theme.success
    Canvas(Modifier.fillMaxWidth().height(6.dp)) {
        val r = CornerRadius(size.height / 2)
        drawRoundRect(track, cornerRadius = r)
        drawRoundRect(fill, size = Size(size.width * progress.toFloat(), size.height), cornerRadius = r)
    }
}

private fun DrawScope.drawLevel(model: JumperModel, flag: VectorPainter) {
    if (size.width <= 0 || size.height <= 0) return
    val t = JumperTuning
    val s = size.width / t.VIEW_WIDTH.toFloat()
    val line = max(1.5f * density, s * 0.04f)
    val groundY = size.height - t.GROUND_DEPTH.toFloat() * s
    fun screen(x: Double, y: Double) = Offset(x.toFloat() * s, groundY - y.toFloat() * s)
    val scroll = model.scroll

    // A pillar is a platform standing between pits: it reaches down through the pit.
    val obstacles = model.puzzle.obstacles
    fun isPit(index: Int, touching: Double): Boolean {
        if (index !in obstacles.indices || obstacles[index].kind != JumperObstacleKind.PIT) return false
        val pit = obstacles[index]
        return abs(pit.x - touching) < 1e-6 || abs(pit.x + pit.width - touching) < 1e-6
    }
    fun isPillar(index: Int): Boolean {
        val obstacle = obstacles[index]
        return obstacle.kind == JumperObstacleKind.PLATFORM &&
            (isPit(index - 1, obstacle.x) || isPit(index + 1, obstacle.x + obstacle.width))
    }

    // Ground (with gaps for pits and the pillars in them), with a dashed guide that scrolls to show
    // the speed. Only the gaps on screen matter; the ground is drawn as plain rectangles between them.
    val pits = obstacles.indices
        .filter {
            (obstacles[it].kind == JumperObstacleKind.PIT || isPillar(it)) &&
                obstacles[it].x - scroll < t.VIEW_WIDTH + 1 && obstacles[it].x + obstacles[it].width - scroll > -1
        }
        .map { obstacles[it] }
    val groundColor = Theme.surfaceStrong
    var groundStart = 0f
    for (pit in pits.sortedBy { it.x }) {
        val left = (pit.x - scroll).toFloat() * s
        if (left > groundStart) {
            drawRect(groundColor, Offset(groundStart, groundY), Size(left - groundStart, size.height - groundY))
        }
        groundStart = max(groundStart, left + pit.width.toFloat() * s)
    }
    if (groundStart < size.width) {
        drawRect(groundColor, Offset(groundStart, groundY), Size(size.width - groundStart, size.height - groundY))
    }
    val tickColor = Theme.mutedInk.let { it.copy(alpha = it.alpha * 0.4f) }
    var x = -(scroll % 1.0)
    while (x < t.VIEW_WIDTH + 1) {
        val worldX = x + scroll
        if (pits.none { worldX + 0.4 > it.x && worldX < it.x + it.width }) {
            drawLine(tickColor, screen(x, -t.GROUND_DEPTH / 2), screen(x + 0.4, -t.GROUND_DEPTH / 2), line, StrokeCap.Round)
        }
        x += 1
    }

    // Finish line and flag.
    val finishX = model.puzzle.finishX - scroll
    if (finishX < t.VIEW_WIDTH + 0.5) {
        drawLine(
            Theme.success,
            screen(finishX, 0.0),
            screen(finishX, t.VIEW_HEIGHT),
            strokeWidth = line * 1.5f,
            pathEffect = PathEffect.dashPathEffect(floatArrayOf(s * 0.2f, s * 0.15f)),
        )
        val icon = 20.dp.toPx()
        val at = screen(finishX + 0.35, 1.3)
        translate(at.x - icon / 2, at.y - icon / 2) {
            with(flag) { draw(Size(icon, icon), colorFilter = ColorFilter.tint(Theme.success)) }
        }
    }

    // Platforms are ground you can stand on (a pillar between pits reaches down through the pit);
    // walls (to jump) and hanging blocks (to duck under, or not to jump into) are hazards.
    val top = t.VIEW_HEIGHT - t.GROUND_DEPTH
    val floorColor = Theme.mutedInk.let { it.copy(alpha = it.alpha * 0.45f) }
    val corner = CornerRadius(s * 0.08f)
    for ((index, obstacle) in obstacles.withIndex()) {
        val left = obstacle.x - scroll
        if (left > t.VIEW_WIDTH) break
        if (left + obstacle.width < 0) continue
        val origin: Offset
        val rectSize: Size
        when (obstacle.kind) {
            JumperObstacleKind.WALL, JumperObstacleKind.PLATFORM -> {
                origin = screen(left, obstacle.height)
                // A pillar runs off the bottom of the canvas (so its lower corners are clipped).
                val bottom = if (isPillar(index)) -t.GROUND_DEPTH - 0.2 else 0.0
                rectSize = Size(obstacle.width.toFloat() * s, (obstacle.height - bottom).toFloat() * s)
            }
            JumperObstacleKind.HIGH, JumperObstacleKind.CEILING -> {
                origin = screen(left, top)
                rectSize = Size(obstacle.width.toFloat() * s, (top - obstacle.height).toFloat() * s)
            }
            JumperObstacleKind.PIT -> continue
        }
        val color = when {
            model.hitObstacleIndex == index -> Theme.failure
            obstacle.kind == JumperObstacleKind.PLATFORM -> floorColor
            else -> Theme.ink
        }
        drawRoundRect(color, origin, rectSize, corner)
    }

    // Player: a stick figure filling its hitbox. It runs, tucks its legs in the air and crouches to duck.
    val height = model.playerVisualHeight
    val origin = screen(t.PLAYER_X - t.PLAYER_WIDTH / 2, model.playerBottom + height)
    val color = if (model.outcome == Outcome.LOST) Theme.failure else Theme.accent
    drawStickFigure(model, origin, Size(t.PLAYER_WIDTH.toFloat() * s, height.toFloat() * s), color, s)
}

private fun DrawScope.drawStickFigure(model: JumperModel, origin: Offset, box: Size, color: Color, s: Float) {
    val w = box.width
    val h = box.height
    fun p(fx: Float, fy: Float) = Offset(origin.x + fx * w, origin.y + fy * h)
    val limbs = Path()
    fun line(a: Offset, b: Offset, c: Offset? = null) {
        limbs.moveTo(a.x, a.y)
        limbs.lineTo(b.x, b.y)
        if (c != null) limbs.lineTo(c.x, c.y)
    }
    val head: Offset
    val r: Float
    if (model.isDucking) {
        // Crouched low, leaning forward.
        r = h * 0.2f
        head = p(0.74f, 0.22f)
        val hip = p(0.3f, 0.55f)
        line(p(0.6f, 0.38f), hip)
        line(hip, p(0.5f, 0.75f), p(0.38f, 1f))
        line(hip, p(0.2f, 0.8f), p(0.1f, 1f))
        line(p(0.55f, 0.42f), p(0.9f, 0.6f))
    } else {
        r = min(w * 0.24f, h * 0.13f)
        head = p(0.55f, 0.13f)
        val neck = p(0.5f, 0.26f)
        val hip = p(0.46f, 0.6f)
        line(neck, hip)
        if (model.isAirborne) {
            // In the air: knees up, arms raised.
            line(hip, p(0.85f, 0.7f), p(0.5f, 0.92f))
            line(hip, p(0.7f, 0.8f), p(0.3f, 0.95f))
            line(p(0.5f, 0.32f), p(0.95f, 0.12f))
            line(p(0.5f, 0.32f), p(0.1f, 0.18f))
        } else {
            // Running: legs and arms swing in opposite phase.
            val swing = sin(model.time * 2 * PI * 3).toFloat()
            line(hip, p(0.5f + 0.3f * swing, 0.8f), p(0.46f + 0.42f * swing, 1f))
            line(hip, p(0.5f - 0.3f * swing, 0.8f), p(0.46f - 0.42f * swing, 1f))
            line(p(0.5f, 0.33f), p(0.5f - 0.35f * swing, 0.5f))
            line(p(0.5f, 0.33f), p(0.5f + 0.35f * swing, 0.5f))
        }
    }
    drawPath(limbs, color, style = Stroke(max(2f * density, 0.08f * s), cap = StrokeCap.Round, join = StrokeJoin.Round))
    drawCircle(color, r, head)
}
