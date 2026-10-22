package com.mgibson.loopinggame.games.targetpractice

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.GpsFixed
import androidx.compose.material.icons.filled.NorthEast
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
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
import com.mgibson.loopinggame.core.Vec2
import com.mgibson.loopinggame.games.targetpractice.TargetPracticeModel.Outcome
import com.mgibson.loopinggame.games.targetpractice.TargetPracticeModel.Phase
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

@Composable
fun TargetPracticeView(ctx: MiniGameContext) {
    val game = rememberModel {
        TargetPracticeModel(TargetPracticeGenerator.generate(ctx.difficulty, ctx.makeRNG(), ctx.rules.bonuses))
    }
    val reported = remember { mutableStateOf(false) }
    val model = game.model

    GameLoop(running = model.outcome == Outcome.PLAYING) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.shots.size) {
        val shot = model.shots.lastOrNull() ?: return@LaunchedEffect
        if (shot.hit) Haptics.success() else Haptics.thud()
        if (model.bonusEarned && ctx.rules.bonuses) ctx.bonus(TargetPracticeTuning.BULLSEYE_BONUS)
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (ctx.rules.scored) ctx.score(if (outcome == Outcome.WON) model.quality else 0.0)
        ctx.finish(if (outcome == Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    val canTap = model.outcome == Outcome.PLAYING && (model.phase == Phase.AIMING || model.phase == Phase.POWERING)
    val title = when (model.phase) {
        Phase.AIMING -> "Aim"
        Phase.POWERING -> "Power"
        Phase.FLYING, Phase.SETTLING -> "…"
    }
    val icon = when (model.phase) {
        Phase.AIMING -> Icons.Filled.GpsFixed
        Phase.POWERING -> Icons.Filled.Bolt
        Phase.FLYING, Phase.SETTLING -> null
    }
    val scored = ctx.rules.scored

    MiniGameScaffold("Hit the target") {
        Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            // The field takes what it needs first; the button fills the rest.
            Canvas(
                Modifier
                    .fillMaxWidth()
                    .aspectRatio((TargetPracticeTuning.FIELD_WIDTH / TargetPracticeTuning.FIELD_HEIGHT).toFloat())
                    .clip(RoundedCornerShape(Theme.cornerRadius))
                    .background(Theme.surface),
            ) { drawField(game.model, scored) }
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                ShotsRemaining(model.puzzle.shots, model.shotsRemaining)
                PowerMeter(model.displayPower, model.phase == Phase.POWERING, Modifier.weight(1f))
            }
            PressButton(title, Modifier.weight(1f), icon = icon, isEnabled = canTap, fillsHeight = true) {
                game.update { tap() }
            }
        }
    }
}

@Composable
private fun ShotsRemaining(total: Int, remaining: Int) {
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        for (index in 0 until total) {
            Icon(
                Icons.Filled.NorthEast, null,
                tint = if (index < remaining) Theme.ink else Theme.mutedInk.copy(alpha = Theme.mutedInk.alpha * 0.3f),
                modifier = Modifier.size(20.dp),
            )
        }
    }
}

@Composable
private fun PowerMeter(power: Double, active: Boolean, modifier: Modifier) {
    BoxWithConstraints(modifier.height(14.dp).alpha(if (active) 1f else 0.5f).background(Theme.surfaceStrong, CircleShape)) {
        Box(Modifier.width(maxWidth * power.toFloat()).fillMaxHeight().background(Theme.accent, CircleShape))
    }
}

// Drawing

private fun DrawScope.drawField(model: TargetPracticeModel, scored: Boolean) {
    val tune = TargetPracticeTuning
    val s = size.width / tune.FIELD_WIDTH.toFloat()
    val line = max(1.5f * density, s * 0.04f)
    val height = size.height
    fun screen(p: Vec2) = Offset((p.x * s).toFloat(), height - (p.y * s).toFloat())
    fun screen(x: Double, y: Double) = screen(Vec2(x, y))

    // Ground.
    val groundDepth = 0.16f * s
    drawRect(Theme.surfaceStrong, Offset(0f, height - groundDepth), Size(size.width, groundDepth))

    // Target on a post: a tall board with the bullseye strip across its middle.
    val puzzle = model.puzzle
    val muted = Theme.mutedInk
    drawLine(muted.copy(alpha = muted.alpha * 0.5f), screen(puzzle.targetX, 0.0), screen(puzzle.targetX, model.targetY), strokeWidth = line * 1.5f)
    val center = screen(puzzle.targetX, model.targetY)
    val halfWidth = tune.TARGET_HALF_WIDTH.toFloat() * s
    val boardHalfHeight = puzzle.targetHalfHeight.toFloat() * s
    val boardLeft = center.x - halfWidth
    drawRoundRect(
        Theme.success, Offset(boardLeft, center.y - boardHalfHeight), Size(halfWidth * 2, boardHalfHeight * 2),
        CornerRadius(halfWidth * 0.6f),
    )
    if (puzzle.bullseye) {
        val stripHalf = puzzle.stripHalfHeight.toFloat() * s
        drawRect(Theme.warning, Offset(boardLeft, center.y - stripHalf), Size(halfWidth * 2, stripHalf * 2))
    } else if (scored) {
        // Scored: a hairline across the middle, the centre that full accuracy aims for.
        drawLine(Theme.surface, Offset(boardLeft, center.y), Offset(boardLeft + halfWidth * 2, center.y), strokeWidth = line)
    }

    // Floating barrier.
    puzzle.barrier?.let { barrier ->
        val topLeft = screen(barrier.x, barrier.top)
        val width = barrier.width.toFloat() * s
        drawRoundRect(
            Theme.ink, topLeft, Size(width, (barrier.top - barrier.bottom).toFloat() * s),
            CornerRadius(min(0.08f * s, width / 2)),
        )
    }

    // The shot that just landed: only its arrow, and only until the next aim starts. A miss shows red.
    if (model.phase == Phase.SETTLING) {
        model.shots.lastOrNull()?.let { shot ->
            drawFlightArrow(shot.trace, ::screen, s, if (shot.hit) Theme.accent else Theme.failure)
        }
    }

    // Arrow in flight, with its path.
    model.current?.let { shot ->
        drawTrace(shot.trace, ::screen, line)
        drawFlightArrow(shot.trace, ::screen, s, Theme.accent)
    }

    // Aim line, then the bow with an arrow nocked.
    val bow = screen(tune.BOW_X, tune.BOW_Y)
    val angle = model.displayAngle * PI / 180
    val readying = model.phase == Phase.AIMING || model.phase == Phase.POWERING
    if (readying) {
        val length = (if (model.phase == Phase.POWERING) 1.2 + 1.2 * model.displayPower else 1.8).toFloat() * s
        drawLine(
            muted.copy(alpha = muted.alpha * 0.6f), bow,
            Offset(bow.x + cos(angle).toFloat() * length, bow.y - sin(angle).toFloat() * length),
            strokeWidth = line, cap = StrokeCap.Round,
            pathEffect = PathEffect.dashPathEffect(floatArrayOf(s * 0.15f, s * 0.15f)),
        )
    }
    drawBow(model, bow, angle, s, line, nocked = readying && model.shotsRemaining > 0)
}

