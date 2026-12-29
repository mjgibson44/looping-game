package com.mgibson.loopinggame.games.baseball

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.SportsBaseball
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotateRad
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.EDGE_TO_EDGE_EXTRA
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MIN_HEIGHT
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGameEdgeToEdge
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

@Composable
fun BaseballView(ctx: MiniGameContext) {
    val game = rememberModel { BaseballModel(BaseballGenerator.make(ctx.difficulty, ctx.makeRNG()), ctx.rules.scored) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    /** The down-the-middle bonus cone is offered. */
    val bonuses = ctx.rules.bonuses
    val measurer = rememberTextMeasurer()

    GameLoop(running = model.outcome == BaseballModel.Outcome.PLAYING) { dt -> game.update { step(dt) } }
    val contact = model.contactTiming != null
    LaunchedEffect(contact) {
        if (!contact) return@LaunchedEffect
        Haptics.thud()
        if (bonuses && game.model.hitDownTheMiddle) ctx.bonus(BaseballModel.MIDDLE_BONUS)
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == BaseballModel.Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (ctx.rules.scored) ctx.score(if (outcome == BaseballModel.Outcome.WON) model.quality else 0.0)
        ctx.finish(if (outcome == BaseballModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold("Hit it fair") {
        BoxWithConstraints {
            val spacing = 14.dp
            // The field takes what it needs first; the button fills the rest.
            val fieldHeight = floor(min(
                ((maxWidth + EDGE_TO_EDGE_EXTRA) / ASPECT).value,
                (maxHeight - COUNT_HEIGHT - spacing * 2 - MIN_HEIGHT).value,
            )).dp
            Column(verticalArrangement = Arrangement.spacedBy(spacing), horizontalAlignment = Alignment.CenterHorizontally) {
                Count(model.scored, model.strikes, model.puzzle.strikesAllowed, model.results)
                // No card: the field runs out to the screen's sides.
                Canvas(
                    Modifier
                        .miniGameEdgeToEdge()
                        .size(fieldHeight * ASPECT, fieldHeight)
                        .clipToBounds(),
                ) { drawField(game.model, bonuses, measurer) }
                PressButton(
                    "Swing",
                    Modifier.weight(1f),
                    icon = Icons.Filled.SportsBaseball,
                    isEnabled = model.canSwing,
                    fillsHeight = true,
                ) { game.update { swing() } }
            }
        }
    }
}

private val COUNT_HEIGHT = 20.dp
/** Canvas width over height. */
private const val ASPECT = 0.75f

/** The strike count, or the pitches in a scored at-bat (one pip each, green for a fair hit, red otherwise). */
@Composable
private fun Count(scored: Boolean, strikes: Int, strikesAllowed: Int, results: List<BaseballModel.Result>) {
    val label = if (scored) "Pitches" else "Strikes"
    val pips = if (scored) BaseballModel.SCORED_PITCHES else strikesAllowed
    Row(Modifier.height(COUNT_HEIGHT), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = AppFont.subheadline, fontWeight = FontWeight.SemiBold, color = Theme.mutedInk)
        for (index in 0 until pips) {
            val color = if (scored) {
                when {
                    index >= results.size -> Theme.surfaceStrong
                    results[index] is BaseballModel.Result.Hit -> Theme.success
                    else -> Theme.failure
                }
            } else {
                if (index < strikes) Theme.failure else Theme.surfaceStrong
            }
            Box(Modifier.size(12.dp).background(color, CircleShape))
        }
    }
}

/**
 * Maps field units (x 0...1 across, y 0...1 from the pitcher to the plate) onto the canvas, zoomed out to
 * show the whole infield and the fence.
 */
private class BaseballFrame(val size: Size) {
    val scale: Float get() = size.height / (VISIBLE_BOTTOM - VISIBLE_TOP).toFloat()

    fun point(x: Double, y: Double) = Offset(size.width / 2 + (x - 0.5).toFloat() * scale, (y - VISIBLE_TOP).toFloat() * scale)

    companion object {
        const val VISIBLE_TOP = -0.46
        const val VISIBLE_BOTTOM = 1.14
        const val FENCE_RADIUS = 1.3
        const val BASE_DISTANCE = 0.5
    }
}

private fun DrawScope.drawField(model: BaseballModel, bonuses: Boolean, measurer: TextMeasurer) {
    val frame = BaseballFrame(size)
    val unit = frame.scale
    val home = frame.point(0.5, BaseballPuzzle.PLATE_Y)
    val hairline = max(1.5f * density, unit * 0.006f)
    val muted = Theme.mutedInk

    // Fair territory: a wedge between the foul lines out to the fence.
    val fence = (BaseballFrame.FENCE_RADIUS * unit).toFloat()
    val fair = Path().apply {
        moveTo(home.x, home.y)
        var degrees = -135.0
        while (degrees <= -45.0 + 1e-9) {
            val angle = degrees * PI / 180
            lineTo(home.x + cos(angle).toFloat() * fence, home.y + sin(angle).toFloat() * fence)
            degrees += 3
        }
        close()
    }
    drawPath(fair, Theme.surfaceStrong.copy(alpha = 0.6f))
    drawPath(fair, muted.copy(alpha = muted.alpha * 0.5f), style = Stroke(hairline))

    // Scored: a dashed guide straight up the middle, where perfect contact sends the ball and scores the most.
    if (model.scored) {
        drawLine(
            muted.copy(alpha = muted.alpha * 0.45f), home, Offset(home.x, home.y - fence), hairline,
            pathEffect = PathEffect.dashPathEffect(floatArrayOf(unit * 0.03f, unit * 0.03f)),
        )
    }

    // Down the middle: a faint bonus cone straight up centre field, with its "+N" by the fence.
    if (bonuses) {
        val cone = BaseballModel.MIDDLE_CONE_ANGLE
        val middle = Path().apply {
            // A slice of the fair wedge: its top follows the fence's arc.
            moveTo(home.x, home.y)
            var angle = -PI / 2 - cone
            while (angle < -PI / 2 + cone) {
                lineTo(home.x + cos(angle).toFloat() * fence, home.y + sin(angle).toFloat() * fence)
                angle += PI / 180
            }
            lineTo(home.x + cos(-PI / 2 + cone).toFloat() * fence, home.y + sin(-PI / 2 + cone).toFloat() * fence)
            close()
        }
        drawPath(middle, Theme.warning.copy(alpha = 0.18f))
        if (model.result == null) {
            centredText(measurer, "+${BaseballModel.MIDDLE_BONUS.toInt()}", Offset(home.x, home.y - fence * 0.88f), unit * 0.06f, Theme.warning)
        }
    }

    // Base paths and bases.
    val d = BaseballFrame.BASE_DISTANCE
    val plateY = BaseballPuzzle.PLATE_Y
    val bases = listOf(0.5 + d to plateY - d, 0.5 to plateY - 2 * d, 0.5 - d to plateY - d)
    val paths = Path().apply {
        moveTo(home.x, home.y)
        for ((x, y) in bases) frame.point(x, y).let { lineTo(it.x, it.y) }
        close()
    }
    drawPath(paths, muted.copy(alpha = muted.alpha * 0.35f), style = Stroke(hairline))
    val baseSize = unit * 0.045f
    for ((x, y) in bases) {
        val c = frame.point(x, y)
        translate(c.x, c.y) {
            rotateRad((PI / 4).toFloat(), pivot = Offset.Zero) {
                drawRect(muted.copy(alpha = muted.alpha * 0.6f), Offset(-baseSize / 2, -baseSize / 2), Size(baseSize, baseSize))
            }
        }
    }
    val p = unit * 0.03f
    val plate = Path().apply {
        moveTo(home.x - p, home.y - p * 0.6f)
        lineTo(home.x + p, home.y - p * 0.6f)
        lineTo(home.x + p, home.y + p * 0.2f)
        lineTo(home.x, home.y + p)
        lineTo(home.x - p, home.y + p * 0.2f)
        close()
    }
    drawPath(plate, muted.copy(alpha = muted.alpha * 0.6f))

    // Pitcher and catcher.
    val release = BaseballPuzzle.releasePoint
    drawCircle(muted, unit * 0.032f, frame.point(release.x, release.y - 0.035))
    drawCircle(muted.copy(alpha = muted.alpha * 0.5f), unit * 0.032f, frame.point(0.5, 0.97))

    // Batter, seen from above facing the plate: shoulders, a helmeted head and both arms out to the hands,
    // which hold the bat at the pivot.
    val pivot = BaseballModel.batPivot
    val body = frame.point(pivot.x - 0.095, pivot.y + 0.01)
    val shoulderSpan = unit * 0.075f
    for (side in listOf(-1f, 1f)) {
        drawOval(
            Theme.ink.copy(alpha = 0.6f),
            Offset(body.x - unit * 0.005f, body.y + side * unit * 0.06f - unit * 0.016f),
            Size(unit * 0.045f, unit * 0.032f),
        )
    }
    drawRoundRect(
        Theme.accent.copy(alpha = 0.55f),
        Offset(body.x - unit * 0.032f, body.y - shoulderSpan),
        Size(unit * 0.064f, shoulderSpan * 2),
        CornerRadius(unit * 0.032f),
    )
    val hands = frame.point(pivot.x, pivot.y)
    for (side in listOf(-1f, 1f)) {
        drawLine(Theme.accent, Offset(body.x + unit * 0.01f, body.y + side * shoulderSpan * 0.8f), hands, unit * 0.016f, StrokeCap.Round)
    }
    // Helmet, with its brim pointing at the pitcher.
    val headRadius = unit * 0.036f
    drawRoundRect(
        Theme.accent,
        Offset(body.x - unit * 0.012f, body.y - headRadius - unit * 0.022f),
        Size(unit * 0.024f, unit * 0.03f),
        CornerRadius(unit * 0.012f),
    )
    drawCircle(Theme.accent, headRadius, body)

    // Bat: a thin handle swelling to a rounded barrel.
    val angle = model.batAngle
    val along = Offset(cos(angle).toFloat(), sin(angle).toFloat())
    val across = Offset(-along.y, along.x)
    val length = (BaseballModel.BAT_LENGTH * unit).toFloat()
    fun batPoint(t: Float, halfWidth: Float) = Offset(
        hands.x + along.x * length * t + across.x * halfWidth * unit,
        hands.y + along.y * length * t + across.y * halfWidth * unit,
    )
    val profile = listOf(-0.04f to 0.007f, 0.0f to 0.005f, 0.45f to 0.006f, 0.75f to 0.011f, 0.95f to 0.013f)
    val bat = Path().apply {
        batPoint(profile[0].first, profile[0].second).let { moveTo(it.x, it.y) }
        for ((t, w) in profile.drop(1)) batPoint(t, w).let { lineTo(it.x, it.y) }
        for ((t, w) in profile.reversed()) batPoint(t, -w).let { lineTo(it.x, it.y) }
        close()
        val barrelEnd = batPoint(0.95f, 0f)
        val capRadius = 0.013f * unit
        addOval(Rect(barrelEnd.x - capRadius, barrelEnd.y - capRadius, barrelEnd.x + capRadius, barrelEnd.y + capRadius))
    }
    drawPath(bat, Theme.ink)

    // Ball: held by the pitcher during the windup, then pitched, then batted.
    val ballRadius = unit * 0.018f
    val ball = model.battedBall ?: model.pitchedBall
    if (ball != null) {
        drawCircle(Theme.ink, ballRadius, frame.point(ball.x, ball.y))
    } else if (model.isWindingUp) {
        drawCircle(Theme.ink, ballRadius, frame.point(release.x + 0.04, release.y - 0.02))
    }

    // Result word.
    val word: Pair<String, Color>? = when (model.result) {
        is BaseballModel.Result.Hit ->
            if (bonuses && model.hitDownTheMiddle) "Down the middle!" to Theme.success else "Hit!" to Theme.success
        is BaseballModel.Result.Foul -> "Foul" to Theme.failure
        BaseballModel.Result.Strike -> "Strike" to Theme.failure
        null -> null
    }
    if (word != null) centredText(measurer, word.first, frame.point(0.5, -0.3), unit * 0.09f, word.second)
}

/** Heavy text of `px` size centred on `at`. */
private fun DrawScope.centredText(measurer: TextMeasurer, text: String, at: Offset, px: Float, color: Color) {
    val layout = measurer.measure(text, TextStyle(fontSize = px.toSp(), fontWeight = AppFont.heavy, color = color))
    drawText(layout, topLeft = Offset(at.x - layout.size.width / 2f, at.y - layout.size.height / 2f))
}
