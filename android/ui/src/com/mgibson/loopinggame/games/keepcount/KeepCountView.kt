package com.mgibson.loopinggame.games.keepcount

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.TouchApp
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.core.roundToIntAway
import com.mgibson.loopinggame.games.keepcount.KeepCountModel.Outcome
import com.mgibson.loopinggame.games.keepcount.KeepCountModel.Phase
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.LocalGameLoopPaused
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/** A bullseye's bonus, in seconds. */
private const val BULLSEYE_SECONDS = 2.0
/** The first beat of each bar, and the others. */
private const val DOWNBEAT = 84
private const val UPBEAT = 79

@Composable
fun KeepCountView(ctx: MiniGameContext) {
    val game = rememberModel {
        Sound.prepareTones(listOf(DOWNBEAT, UPBEAT))
        KeepCountModel(KeepCountGenerator.make(ctx.difficulty, ctx.makeRNG()))
    }
    val reported = remember { mutableStateOf(false) }
    val isPaused = LocalGameLoopPaused.current
    val model = game.model
    val puzzle = model.puzzle

    GameLoop(running = model.outcome == Outcome.PLAYING) { dt ->
        // The beat sounds from the step that reaches it, not from the next redraw, so it stays in time.
        val (before, heard) = game.update {
            val before = heardBeats
            step(dt)
            before to heardBeats
        }
        if (heard > before) Sound.tone(if ((heard - 1) % puzzle.beats == 0) DOWNBEAT else UPBEAT)
    }
    LaunchedEffect(model.phase) {
        if (model.phase == Phase.DONE && model.isBullseye && ctx.rules.bonuses) ctx.bonus(BULLSEYE_SECONDS)
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (ctx.rules.scored) ctx.score(model.quality)
        ctx.finish(if (outcome == Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold(headline(model)) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Board(game, Modifier.miniGamePlayArea().fillMaxWidth().height(240.dp))
            PressButton(
                "Tap",
                Modifier.weight(1f),
                icon = Icons.Filled.TouchApp,
                isEnabled = model.phase == Phase.COUNTING,
                fillsHeight = true,
            ) { if (!isPaused) game.update { tap() } }
        }
    }
}

private fun headline(model: KeepCountModel): String {
    if (model.phase != Phase.DONE) return model.puzzle.instruction
    if (model.isWon) return if (model.isBullseye) "Spot on!" else "On the beat"
    val tap = model.missedTap
    val target = model.missedTarget
    if (tap == null || target == null) return "Too late"
    return if (tap < model.puzzle.timeOfTarget(target)) "Too early" else "Too late"
}

@Composable
private fun Board(game: ModelState<KeepCountModel>, modifier: Modifier) {
    val model = game.model
    val puzzle = model.puzzle
    val caption = when (model.phase) {
        Phase.LISTENING -> "Listen"
        Phase.COUNTING -> if (model.heardBeats - puzzle.beats < puzzle.audible) "Again" else "Keep counting"
        Phase.DONE -> resultText(model)
    }
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(22.dp, Alignment.CenterVertically)) {
        Text(caption, style = AppFont.title3, fontWeight = FontWeight.SemiBold, color = Theme.mutedInk)
        BeatRow(model)
        Box(Modifier.fillMaxWidth().height(22.dp)) {
            if (model.phase == Phase.DONE) WindowBar(model, Modifier.fillMaxWidth().padding(horizontal = 24.dp).height(22.dp))
        }
    }
}

/**
 * One dot per beat of the bar, numbered. The beats heard so far fill in; the beats to tap on are ringed.
 * In the quiet part nothing moves.
 */
@Composable
private fun BeatRow(model: KeepCountModel) {
    val puzzle = model.puzzle
    val (litBeat, fresh) = litBeat(model)
    Row(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = puzzle.instruction }) {
        for (beat in 1..puzzle.beats) {
            val isTarget = beat in puzzle.targets
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(
                    Modifier
                        .size(38.dp)
                        .then(if (isTarget) Modifier.border(2.5.dp, Theme.success, CircleShape) else Modifier)
                        .padding(5.dp)
                        .background(dotFill(model, beat, litBeat, fresh), CircleShape),
                )
                Text(
                    "$beat",
                    style = AppFont.headline,
                    fontWeight = if (isTarget) AppFont.heavy else FontWeight.SemiBold,
                    color = if (isTarget) Theme.ink else Theme.mutedInk,
                )
            }
        }
    }
}

