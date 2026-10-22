package com.mgibson.loopinggame.games.islandgolf

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.ArrowForward
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material.icons.filled.SportsGolf
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Vec2
import com.mgibson.loopinggame.core.roundToIntAway
import com.mgibson.loopinggame.games.islandgolf.IslandGolfModel.Outcome
import com.mgibson.loopinggame.games.islandgolf.IslandGolfModel.Phase
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.SystemColors
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

@Composable
fun IslandGolfView(ctx: MiniGameContext) {
    val game = rememberModel { IslandGolfModel(IslandGolfGenerator.make(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val textMeasurer = rememberTextMeasurer()
    /** The bullseye and hole-in-one bonuses are offered. */
    val bonuses = ctx.rules.bonuses

    GameLoop(running = model.outcome == Outcome.PLAYING) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.phase) {
        if (model.phase != Phase.DONE) return@LaunchedEffect
        if (model.shot?.landsOnGreen != true) Haptics.thud()
        // The ball has stopped: a hole in one or the bullseye earns its bonus now.
        val bonus = model.bonusSeconds
        if (bonuses && bonus != null) ctx.bonus(bonus)
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (ctx.rules.scored) ctx.score(if (outcome == Outcome.WON) model.quality else 0.0)
        ctx.finish(if (outcome == Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold("Hit the green") {
        Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Info(model.puzzle)
            Canvas(Modifier.fillMaxWidth().weight(1f)) { drawHole(game.model, bonuses, textMeasurer) }
            Canvas(Modifier.fillMaxWidth().height(40.dp)) { drawMeter(game.model) }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                PressButton("", Modifier.width(72.dp), icon = Icons.Filled.ArrowBack, tint = Theme.mutedInk,
                    isEnabled = model.canAim) { game.update { nudgeAim(-1.0) } }
                PressButton(model.swingLabel, Modifier.weight(1f), icon = Icons.Filled.SportsGolf, isEnabled = model.canSwing) {
                    game.update { tapSwing() }
                }
                PressButton("", Modifier.width(72.dp), icon = Icons.Filled.ArrowForward, tint = Theme.mutedInk,
                    isEnabled = model.canAim) { game.update { nudgeAim(1.0) } }
            }
        }
    }
}

@Composable
private fun Info(puzzle: IslandGolfPuzzle) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text("${puzzle.club.name} · ${puzzle.pinDistance.roundToIntAway()} yd", style = AppFont.headline, color = Theme.ink)
        Spacer(Modifier.weight(1f))
        if (puzzle.windSpeed > 0) {
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    Icons.Filled.Navigation, null, tint = Theme.accent,
                    modifier = Modifier.size(18.dp).rotate(puzzle.windDirection.toFloat()),
                )
                Text("${puzzle.windSpeed.toInt()} mph", style = AppFont.headline, color = Theme.accent)
            }
        } else {
            Text("Calm", style = AppFont.headline, color = Theme.mutedInk)
        }
    }
}

// Drawing

private val water get() = SystemColors.cyan.copy(alpha = 0.35f)
/** Brighter in dark mode so the bank reads against the dark water as well as it does in light. */
private val sand get() = Theme.dynamic(Color(0xFFFFCC00).copy(alpha = 0.35f), Color(0xFFFFD60A).copy(alpha = 0.6f))
private val rough get() = Theme.success.copy(alpha = 0.5f)

/** Ripple marks, as fractions of the canvas, fixed so they don't shift between rounds. */
private val ripplePositions = listOf(
    0.12f to 0.10f, 0.78f to 0.07f, 0.30f to 0.24f, 0.88f to 0.30f, 0.08f to 0.42f, 0.62f to 0.47f,
    0.86f to 0.60f, 0.20f to 0.64f, 0.48f to 0.74f, 0.90f to 0.84f, 0.10f to 0.88f, 0.70f to 0.93f,
)

