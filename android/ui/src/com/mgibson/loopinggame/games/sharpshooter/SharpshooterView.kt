package com.mgibson.loopinggame.games.sharpshooter

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CenterFocusStrong
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowLeft
import androidx.compose.material.icons.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlinx.coroutines.launch
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

@Composable
fun SharpshooterView(ctx: MiniGameContext) {
    val game = rememberModel {
        SharpshooterModel(SharpshooterGenerator.make(ctx.difficulty, ctx.makeRNG(), ctx.rules.bonuses))
    }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val measurer = rememberTextMeasurer()
    val playing = model.outcome == SharpshooterModel.Outcome.PLAYING

    GameLoop(running = playing) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.hits) { if (model.hits > 0) Sound.play(Sound.Effect.POP) }
    LaunchedEffect(model.bonusEarned) {
        if (model.bonusEarned && ctx.rules.bonuses) ctx.bonus(SharpshooterPuzzle.BONUS_SECONDS)
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (reported.value || outcome == SharpshooterModel.Outcome.PLAYING) return@LaunchedEffect
        reported.value = true
        if (ctx.rules.scored) ctx.score(model.quality)
        ctx.finish(if (outcome == SharpshooterModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold("Hit the targets") {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Status(model, Modifier.miniGamePlayArea())
                    TimeBar(model.remaining / model.puzzle.timeLimit)
                    Canvas(Modifier.fillMaxWidth().aspectRatio(1f).clipToBounds()) { drawRange(game.model, measurer) }
                }
            }
            Row(Modifier.fillMaxWidth().height(STICK), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                AimStick(STICK) { x, y -> game.update { setStick(x, y) } }
                PressButton("Fire", Modifier.weight(1f), icon = Icons.Filled.CenterFocusStrong, tint = Theme.accent,
                    isEnabled = playing, fillsHeight = true) { game.update { fire() } }
            }
        }
    }
}

private val STICK = 140.dp

/** One pip per target (filled once hit), and the shots left as rounds of ammunition. */
@Composable
private fun Status(model: SharpshooterModel, modifier: Modifier) {
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            for (index in 0 until model.puzzle.count) {
                Box(Modifier.size(10.dp).background(if (index < model.hits) Theme.success else Theme.surfaceStrong, CircleShape))
            }
        }
        Spacer(Modifier.weight(1f))
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            for (index in 0 until model.puzzle.shots) {
                Box(Modifier.width(5.dp).height(14.dp)
                    .background(if (index < model.shotsLeft) Theme.ink else Theme.surfaceStrong, RoundedCornerShape(50)))
            }
        }
    }
}

@Composable
private fun TimeBar(fraction: Double) {
    Box(Modifier.fillMaxWidth().height(4.dp).background(Theme.surfaceStrong, RoundedCornerShape(50))) {
        Box(Modifier.fillMaxWidth(fraction.toFloat().coerceIn(0f, 1f)).height(4.dp).background(Theme.mutedInk, RoundedCornerShape(50)))
    }
}

