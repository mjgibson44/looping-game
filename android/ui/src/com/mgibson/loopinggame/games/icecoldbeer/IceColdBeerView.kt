package com.mgibson.loopinggame.games.icecoldbeer

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Vec2
import com.mgibson.loopinggame.games.icecoldbeer.IceColdBeerModel.Outcome
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.VerticalJoystick
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.max
import kotlin.math.min

/** Height of the fire's flame tips above its solid band, in board units. */
private const val FLAME_HEIGHT = 0.04
/** Flame tips across the board. */
private const val FLAME_COUNT = 10

@Composable
fun IceColdBeerView(ctx: MiniGameContext) {
    val game = rememberModel {
        val puzzle = IceColdBeerGenerator.make(ctx.difficulty, ctx.makeRNG(), withBonus = ctx.rules.bonuses)
        IceColdBeerModel(puzzle, ctx.rules, ctx.tier)
    }
    var leftStick by remember { mutableDoubleStateOf(0.0) }
    var rightStick by remember { mutableDoubleStateOf(0.0) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val textMeasurer = rememberTextMeasurer()
    val showsBonus = ctx.rules.bonuses

    GameLoop(running = model.outcome == Outcome.PLAYING) { dt -> game.update { step(dt, leftStick, rightStick) } }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        ctx.finish(if (outcome == Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }
    LaunchedEffect(model.bonusCollected) {
        if (model.bonusCollected && ctx.rules.bonuses) ctx.bonus(IceColdBeerPuzzle.BONUS_SECONDS)
    }

    MiniGameScaffold("Sink the lit hole") {
        Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            BoxWithConstraints(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                val aspect = (IceColdBeerPuzzle.WIDTH / IceColdBeerPuzzle.HEIGHT).toFloat()
                val width = max(1f, min(maxWidth.value, maxHeight.value * aspect)).dp
                Canvas(
                    Modifier
                        .size(width, width / aspect)
                        .miniGamePlayArea()
                        .clip(RoundedCornerShape(Theme.cornerRadius))
                        .background(Theme.surface),
                ) { drawBoard(game.model, showsBonus, textMeasurer) }
            }
            Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                VerticalJoystick(leftStick, { leftStick = it }, height = 140.dp, width = 56.dp)
                Spacer(Modifier.weight(1f))
                VerticalJoystick(rightStick, { rightStick = it }, height = 140.dp, width = 56.dp)
            }
        }
    }
}

// Drawing

private fun DrawScope.drawBoard(model: IceColdBeerModel, showsBonus: Boolean, textMeasurer: TextMeasurer) {
    val sx = size.width / IceColdBeerPuzzle.WIDTH.toFloat()
    val height = size.height
    fun point(x: Double, y: Double) = Offset(x.toFloat() * sx, height - y.toFloat() * sx)
    fun disc(x: Double, y: Double, r: Double, color: Color) = drawCircle(color, r.toFloat() * sx, point(x, y))
    val line = max(1.5f * density, sx * 0.006f)

    // Holes to avoid.
    val holeR = IceColdBeerPuzzle.HOLE_RADIUS
    for (hole in model.puzzle.holes) disc(hole.x, hole.y, holeR, Theme.ink)

    // The bonus hole, until it's been collected (never offered without bonuses).
    val bonus = model.puzzle.bonus
    if (showsBonus && bonus != null && !model.bonusCollected) {
        disc(bonus.x, bonus.y, holeR, Theme.warning)
        val fontPx = holeR.toFloat() * sx * 0.95f
        val layout = textMeasurer.measure(
            "+${IceColdBeerPuzzle.BONUS_SECONDS.toInt()}",
            TextStyle(fontSize = fontPx.toSp(), fontWeight = AppFont.heavy, color = Color.Black),
        )
        val c = point(bonus.x, bonus.y)
        drawText(layout, topLeft = Offset(c.x - layout.size.width / 2f, c.y - layout.size.height / 2f))
    }

    // The lit hole: a filled target with one concentric ring.
    val target = model.puzzle.target
    val success = Theme.success
    drawCircle(success.copy(alpha = 0.6f), (holeR * 1.45).toFloat() * sx, point(target.x, target.y), style = Stroke(line))
    disc(target.x, target.y, holeR, success)

    // Fire rising from the bottom: a flat band with a row of flame tips reaching `fireY`.
    if (model.hasFire) {
        val bottom = -0.2
        drawPath(flames(model.fireY, FLAME_HEIGHT, 0.0, bottom, ::point), Theme.failure)
        drawPath(flames(model.fireY - FLAME_HEIGHT * 1.8, FLAME_HEIGHT * 0.8, 0.5, bottom, ::point), Theme.warning)
    }

    // The bar, end to end.
    drawLine(
        Theme.mutedInk, point(0.0, model.leftY), point(IceColdBeerPuzzle.WIDTH, model.rightY),
        strokeWidth = 5.dp.toPx(), cap = StrokeCap.Round,
    )

    // Ball (sinks into the hole it fell into).
    var ballPoint: Vec2 = model.ball
    var ballScale = 1.0
    var ballColor = Theme.accent
    if (model.outcome == Outcome.WON) {
        ballPoint = target
        ballScale = 0.7
    } else if (model.outcome == Outcome.LOST) {
        ballColor = Theme.failure
        model.sunkHole?.let {
            ballPoint = it
            ballScale = 0.7
        }
    }
    disc(ballPoint.x, ballPoint.y, IceColdBeerPuzzle.BALL_RADIUS * ballScale, ballColor)
}

/**
 * A flat band from `bottom` (below the view) up to a zigzag of `FLAME_COUNT` triangular tips, whose
 * points reach `tipY`. `offset` shifts the tips sideways by a fraction of a tip.
 */
private fun flames(tipY: Double, height: Double, offset: Double, bottom: Double, point: (Double, Double) -> Offset): Path {
    val path = Path()
    val base = tipY - height
    val tip = IceColdBeerPuzzle.WIDTH / FLAME_COUNT
    val shift = offset * tip
    fun moveTo(p: Offset) = path.moveTo(p.x, p.y)
    fun lineTo(p: Offset) = path.lineTo(p.x, p.y)
    moveTo(point(-tip, min(bottom, base)))
    lineTo(point(-tip, base))
    for (i in -1..FLAME_COUNT) {
        val x = i * tip + shift
        lineTo(point(x + tip / 2, tipY))
        lineTo(point(x + tip, base))
    }
    lineTo(point(IceColdBeerPuzzle.WIDTH + tip * 2, min(bottom, base)))
    path.close()
    return path
}
