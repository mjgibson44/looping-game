package com.mgibson.loopinggame.games.spaceshipdefense

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material.icons.filled.Replay
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.STEER_THUMB
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlinx.coroutines.launch
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin

@Composable
fun SpaceshipDefenseView(ctx: MiniGameContext) {
    val game = rememberModel {
        SpaceshipDefenseModel(SpaceshipDefenseGenerator.make(ctx.difficulty, ctx.makeRNG(), ctx.rules.bonuses))
    }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val measurer = rememberTextMeasurer()

    GameLoop(running = model.outcome == SpaceshipDefenseModel.Outcome.PLAYING) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.destroyed) { if (model.destroyed > 0) Haptics.tap() }
    LaunchedEffect(model.bonusEarned) {
        if (model.bonusEarned && ctx.rules.bonuses) ctx.bonus(SpaceshipDefensePuzzle.BONUS_SECONDS)
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (reported.value || outcome == SpaceshipDefenseModel.Outcome.PLAYING) return@LaunchedEffect
        reported.value = true
        if (ctx.rules.scored) ctx.score(model.quality)
        ctx.finish(if (outcome == SpaceshipDefenseModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold("Defend the ship") {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    Pips(model.puzzle.count, model.destroyed, Modifier.miniGamePlayArea())
                    Canvas(Modifier.aspectRatio(1f)) { drawField(game.model, measurer) }
                }
            }
            TurnSlider(model.aim) { turns -> game.update { turn(turns) } }
        }
    }
}

/** One pip per asteroid; filled pips are destroyed ones. */
@Composable
private fun Pips(count: Int, destroyed: Int, modifier: Modifier) {
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for (index in 0 until count) {
            Box(Modifier.size(10.dp).background(if (index < destroyed) Theme.success else Theme.surfaceStrong, CircleShape))
        }
    }
}

private fun DrawScope.drawField(model: SpaceshipDefenseModel, measurer: TextMeasurer) {
    val center = Offset(size.width / 2, size.height / 2)
    val scale = size.width / 2
    fun point(x: Double, y: Double) = Offset(center.x + x.toFloat() * scale, center.y + y.toFloat() * scale)
    val line = max(1.5f * density, scale * 0.008f)

    // The play area is the disc the asteroids cross; they slide in from beyond its edge.
    drawCircle(Theme.surface, scale, center)
    val field = Path().apply { addOval(androidx.compose.ui.geometry.Rect(center, scale)) }
    clipPath(field) {
        // Aim guide out to the bullet range.
        val heading = model.heading
        val shipRadius = SpaceshipDefensePuzzle.SHIP_RADIUS
        val range = model.puzzle.bulletRange
        drawLine(
            Theme.mutedInk.copy(alpha = Theme.mutedInk.alpha * 0.5f),
            point(cos(heading) * shipRadius * 1.6, sin(heading) * shipRadius * 1.6),
            point(cos(heading) * range, sin(heading) * range),
            line,
            pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 6.dp.toPx())),
        )

        // Asteroids: a lumpy polygon round the collision radius.
        val ink = Theme.ink
        for (asteroid in model.asteroids) {
            val p = asteroid.position
            drawPath(lumpy(asteroid.shape, asteroid.rotation, asteroid.radius) { x, y -> point(p.x + x, p.y + y) }, ink)
        }

        // The bonus rock: small, in the bonus colour, drifting across a top corner.
        val bonusPosition = model.bonusPosition
        val bonus = model.puzzle.bonus
        if (bonusPosition != null && bonus != null) {
            val spin = (model.bonusAge ?: 0.0) * 1.5 * bonus.direction
            drawPath(
                lumpy(bonus.shape, spin, SpaceshipDefensePuzzle.BONUS_RADIUS) { x, y -> point(bonusPosition.x + x, bonusPosition.y + y) },
                Theme.warning,
            )
        }

        // Bullets, at their collision radius.
        val bulletR = SpaceshipDefensePuzzle.BULLET_RADIUS.toFloat() * scale
        val accent = Theme.accent
        for (bullet in model.bullets) drawCircle(accent, bulletR, point(bullet.x, bullet.y))

        // Explosions: one ring that grows and fades. The ship's own is the failure colour.
        for (explosion in model.explosions) {
            val progress = min(max(explosion.age / SpaceshipDefenseModel.EXPLOSION_DURATION, 0.0), 1.0)
            val isShip = explosion.x == 0.0 && explosion.y == 0.0
            val r = (explosion.size * (1 + 0.8 * progress)).toFloat() * scale
            val color = if (isShip) Theme.failure else if (explosion.bonus) Theme.warning else Theme.ink
            val alpha = (1 - progress).toFloat()
            drawCircle(color.copy(alpha = alpha), r, point(explosion.x, explosion.y), style = Stroke(line))
            if (explosion.bonus) {
                val label = measurer.measure(
                    "+${SpaceshipDefensePuzzle.BONUS_SECONDS.toInt()}",
                    TextStyle(color = Theme.warning.copy(alpha = alpha), fontSize = 16.sp, fontWeight = AppFont.heavy),
                )
                val at = point(explosion.x * 0.86, explosion.y * 0.86)
                drawText(label, topLeft = Offset(at.x - label.size.width / 2f, at.y - label.size.height / 2f))
            }
        }

        // Ship: an arrowhead inside its collision radius, nose where the bullets leave.
        val wing = 2.45 // radians either side of the nose
        val ship = Path().apply {
            point(cos(heading) * shipRadius, sin(heading) * shipRadius).let { moveTo(it.x, it.y) }
            point(cos(heading + wing) * shipRadius, sin(heading + wing) * shipRadius).let { lineTo(it.x, it.y) }
            point(cos(heading) * -shipRadius * 0.35, sin(heading) * -shipRadius * 0.35).let { lineTo(it.x, it.y) }
            point(cos(heading - wing) * shipRadius, sin(heading - wing) * shipRadius).let { lineTo(it.x, it.y) }
            close()
        }
        drawPath(ship, if (model.outcome == SpaceshipDefenseModel.Outcome.LOST) Theme.failure else Theme.accent)
    }
}

