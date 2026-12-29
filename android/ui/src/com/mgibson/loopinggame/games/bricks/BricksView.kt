package com.mgibson.loopinggame.games.bricks

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.DrawScope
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
import com.mgibson.loopinggame.ui.components.EDGE_TO_EDGE_EXTRA
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.SteerSlider
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGameEdgeToEdge
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.floor
import kotlin.math.min
import kotlinx.coroutines.delay

@Composable
fun BricksView(ctx: MiniGameContext) {
    val game = rememberModel {
        BricksModel(BricksGenerator.generate(ctx.difficulty, ctx.makeRNG(), bonuses = ctx.rules.bonuses))
    }
    val reported = remember { mutableStateOf(false) }
    val bonusReported = remember { mutableStateOf(false) }
    val model = game.model
    val measurer = rememberTextMeasurer()

    GameLoop(running = model.outcome == BricksModel.Outcome.PLAYING) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.brokenCount) { if (model.brokenCount > 0) Sound.play(Sound.Effect.POP) }
    LaunchedEffect(model.paddleHits) { if (model.paddleHits > 0) Sound.play(Sound.Effect.TICK) }
    LaunchedEffect(model.bonusEarned) {
        if (!model.bonusEarned || bonusReported.value) return@LaunchedEffect
        bonusReported.value = true
        ctx.bonus(BricksTuning.BONUS_SECONDS.toDouble())
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == BricksModel.Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (outcome == BricksModel.Outcome.LOST) Haptics.thud()
        delay(if (outcome == BricksModel.Outcome.LOST) 450 else 150)
        if (ctx.rules.scored) ctx.score(game.model.quality)
        ctx.finish(if (outcome == BricksModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold("Keep the ball alive") {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            BoxWithConstraints(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                val spacing = 12.dp
                val aspect = (BricksTuning.WIDTH / BricksTuning.HEIGHT).toFloat()
                val boardHeight = floor(min(((maxWidth + EDGE_TO_EDGE_EXTRA) / aspect).value, (maxHeight - BAR_HEIGHT - spacing).value)).dp
                Column(
                    Modifier.miniGamePlayArea().width(minOf(maxWidth, boardHeight * aspect)),
                    verticalArrangement = Arrangement.spacedBy(spacing),
                ) {
                    ProgressBar(if (model.bricksLeft == 0) 1.0 else model.progress)
                    Canvas(
                        Modifier
                            .miniGameEdgeToEdge()
                            .size(boardHeight * aspect, boardHeight)
                            .clipToBounds(),
                    ) { drawBoard(game.model, measurer) }
                }
            }
            SteerSlider(model.targetFraction) { fraction -> game.update { steer(fraction) } }
        }
    }
}

private val BAR_HEIGHT = 6.dp

/** Fills up as the survival time runs; full means the round is won. */
@Composable
private fun ProgressBar(progress: Double) {
    BoxWithConstraints(Modifier.fillMaxWidth().height(BAR_HEIGHT).background(Theme.surfaceStrong, RoundedCornerShape(50))) {
        Box(
            Modifier
                .width(maxWidth * progress.toFloat())
                .height(BAR_HEIGHT)
                .background(Theme.success, RoundedCornerShape(50)),
        )
    }
}

private fun DrawScope.drawBoard(model: BricksModel, measurer: TextMeasurer) {
    if (size.width <= 0 || size.height <= 0) return
    val t = BricksTuning
    val s = size.width / t.WIDTH.toFloat()
    val corner = CornerRadius(s * 0.1f)

    // Bricks: neutral blocks to clear, plus one bonus brick.
    val puzzle = model.puzzle
    val ink = Theme.ink.copy(alpha = 0.7f)
    for ((index, brick) in puzzle.bricks.withIndex()) {
        if (!model.alive[index] || index == puzzle.bonusIndex) continue
        drawRoundRect(ink, Offset(brick.minX.toFloat() * s, brick.minY.toFloat() * s),
            Size(brick.width.toFloat() * s, brick.height.toFloat() * s), corner)
    }
    val bonus = puzzle.bonusIndex
    if (bonus != null && model.alive[bonus]) {
        val brick = puzzle.bricks[bonus]
        val box = Size(brick.width.toFloat() * s, brick.height.toFloat() * s)
        drawRoundRect(Theme.warning, Offset(brick.minX.toFloat() * s, brick.minY.toFloat() * s), box, corner)
        val layout = measurer.measure(
            "+${t.BONUS_SECONDS}",
            TextStyle(fontSize = (box.height * 0.62f).toSp(), fontWeight = AppFont.heavy, color = Theme.background),
        )
        drawText(layout, topLeft = Offset(
            brick.midX.toFloat() * s - layout.size.width / 2f,
            brick.midY.toFloat() * s - layout.size.height / 2f,
        ))
    }

    // Paddle and ball: what you control. The ball turns red once it's past the paddle.
    val paddleWidth = puzzle.paddleWidth.toFloat() * s
    val paddleHeight = t.PADDLE_HEIGHT.toFloat() * s
    drawRoundRect(
        Theme.accent,
        Offset(model.paddleX.toFloat() * s - paddleWidth / 2, t.PADDLE_Y.toFloat() * s),
        Size(paddleWidth, paddleHeight),
        CornerRadius(paddleHeight / 2),
    )
    val ball = model.ball
    drawCircle(
        if (model.missed) Theme.failure else Theme.accent,
        t.BALL_RADIUS.toFloat() * s,
        Offset(ball.x.toFloat() * s, ball.y.toFloat() * s),
    )
}