private fun DrawScope.drawHole(model: IslandGolfModel, bonuses: Boolean, textMeasurer: TextMeasurer) {
    val puzzle = model.puzzle
    val pt = density
    // Frame the hole: a little behind the tee up to a little past the back of the green.
    val bottom = -12.0
    val top = puzzle.greenCenter.y + puzzle.greenRadius * 1.25 + 8
    val scale = size.height / (top - bottom).toFloat()
    val centerX = puzzle.greenCenter.x / 2
    fun point(p: Vec2) = Offset(size.width / 2 + (p.x - centerX).toFloat() * scale, size.height - (p.y - bottom).toFloat() * scale)
    val line = 1.5f * pt

    // Play area, filled with water, with a few flat ripples scattered across it.
    val field = Path().apply {
        addRoundRect(RoundRect(Rect(Offset.Zero, size), CornerRadius(Theme.cornerRadius.toPx())))
    }
    clipPath(field) {
        drawRect(Theme.surface)
        drawRect(water)
        val ripples = Path()
        for ((fx, fy) in ripplePositions) {
            val c = Offset(fx * size.width, fy * size.height)
            ripples.moveTo(c.x - 9 * pt, c.y)
            ripples.quadraticBezierTo(c.x - 4.5f * pt, c.y - 4 * pt, c.x, c.y)
            ripples.quadraticBezierTo(c.x + 4.5f * pt, c.y - 4 * pt, c.x + 9 * pt, c.y)
        }
        drawPath(ripples, Color.White.copy(alpha = 0.5f), style = Stroke(line, cap = StrokeCap.Round))

        // Tee: a small grassy island with the tee box on it.
        val tee = point(Vec2.zero)
        val islandTopLeft = Offset(tee.x - 11 * scale, tee.y - 6 * scale)
        val islandSize = Size(22 * scale, 12 * scale)
        drawOval(sand, islandTopLeft, islandSize)
        val inset = 1.2f * scale
        drawOval(rough, islandTopLeft + Offset(inset, inset), Size(islandSize.width - inset * 2, islandSize.height - inset * 2))
        drawRoundRect(
            Theme.success, Offset(tee.x - 4 * scale, tee.y - 2.5f * scale), Size(8 * scale, 5 * scale),
            CornerRadius(1.5f * scale),
        )

        // The island green: exactly the outline the model lands on.
        val green = Path()
        val samples = 72
        for (i in 0 until samples) {
            val angle = i.toDouble() / samples * 2 * PI
            val r = puzzle.greenRadius(angle)
            val p = point(Vec2(puzzle.greenCenter.x + cos(angle) * r, puzzle.greenCenter.y + sin(angle) * r))
            if (i == 0) green.moveTo(p.x, p.y) else green.lineTo(p.x, p.y)
        }
        green.close()
        // A sandy bank just outside the green's edge, so it reads as an island.
        drawPath(green, sand, style = Stroke(5 * pt))
        drawPath(green, Theme.success)

        // The bonus bullseye around the pin, under the flag: bonus-colour rings split and edged with
        // white, so the orange never sits straight on the green.
        if (bonuses) {
            val bullseye = point(puzzle.pin)
            val ringRadius = puzzle.bullseyeRadius.toFloat() * scale
            drawCircle(Color.White, ringRadius + 1.5f * pt, bullseye)
            drawCircle(Theme.warning, ringRadius, bullseye)
            drawCircle(Color.White, ringRadius * 0.64f, bullseye)
            drawCircle(Theme.warning, ringRadius * 0.3f, bullseye)
        }

        // Pin: the cup and a flag.
        val cup = point(puzzle.pin)
        val poleTop = Offset(cup.x, cup.y - 22 * pt)
        drawCircle(Theme.ink, 2.5f * pt, cup)
        drawLine(Theme.ink, cup, poleTop, strokeWidth = line)
        val flag = Path().apply {
            moveTo(poleTop.x, poleTop.y)
            lineTo(cup.x + 11 * pt, cup.y - 18 * pt)
            lineTo(cup.x, cup.y - 14 * pt)
            close()
        }
        drawPath(flag, Theme.ink)

        // Aim line out to the pin's distance while lining up.
        if (model.phase == Phase.AIMING || model.phase == Phase.BACKSWING || model.phase == Phase.DOWNSWING) {
            val a = model.aim * PI / 180
            val reach = puzzle.pinDistance
            val end = point(Vec2(sin(a) * reach, cos(a) * reach))
            drawLine(
                Theme.mutedInk, tee, end, strokeWidth = line,
                pathEffect = PathEffect.dashPathEffect(floatArrayOf(5 * pt, 6 * pt)),
            )
            drawCircle(Theme.mutedInk, 7 * pt, end, style = Stroke(line))
        }

        // Ball: lifted by its height and a little larger the higher it flies, with a flat mark under it
        // so the flight reads. A splash is one ring spreading on the water.
        val (position, height) = model.ball
        val ground = point(position)
        val shot = model.shot
        val splashed = model.phase == Phase.DONE && shot?.restsOnGreen != true
        val holed = model.phase == Phase.DONE && shot?.holed == true
        if (holed) {
            // In the cup: nothing left to draw.
        } else if (splashed) {
            val progress = min(model.phaseTime / IslandGolfModel.RESULT_PAUSE, 1.0).toFloat()
            val r = (6 + 14 * progress) * pt
            drawOval(
                Color.White.copy(alpha = 1 - progress), Offset(ground.x - r, ground.y - r * 0.6f), Size(r * 2, r * 1.2f),
                style = Stroke(line * 1.5f),
            )
        } else {
            val lift = height.toFloat() * scale * 0.7f
            if (lift > 1 * pt) {
                val muted = Theme.mutedInk
                drawOval(muted.copy(alpha = muted.alpha * 0.35f), Offset(ground.x - 4 * pt, ground.y - 2.5f * pt), Size(8 * pt, 5 * pt))
            }
            val ballRadius = (4 + 2.5 * (height / 26)).toFloat() * pt
            drawCircle(Theme.accent, ballRadius, Offset(ground.x, ground.y - lift))
        }

        if (model.phase == Phase.DONE && shot != null) {
            val word = when {
                shot.holed -> "Hole in one!"
                bonuses && shot.bullseye -> "Bullseye!"
                shot.restsOnGreen -> "On the green!"
                shot.whiff -> "Mishit"
                shot.landsOnGreen -> "Rolled off"
                else -> "Splash!"
            }
            val color = if (shot.restsOnGreen) Theme.success else Theme.failure
            val layout = textMeasurer.measure(word, TextStyle(fontSize = 28.sp, fontWeight = AppFont.heavy, color = color))
            drawText(
                layout,
                topLeft = Offset(size.width / 2 - layout.size.width / 2f, size.height * 0.62f - layout.size.height / 2f),
            )
        }
    }
}