/** A closed polygon through `shape.size` points round a circle of `radius`, each pushed out by its multiplier. */
private inline fun lumpy(shape: List<Double>, rotation: Double, radius: Double, point: (Double, Double) -> Offset): Path {
    val path = Path()
    val n = shape.size
    for (i in 0 until n) {
        val a = rotation + i.toDouble() / n * 2 * PI
        val r = radius * shape[i]
        val v = point(cos(a) * r, sin(a) * r)
        if (i == 0) path.moveTo(v.x, v.y) else path.lineTo(v.x, v.y)
    }
    path.close()
    return path
}

/**
 * A spring-loaded turn control. Dragging the thumb sideways spins the ship (one track width is a full
 * turn) and letting go springs the thumb back to the middle while the ship keeps its heading, so the
 * ship can be spun round endlessly with repeated swipes. The thumb shows the ship's heading.
 */
@Composable
private fun TurnSlider(aim: Double, onTurn: (Double) -> Unit) {
    val thumb = STEER_THUMB
    val turn by rememberUpdatedState(onTurn)
    val offset = remember { Animatable(0f) }
    val scope = rememberCoroutineScope()
    BoxWithConstraints(Modifier.fillMaxWidth().height(thumb + 24.dp)) {
        val density = LocalDensity.current
        val thumbPx = with(density) { thumb.toPx() }
        val usable = max(with(density) { maxWidth.toPx() } - thumbPx, 1f)
        Box(
            Modifier
                .fillMaxWidth()
                .height(thumb)
                .pointerInput(usable) {
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        down.consume()
                        var lastX = down.position.x
                        val startX = down.position.x
                        scope.launch { offset.snapTo(0f) }
                        while (true) {
                            val event = awaitPointerEvent()
                            val pointer = event.changes.firstOrNull { it.id == down.id } ?: break
                            pointer.consume()
                            if (!pointer.pressed) break
                            val x = pointer.position.x
                            turn(((x - lastX) / usable).toDouble())
                            lastX = x
                            val clamped = (x - startX).coerceIn(-usable / 2, usable / 2)
                            scope.launch { offset.snapTo(clamped) }
                        }
                        scope.launch { offset.animateTo(0f, spring(dampingRatio = 0.7f, stiffness = 630f)) }
                    }
                },
        ) {
            Box(
                Modifier
                    .align(Alignment.Center)
                    .padding(horizontal = thumb / 2 - 7.dp)
                    .fillMaxWidth()
                    .height(14.dp)
                    .background(Theme.surfaceStrong, RoundedCornerShape(50)),
            )
            Box(
                Modifier
                    .align(Alignment.Center)
                    .offset { IntOffset(offset.value.roundToInt(), 0) }
                    .size(thumb)
                    .background(Theme.ink, CircleShape),
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Filled.Navigation, null, tint = Theme.background, modifier = Modifier.size(30.dp).rotate((aim * 360).toFloat()))
            }
        }
        Row(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(horizontal = 2.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Icon(Icons.Filled.Replay, "Turn anticlockwise", tint = Theme.mutedInk, modifier = Modifier.size(16.dp))
            Icon(Icons.Filled.Replay, "Turn clockwise", tint = Theme.mutedInk, modifier = Modifier.size(16.dp).scale(scaleX = -1f, scaleY = 1f))
        }
    }
}