private fun DrawScope.drawRange(model: SharpshooterModel, measurer: TextMeasurer) {
    val s = size.width
    fun point(p: com.mgibson.loopinggame.core.Vec2) = Offset(p.x.toFloat() * s, p.y.toFloat() * s)
    val line = max(1.5f * density, s * 0.006f)
    val r = model.puzzle.radius.toFloat() * s

    drawRoundRect(Theme.surfaceStrong, cornerRadius = CornerRadius(14.dp.toPx()))

    // Targets: a bullseye, ink rings on the range.
    for (target in model.targets) {
        val c = point(target.position)
        drawCircle(Theme.success, r, c)
        drawCircle(Theme.surfaceStrong, r * 0.66f, c)
        drawCircle(Theme.success, r * 0.36f, c)
    }

    // The bonus target: small, in the bonus colour, with its seconds on it.
    model.bonusPosition?.let { p ->
        val c = point(p)
        drawCircle(Theme.warning, SharpshooterPuzzle.BONUS_RADIUS.toFloat() * s, c)
        val label = measurer.measure("+${SharpshooterPuzzle.BONUS_SECONDS.toInt()}",
            TextStyle(color = Theme.background, fontSize = 13.sp, fontWeight = AppFont.heavy))
        drawText(label, topLeft = Offset(c.x - label.size.width / 2f, c.y - label.size.height / 2f))
    }

    // Shots: a ring that grows and fades where a target was hit, a dot where a shot missed.
    for (mark in model.marks) {
        val progress = min(max(mark.age / SharpshooterModel.MARK_DURATION, 0.0), 1.0)
        val alpha = (1 - progress).toFloat()
        val c = point(mark.position)
        val size = mark.size.toFloat() * s
        when (mark.kind) {
            SharpshooterModel.MarkKind.MISS -> drawCircle(Theme.failure.copy(alpha = alpha), size, c)
            SharpshooterModel.MarkKind.HIT, SharpshooterModel.MarkKind.BONUS -> {
                val color = if (mark.kind == SharpshooterModel.MarkKind.BONUS) Theme.warning else Theme.ink
                drawCircle(color.copy(alpha = alpha), size * (1 + 0.6f * progress.toFloat()), c, style = Stroke(line))
            }
        }
    }

    // The crosshair: a ring with four ticks, in the colour of what you control.
    val c = point(model.crosshair)
    val color = if (model.outcome == SharpshooterModel.Outcome.LOST) Theme.failure else Theme.accent
    val ring = s * 0.04f
    drawCircle(color, ring, c, style = Stroke(line * 1.6f))
    for ((dx, dy) in listOf(1f to 0f, -1f to 0f, 0f to 1f, 0f to -1f)) {
        drawLine(color, Offset(c.x + dx * ring * 0.45f, c.y + dy * ring * 0.45f),
            Offset(c.x + dx * ring * 1.6f, c.y + dy * ring * 1.6f), line * 1.6f)
    }
}

/**
 * A round stick that aims up, down, left and right. Drag anywhere on it to set the stick (−1...1 on
 * each axis, y down); it springs back to the middle when let go.
 */
@Composable
private fun AimStick(diameter: Dp, onChange: (Double, Double) -> Unit) {
    val knob = diameter * 0.42f
    val travel = (diameter - knob) / 2
    val travelPx = with(LocalDensity.current) { travel.toPx() }
    val change by rememberUpdatedState(onChange)
    val scope = rememberCoroutineScope()
    val knobX = remember { Animatable(0f) }
    val knobY = remember { Animatable(0f) }
    Box(
        Modifier
            .size(diameter)
            .background(Theme.surface, CircleShape)
            .border(2.dp, Theme.surfaceStrong, CircleShape)
            .pointerInput(travelPx) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    down.consume()
                    scope.launch { knobX.stop(); knobY.stop() }
                    val start = down.position
                    while (true) {
                        val event = awaitPointerEvent()
                        val pointer = event.changes.firstOrNull { it.id == down.id } ?: break
                        pointer.consume()
                        if (!pointer.pressed) break
                        var x = (pointer.position.x - start.x) / travelPx
                        var y = (pointer.position.y - start.y) / travelPx
                        val length = hypot(x, y)
                        if (length > 1) { x /= length; y /= length }
                        scope.launch { knobX.snapTo(x); knobY.snapTo(y) }
                        change(x.toDouble(), y.toDouble())
                    }
                    change(0.0, 0.0)
                    scope.launch { knobX.animateTo(0f, spring(stiffness = 600f)) }
                    scope.launch { knobY.animateTo(0f, spring(stiffness = 600f)) }
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        val muted = Theme.mutedInk
        Icon(Icons.Filled.KeyboardArrowUp, null, tint = muted, modifier = Modifier.align(Alignment.TopCenter).offset(y = 4.dp))
        Icon(Icons.Filled.KeyboardArrowDown, null, tint = muted, modifier = Modifier.align(Alignment.BottomCenter).offset(y = (-4).dp))
        Icon(Icons.Filled.KeyboardArrowLeft, null, tint = muted, modifier = Modifier.align(Alignment.CenterStart).offset(x = 4.dp))
        Icon(Icons.Filled.KeyboardArrowRight, null, tint = muted, modifier = Modifier.align(Alignment.CenterEnd).offset(x = (-4).dp))
        Box(
            Modifier
                .offset { IntOffset((knobX.value * travelPx).roundToInt(), (knobY.value * travelPx).roundToInt()) }
                .size(knob)
                .background(Theme.accent, CircleShape),
        )
    }
}