/** The beat of the bar on screen last heard (0 for none), and whether it was heard just now. */
private fun litBeat(model: KeepCountModel): Pair<Int, Boolean> {
    val puzzle = model.puzzle
    val heard = model.heardBeats
    if (heard <= 0) return 0 to false
    val fresh = model.time - puzzle.timeOfBeat(heard - 1) < puzzle.interval * 0.5
    // The second bar starts empty, even when none of it is heard.
    if (model.time >= puzzle.secondBar) return max(0, heard - puzzle.beats) to (fresh && heard > puzzle.beats)
    return heard to fresh
}

private fun dotFill(model: KeepCountModel, beat: Int, litBeat: Int, fresh: Boolean): Color {
    val target = model.puzzle.targets.indexOf(beat)
    return when {
        model.phase == Phase.DONE && target >= 0 -> when {
            target < model.errors.size -> Theme.success
            beat == model.missedTarget -> Theme.failure
            else -> Theme.surfaceStrong
        }
        beat == litBeat && fresh -> Theme.accent
        beat <= litBeat -> Theme.accent.copy(alpha = 0.35f)
        else -> Theme.surfaceStrong
    }
}

// Result

/** The target that decided the round, and the tap if there was one: the one missed, or the last one hit. */
private fun decisive(model: KeepCountModel): Pair<Int, Double?>? {
    model.missedTarget?.let { return it to model.missedTap }
    val target = model.puzzle.targets.lastOrNull() ?: return null
    val error = model.errors.lastOrNull() ?: return null
    return target to model.puzzle.timeOfTarget(target) + error
}

private fun resultText(model: KeepCountModel): String {
    val (target, tap) = decisive(model) ?: return ""
    if (tap == null) return "No tap on $target"
    val error = tap - model.puzzle.timeOfTarget(target)
    val ms = (abs(error) * 1000).roundToIntAway()
    if (ms < 5) return "Dead on $target"
    return "$ms ms ${if (error < 0) "early" else "late"} on $target"
}

/** A beat either side of the decisive target, its window as a band, and the tap marked on it. */
@Composable
private fun WindowBar(model: KeepCountModel, modifier: Modifier) {
    val puzzle = model.puzzle
    val (beat, tap) = decisive(model) ?: return
    val target = puzzle.timeOfTarget(beat)
    val low = target - puzzle.interval
    val high = target + puzzle.interval
    fun fraction(t: Double) = min(1.0, max(0.0, (t - low) / (high - low))).toFloat()
    val track = Theme.surfaceStrong
    val band = Theme.success.copy(alpha = 0.45f)
    val guide = Theme.mutedInk.let { it.copy(alpha = it.alpha * 0.5f) }
    val ink = Theme.ink
    val accent = Theme.accent
    Canvas(modifier.clearAndSetSemantics {}) {
        val w = size.width
        val h = size.height
        val bar = 8.dp.toPx()
        val top = (h - bar) / 2
        drawRoundRect(track, Offset(0f, top), Size(w, bar), CornerRadius(bar / 2))
        val from = w * fraction(target - puzzle.halfWindow)
        val to = w * fraction(target + puzzle.halfWindow)
        drawRoundRect(band, Offset(from, top), Size(to - from, bar), CornerRadius(bar / 2))
        // The beats either side, as thin guides, and the target.
        val thin = 1.5.dp.toPx()
        for (t in listOf(low, high)) drawRect(guide, Offset(w * fraction(t) - thin / 2, h * 0.2f), Size(thin, h * 0.6f))
        val line = 2.dp.toPx()
        drawRect(ink, Offset(w * fraction(target) - line / 2, 0f), Size(line, h))
        if (tap != null) drawCircle(accent, 8.dp.toPx(), Offset(w * fraction(tap), h / 2))
    }
}