/**
 * retro-golf's power meter, flattened: the marker slides along a track, the line is the sweet spot and
 * the flag marks the power that reaches the pin in calm air.
 */
private fun DrawScope.drawMeter(model: IslandGolfModel) {
    val pt = density
    val trackHeight = 16 * pt
    val trackTop = 10 * pt
    val trackBottom = trackTop + trackHeight
    fun x(fraction: Double) = fraction.toFloat() * size.width

    drawRoundRect(Theme.surfaceStrong, Offset(0f, trackTop), Size(size.width, trackHeight), CornerRadius(5 * pt))

    // Power built so far (or locked).
    val sweet = IslandGolfModel.SWEET_SPOT
    val left: Double? = when (model.phase) {
        Phase.BACKSWING -> min(model.marker, sweet)
        Phase.DOWNSWING, Phase.FLYING, Phase.ROLLING, Phase.DONE -> model.backswingMark
        Phase.AIMING -> null
    }
    if (left != null && left < sweet) {
        drawRect(Theme.accent.copy(alpha = 0.35f), Offset(x(left), trackTop), Size(x(sweet) - x(left), trackHeight))
    }

    // Pin flag, drawn like the one on the green.
    val pinX = x(model.pinMarker)
    drawLine(Theme.ink, Offset(pinX, trackBottom), Offset(pinX, 0f), strokeWidth = 1.5f * pt)
    val flag = Path().apply {
        moveTo(pinX, 0f)
        lineTo(pinX + 9 * pt, 3.5f * pt)
        lineTo(pinX, 7 * pt)
        close()
    }
    drawPath(flag, Theme.ink)

    // Sweet spot.
    drawRect(Theme.success, Offset(x(sweet) - 1 * pt, trackTop - 3 * pt), Size(2 * pt, trackHeight + 6 * pt))

    // Locked power.
    model.backswingMark?.let { mark ->
        drawRect(Theme.warning, Offset(x(mark) - 1.5f * pt, trackTop), Size(3 * pt, trackHeight))
    }

    // Marker.
    val mx = x(model.marker)
    val marker = Path().apply {
        moveTo(mx, trackBottom + 1 * pt)
        lineTo(mx + 7 * pt, trackBottom + 12 * pt)
        lineTo(mx - 7 * pt, trackBottom + 12 * pt)
        close()
    }
    drawPath(marker, Theme.accent)
}
