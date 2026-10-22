package com.mgibson.loopinggame.games.flutter

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.SportsScore
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.rotateRad
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MIN_HEIGHT
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlinx.coroutines.delay
import kotlin.math.atan2
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

@Composable
fun FlutterView(ctx: MiniGameContext) {
    val game = rememberModel {
        FlutterModel(FlutterGenerator.generate(ctx.difficulty, ctx.makeRNG(), bonuses = ctx.rules.bonuses))
    }
    val reported = remember { mutableStateOf(false) }
    val bonusReported = remember { mutableStateOf(false) }
    val model = game.model
    val measurer = rememberTextMeasurer()
    val scored = ctx.rules.scored

    GameLoop(running = model.outcome == FlutterModel.Outcome.PLAYING) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.passedGates) { if (model.passedGates > 0) Sound.play(Sound.Effect.TICK) }
    LaunchedEffect(model.bonusEarned) {
        if (!model.bonusEarned || bonusReported.value) return@LaunchedEffect
        bonusReported.value = true
        ctx.bonus(FlutterTuning.BONUS_SECONDS.toDouble())
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == FlutterModel.Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (outcome == FlutterModel.Outcome.LOST) Haptics.thud()
        delay(if (outcome == FlutterModel.Outcome.LOST) 450 else 150)
        if (ctx.rules.scored) ctx.score(game.model.quality)
        ctx.finish(if (outcome == FlutterModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    val boardFlap by rememberUpdatedState {
        if (game.model.outcome == FlutterModel.Outcome.PLAYING) {
            game.update { flap() }
            Haptics.tap()
        }
    }

    MiniGameScaffold("Fly through the gaps") {
        BoxWithConstraints {
            val spacing = 12.dp
            val aspect = (FlutterTuning.VIEW_WIDTH / (FlutterTuning.VIEW_HEIGHT + FlutterTuning.GROUND_DEPTH)).toFloat()
            // The board takes what it needs first; the button fills the rest.
            val boardHeight = floor(min(
                (maxWidth / aspect).value,
                (maxHeight - PIPS_HEIGHT - spacing * 2 - MIN_HEIGHT).value,
            )).dp
            Column(verticalArrangement = Arrangement.spacedBy(spacing)) {
                Column(
                    Modifier.miniGamePlayArea().fillMaxWidth(),
                    verticalArrangement = Arrangement.spacedBy(spacing),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    GatePips(model.puzzle.gates.size, model.passedGates, model.outcome)
                    Canvas(
                        Modifier
                            .size(boardHeight * aspect, boardHeight)
                            .clip(RoundedCornerShape(Theme.cornerRadius))
                            .background(Theme.surface)
                            // Tapping the board flaps too, on touch-down (one flap per touch).
                            .pointerInput(Unit) {
                                awaitEachGesture {
                                    awaitFirstDown(requireUnconsumed = false).consume()
                                    boardFlap()
                                    do {
                                        val event = awaitPointerEvent()
                                        event.changes.forEach { it.consume() }
                                    } while (event.changes.any { it.pressed })
                                }
                            },
                    ) { drawBoard(game.model, scored, measurer) }
                }
                PressButton(
                    "Flap",
                    Modifier.weight(1f),
                    icon = Icons.Filled.ArrowUpward,
                    isEnabled = model.outcome == FlutterModel.Outcome.PLAYING,
                    fillsHeight = true,
                ) { game.update { flap() } }
            }
        }
    }
}

private val PIPS_HEIGHT = 16.dp

/** One pip per gate: green once passed, red where the bird crashed. */
@Composable
private fun GatePips(count: Int, passed: Int, outcome: FlutterModel.Outcome) {
    Row(Modifier.height(PIPS_HEIGHT), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        for (index in 0 until count) {
            val color = when {
                index < passed -> Theme.success
                outcome == FlutterModel.Outcome.LOST && index == passed -> Theme.failure
                else -> Theme.surfaceStrong
            }
            Box(Modifier.size(16.dp, 8.dp).background(color, RoundedCornerShape(50)))
        }
        Icon(
            Icons.Filled.SportsScore, null,
            tint = if (outcome == FlutterModel.Outcome.WON) Theme.success else Theme.mutedInk,
            modifier = Modifier.size(16.dp),
        )
    }
}

private fun DrawScope.drawBoard(model: FlutterModel, scored: Boolean, measurer: TextMeasurer) {
    if (size.width <= 0 || size.height <= 0) return
    val t = FlutterTuning
    val s = size.width / t.VIEW_WIDTH.toFloat()
    val floorY = size.height - t.GROUND_DEPTH.toFloat() * s
    fun screen(x: Double, y: Double) = Offset(x.toFloat() * s, floorY - y.toFloat() * s)
    val scroll = model.scroll
    val time = model.time

    // Gates: a pipe from the ceiling and one from the floor around each gap.
    // Passed gates fade; the one that was hit turns red.
    for ((index, gate) in model.puzzle.gates.withIndex()) {
        val left = gate.minX - scroll
        if (left > t.VIEW_WIDTH) break
        if (left + t.PIPE_WIDTH < 0) continue
        val width = t.PIPE_WIDTH.toFloat() * s
        val topEdge = screen(left, gate.gapTop(time))
        val bottomEdge = screen(left, gate.gapBottom(time))
        val base = if (model.hitGate == index) Theme.failure else Theme.ink
        val color = base.copy(alpha = if (index < model.passedGates) 0.35f else 0.85f)
        val corner = CornerRadius(s * 0.1f)
        drawRoundRect(color, Offset(topEdge.x, -s), Size(width, topEdge.y + s), corner)
        drawRoundRect(color, Offset(bottomEdge.x, bottomEdge.y), Size(width, floorY - bottomEdge.y), corner)
        // Points duel: a dot at the centre of the gap to aim for.
        if (scored) {
            val muted = Theme.mutedInk
            drawCircle(
                muted.copy(alpha = muted.alpha * (if (index < model.passedGates) 0.25f else 0.6f)),
                t.AIM_DOT_RADIUS.toFloat() * s,
                screen(gate.x - scroll, gate.gapCenter(time)),
            )
        }
    }

    // Ground below the floor.
    drawRect(Theme.surfaceStrong, Offset(0f, floorY), Size(size.width, size.height - floorY))

    // The bonus diamond, tucked against a pipe's lip.
    val bonus = model.puzzle.bonusPosition(time)
    if (!model.bonusEarned && bonus != null && bonus.x - scroll < t.VIEW_WIDTH + 0.5) {
        val c = screen(bonus.x - scroll, bonus.y)
        val r = t.BONUS_RADIUS.toFloat() * s * 1.25f
        val diamond = Path().apply {
            moveTo(c.x, c.y - r)
            lineTo(c.x + r, c.y)
            lineTo(c.x, c.y + r)
            lineTo(c.x - r, c.y)
            close()
        }
        drawPath(diamond, Theme.warning)
        val layout = measurer.measure(
            "+${t.BONUS_SECONDS}",
            TextStyle(fontSize = (r * 0.8f).toSp(), fontWeight = AppFont.heavy, color = Color.White),
        )
        drawText(layout, topLeft = Offset(c.x - layout.size.width / 2f, c.y - layout.size.height / 2f))
    }

    drawBird(model, screen(t.BIRD_X, model.y), s)
}

/** The bird: a round body with a beak, tilted with its climb or dive. */
private fun DrawScope.drawBird(model: FlutterModel, c: Offset, s: Float) {
    val color = if (model.outcome == FlutterModel.Outcome.LOST) Theme.failure else Theme.accent
    val tilt = atan2(model.vy, model.puzzle.speed * 2)
    translate(c.x, c.y) {
        rotateRad((-min(max(tilt, -0.7), 0.5)).toFloat(), pivot = Offset.Zero) {
            val r = FlutterTuning.BIRD_RADIUS.toFloat() * s
            val beak = Path().apply {
                moveTo(r * 0.5f, -r * 0.5f)
                lineTo(r * 1.7f, 0f)
                lineTo(r * 0.5f, r * 0.5f)
                close()
            }
            drawPath(beak, Theme.ink)
            drawCircle(color, r, Offset.Zero)
        }
    }
}
