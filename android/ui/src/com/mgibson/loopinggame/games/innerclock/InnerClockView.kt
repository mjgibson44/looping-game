package com.mgibson.loopinggame.games.innerclock

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.HourglassEmpty
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.games.innerclock.InnerClockModel.Outcome
import com.mgibson.loopinggame.games.innerclock.InnerClockModel.Phase
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.max
import kotlin.math.min

/** A bullseye's bonus, in seconds. */
private const val BULLSEYE_SECONDS = 2.0

@Composable
fun InnerClockView(ctx: MiniGameContext) {
    val game = rememberModel { InnerClockModel(InnerClockGenerator.make(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model

    GameLoop(running = model.outcome == Outcome.PLAYING) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.phase) {
        if (model.phase != Phase.DONE) return@LaunchedEffect
        if (model.isHit && model.isBullseye && ctx.rules.bonuses) ctx.bonus(BULLSEYE_SECONDS)
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (ctx.rules.scored) ctx.score(model.quality)
        ctx.finish(if (outcome == Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    val headline = when (model.phase) {
        Phase.WAITING -> "Start the countdown"
        Phase.COUNTING -> "Stop it at zero"
        Phase.DONE -> if (model.isHit) {
            if (model.isBullseye) "Spot on!" else "Close enough"
        } else {
            if ((model.error ?: 0.0) < 0) "Too early" else "Too late"
        }
    }

    MiniGameScaffold(headline) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(
                Modifier
                    .miniGamePlayArea()
                    .fillMaxWidth()
                    .height(240.dp)
                    .background(Theme.surface, RoundedCornerShape(Theme.cornerRadius)),
                contentAlignment = Alignment.Center,
            ) {
                when (model.phase) {
                    Phase.WAITING -> Text(
                        model.puzzle.targetText,
                        style = TextStyle(fontSize = 96.sp, fontWeight = AppFont.heavy, fontFeatureSettings = "tnum"),
                        color = Theme.ink,
                    )
                    Phase.COUNTING -> Icon(
                        Icons.Filled.HourglassEmpty,
                        contentDescription = "Counting",
                        tint = Theme.mutedInk.copy(alpha = Theme.mutedInk.alpha * 0.6f),
                        modifier = Modifier.size(84.dp),
                    )
                    Phase.DONE -> Result(game, ctx.rules.bonuses)
                }
            }
            val waiting = model.phase == Phase.WAITING
            PressButton(
                if (waiting) "Start" else "Stop",
                Modifier.weight(1f),
                icon = if (waiting) Icons.Filled.PlayArrow else Icons.Filled.Stop,
                isEnabled = model.phase != Phase.DONE,
                fillsHeight = true,
            ) { game.update { tap() } }
        }
    }
}

/** What you stopped at, against the target, and where it fell in the window. */
@Composable
private fun Result(game: ModelState<InnerClockModel>, bonuses: Boolean) {
    val model = game.model
    val stopped = model.stoppedAt ?: 0.0
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(
                InnerClockPuzzle.format(stopped, 2),
                Modifier.alignByBaseline(),
                style = TextStyle(fontSize = 64.sp, fontWeight = AppFont.heavy, fontFeatureSettings = "tnum"),
                color = if (model.isHit) Theme.success else Theme.failure,
            )
            if (model.isHit && model.isBullseye && bonuses) {
                Text(
                    "+${BULLSEYE_SECONDS.toInt()}",
                    Modifier.alignByBaseline(),
                    style = AppFont.title2,
                    fontWeight = AppFont.heavy,
                    color = Theme.warning,
                )
            }
        }
        Text(
            "of ${model.puzzle.targetText}",
            style = AppFont.title3,
            fontWeight = FontWeight.SemiBold,
            color = Theme.mutedInk,
        )
        WindowBar(model.puzzle, stopped, Modifier.fillMaxWidth().padding(horizontal = 24.dp).height(22.dp))
    }
}

/** The window as a green band around the target, with your stop marked on it. */
@Composable
private fun WindowBar(puzzle: InnerClockPuzzle, stopped: Double, modifier: Modifier) {
    // Twice the window either side of the target.
    val span = puzzle.target * puzzle.tolerance * 2
    val low = puzzle.target - span
    val high = puzzle.target + span
    fun fraction(t: Double) = min(1.0, max(0.0, (t - low) / (high - low))).toFloat()
    val track = Theme.surfaceStrong
    val band = Theme.success.copy(alpha = 0.45f)
    val ink = Theme.ink
    val accent = Theme.accent
    Canvas(modifier) {
        val w = size.width
        val h = size.height
        val bar = 8.dp.toPx()
        val top = (h - bar) / 2
        drawRoundRect(track, Offset(0f, top), Size(w, bar), CornerRadius(bar / 2))
        val from = w * fraction(puzzle.window.start)
        val to = w * fraction(puzzle.window.endInclusive)
        drawRoundRect(band, Offset(from, top), Size(to - from, bar), CornerRadius(bar / 2))
        val line = 2.dp.toPx()
        drawRect(ink, Offset(w * fraction(puzzle.target) - line / 2, 0f), Size(line, h))
        drawCircle(accent, 8.dp.toPx(), Offset(w * fraction(stopped), h / 2))
    }
}
