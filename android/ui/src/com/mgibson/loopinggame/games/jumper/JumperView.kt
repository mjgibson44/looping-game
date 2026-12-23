package com.mgibson.loopinggame.games.jumper

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.Flag
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.vector.VectorPainter
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.games.jumper.JumperModel.Outcome
import com.mgibson.loopinggame.ui.components.BrandShapes
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.drawSparks
import com.mgibson.loopinggame.ui.components.miniGameEdgeToEdge
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlinx.coroutines.delay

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
        // The course (straight on the paper, to the screen's sides) and the buttons split the height
        // evenly. The course is scaled by its width, so a taller one shows more sky.
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            ProgressBar(model.progress, Modifier.miniGamePlayArea())
            Canvas(Modifier.weight(1f).miniGameEdgeToEdge().fillMaxWidth().clipToBounds()) { drawLevel(game.model, flag) }
            Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                PressButton(
                    "Duck",
                    Modifier.weight(1f),
                    icon = Icons.Filled.ArrowDownward,
                    tint = Theme.ink,
                    isEnabled = model.outcome == Outcome.PLAYING,
                    fillsHeight = true,
                ) { game.update { duck() } }
                PressButton(
                    "Jump",
                    Modifier.weight(1f),
                    icon = Icons.Filled.ArrowUpward,
                    isEnabled = model.outcome == Outcome.PLAYING,
                    fillsHeight = true,
                ) { game.update { jump() } }
            }
        }
    }
}

/** How far through the level. */
@Composable
private fun ProgressBar(progress: Double, modifier: Modifier) {
    val track = Theme.surfaceStrong
    val fill = Theme.success
    Canvas(modifier.fillMaxWidth().height(6.dp)) {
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
    // World height at the top of the canvas: hanging blocks hang from here.
    val top = (groundY / s).toDouble()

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
            screen(finishX, top),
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

    // Player: the logo's thumbs-up hand, in the logo's colours, on two legs inside its hitbox. It runs,
    // tucks its legs in the air and crouches to duck. A crash throws the logo's sparks.
    val height = model.playerVisualHeight
    val origin = screen(t.PLAYER_X - t.PLAYER_WIDTH / 2, model.playerBottom + height)
    drawThumb(model, Rect(origin, Size(t.PLAYER_WIDTH.toFloat() * s, height.toFloat() * s)), s)
}

private fun DrawScope.drawThumb(model: JumperModel, box: Rect, s: Float) {
    val w = box.width
    val h = box.height
    val bounds = BrandShapes.bounds
    // Standing, the legs take the bottom third. Crouched, the hand drops onto its feet and only the toes
    // peek out underneath (the hand keeps its shape, sized to the lower duck box).
    val handHeight = h * (if (model.isDucking) 0.88f else 0.66f)
    val scale = min(w / bounds.width, handHeight / bounds.height)
    val handBottom = box.top + handHeight
    val handLeft = box.center.x - bounds.width * scale / 2

    // Legs come from under the fist, in the cuff's colour, each ending in a foot pointing ahead.
    val hipY = handBottom - 0.03f * h
    val toe = 0.16f * w
    val legs = Path()
    for ((i, x) in listOf(54f, 80f).withIndex()) {
        val hipX = handLeft + (x - bounds.left) * scale
        if (model.isDucking) {
            // Just the feet, flat under the fist.
            legs.moveTo(hipX - 0.04f * w, box.bottom)
            legs.lineTo(hipX + toe, box.bottom)
            continue
        }
        val foot: Offset
        legs.moveTo(hipX, hipY)
        if (model.isAirborne) {
            // Knees up, feet tucked back.
            legs.lineTo(hipX + 0.14f * w, hipY + (box.bottom - hipY) * 0.45f)
            foot = if (i == 0) Offset(hipX - 0.08f * w, box.bottom) else Offset(hipX - 0.02f * w, box.bottom - 0.06f * h)
        } else {
            // Running: the legs swing in opposite phase, the foot off the ground on the way forward.
            val phase = model.time * 2 * PI * 3 + if (i == 0) 0.0 else PI
            val lift = max(0f, cos(phase).toFloat()) * 0.08f * h
            foot = Offset(hipX + 0.2f * w * sin(phase).toFloat(), box.bottom - lift)
        }
        legs.lineTo(foot.x, foot.y)
        legs.lineTo(foot.x + toe, foot.y)
    }
    drawPath(
        legs, BrandShapes.cuffColor,
        style = Stroke(max(2f * density, 0.08f * s), cap = StrokeCap.Round, join = StrokeJoin.Round),
    )

    withTransform({
        translate(handLeft, handBottom - bounds.height * scale)
        scale(scale, scale, Offset.Zero)
        translate(-bounds.left, -bounds.top)
    }) {
        drawPath(BrandShapes.hand, BrandShapes.handColor)
        drawPath(BrandShapes.cuff, BrandShapes.cuffColor)
        if (model.outcome == Outcome.LOST) drawSparks(1f)
    }
}