/** The arrow's path so far, as a faint dashed guide. */
private fun DrawScope.drawTrace(trace: List<Vec2>, screen: (Vec2) -> Offset, line: Float) {
    if (trace.size < 2) return
    val path = Path()
    val first = screen(trace[0])
    path.moveTo(first.x, first.y)
    for (i in 1 until trace.size) {
        val p = screen(trace[i])
        path.lineTo(p.x, p.y)
    }
    val muted = Theme.mutedInk
    val dash = 4.dp.toPx()
    drawPath(
        path, muted.copy(alpha = muted.alpha * 0.4f),
        style = Stroke(width = line, cap = StrokeCap.Round, pathEffect = PathEffect.dashPathEffect(floatArrayOf(dash, dash))),
    )
}

private fun DrawScope.drawFlightArrow(trace: List<Vec2>, screen: (Vec2) -> Offset, s: Float, color: Color) {
    val tip = trace.lastOrNull() ?: return
    val previous = if (trace.size > 1) trace[trace.size - 2] else Vec2(tip.x - 1, tip.y)
    val heading = atan2(tip.y - previous.y, tip.x - previous.x)
    val length = 0.8
    val tail = Vec2(tip.x - cos(heading) * length, tip.y - sin(heading) * length)
    drawArrow(screen(tip), screen(tail), s, color)
}

/** A straight shaft with a triangular head, in whatever frame the scope is in. */
private fun DrawScope.drawArrow(tip: Offset, tail: Offset, s: Float, color: Color) {
    val dx = tip.x - tail.x
    val dy = tip.y - tail.y
    val length = max(hypot(dx, dy), 0.001f)
    val d = Offset(dx / length, dy / length)
    val n = Offset(-d.y, d.x)
    val headLength = 0.2f * s
    val headHalf = 0.08f * s
    val base = Offset(tip.x - d.x * headLength, tip.y - d.y * headLength)

    drawLine(color, tail, base, strokeWidth = max(2f * density, 0.06f * s), cap = StrokeCap.Round)

    val head = Path().apply {
        moveTo(tip.x, tip.y)
        lineTo(base.x + n.x * headHalf, base.y + n.y * headHalf)
        lineTo(base.x - n.x * headHalf, base.y - n.y * headHalf)
        close()
    }
    drawPath(head, color)
}

/**
 * A simple arc bow in its own frame (+x is the aim direction). The string is drawn back by the power
 * meter, with an arrow nocked while aiming.
 */
private fun DrawScope.drawBow(model: TargetPracticeModel, bow: Offset, angle: Double, s: Float, line: Float, nocked: Boolean) {
    translate(bow.x, bow.y) {
        rotateRad(-angle.toFloat(), pivot = Offset.Zero) {
            val radius = 0.55f * s
            val spread = PI / 2.4
            val topTip = Offset(radius * cos(spread).toFloat(), -radius * sin(spread).toFloat())
            val bottomTip = Offset(topTip.x, -topTip.y)
            val pull = if (model.phase == Phase.POWERING) model.displayPower.toFloat() else 0f
            val nock = Offset(topTip.x - 0.38f * s * pull, 0f)

            val string = Path().apply {
                moveTo(topTip.x, topTip.y)
                lineTo(nock.x, nock.y)
                lineTo(bottomTip.x, bottomTip.y)
            }
            val muted = Theme.mutedInk
            drawPath(string, muted.copy(alpha = muted.alpha * 0.6f), style = Stroke(width = line))

            if (nocked) drawArrow(Offset(nock.x + 0.8f * s, 0f), nock, s, Theme.accent)

            val degrees = (spread * 180 / PI).toFloat()
            drawArc(
                Theme.accent, startAngle = -degrees, sweepAngle = degrees * 2, useCenter = false,
                topLeft = Offset(-radius, -radius), size = Size(radius * 2, radius * 2),
                style = Stroke(width = max(3f * density, 0.09f * s), cap = StrokeCap.Round),
            )
        }
    }
}
