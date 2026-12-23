package com.mgibson.loopinggame.ui.screens

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.WatchLater
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mgibson.loopinggame.core.DailyChallenge
import com.mgibson.loopinggame.core.DailyStore
import com.mgibson.loopinggame.core.GameStats
import com.mgibson.loopinggame.core.HighScoreStore
import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.PracticeBestStore
import com.mgibson.loopinggame.core.RunHistory
import com.mgibson.loopinggame.core.RunMode
import com.mgibson.loopinggame.core.RunStyle
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.Divider
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.card
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.roundToInt

/** End of a run: the score, a graph of the time bank, and every game played, grouped by tier. */
@Composable
fun GameOverView(
    mode: RunMode,
    score: Int,
    isNewBest: Boolean,
    history: RunHistory,
    /** The daily challenge the run was a try at, if it was one. */
    daily: DailyChallenge? = null,
    /** The game of a High score practice, if it was one. */
    highScoreGame: MiniGameID? = null,
    onPlayAgain: () -> Unit,
    onExit: () -> Unit,
) {
    Column(Modifier.fillMaxSize()) {
        Column(
            Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(24.dp),
        ) {
            Header(mode, score, isNewBest, history, daily, highScoreGame)
            if (mode.style == RunStyle.TIMED) TimeBankChart(history)
            for (level in history.levelsPlayed) TierRounds(level, history.rounds.filter { it.level == level })
        }
        Row(
            Modifier.fillMaxWidth().background(Theme.background).padding(horizontal = 16.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            BarButton(if (highScoreGame == null) "Home" else "Practice", prominent = false, modifier = Modifier.weight(1f).height(56.dp), onClick = onExit)
            if (daily == null) {
                BarButton("Play again", prominent = true, modifier = Modifier.weight(1f).height(56.dp), onClick = onPlayAgain)
            } else {
                // One try a day, so no Play again.
                LocalShare.current?.let { share ->
                    BarButton("Share", prominent = false, icon = Icons.Filled.Share, modifier = Modifier.weight(1f).height(56.dp)) {
                        share("Two Thumbs Up ${daily.title}: $score")
                    }
                }
            }
        }
    }
}

@Composable
private fun Header(
    mode: RunMode, score: Int, isNewBest: Boolean, history: RunHistory, daily: DailyChallenge?, highScoreGame: MiniGameID?,
) {
    val subtitle = daily?.title ?: highScoreGame?.let { "High score · ${MiniGameRegistry.info(it).title}" } ?: mode.title
    val best = when {
        highScoreGame != null -> PracticeBestStore.best(highScoreGame)
        // The best of every day's try at this daily.
        daily != null -> DailyStore.allTimeBest(daily.kind)
        else -> HighScoreStore.best(mode)
    }
    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(if (mode.style == RunStyle.TIMED) "Time's up" else "Out of lives", style = AppFont.title, fontWeight = AppFont.heavy, color = Theme.ink)
        Text(subtitle, style = AppFont.subheadline, fontWeight = FontWeight.SemiBold, color = Theme.mutedInk)
        Text("$score", fontSize = 96.sp, fontWeight = AppFont.heavy, color = if (isNewBest) Theme.highlight else Theme.ink)
        Text(
            if (isNewBest) "New best!" else "Best: $best",
            style = AppFont.title3, fontWeight = FontWeight.SemiBold, color = if (isNewBest) Theme.highlight else Theme.mutedInk,
        )
        val games = history.rounds.size
        Text("$games ${if (games == 1) "game" else "games"} in ${clock(history.playTime)}", style = AppFont.subheadline, color = Theme.mutedInk)
        if (history.suddenDeathStart != null) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Icon(Icons.Filled.Bolt, null, tint = Theme.failure, modifier = Modifier.size(18.dp))
                Text("${history.suddenDeathWins} won in sudden death", style = AppFont.subheadline, fontWeight = FontWeight.SemiBold, color = Theme.failure)
            }
        }
    }
}

/** "1:05" for 65 seconds. */
fun clock(seconds: Double): String {
    val whole = seconds.roundToInt()
    return "%d:%02d".format(whole / 60, whole % 60)
}

/**
 * Time left over the run. The x-axis runs over play time but is labelled with the score reached, with a
 * vertical line where each new tier began.
 */
@Composable
private fun TimeBankChart(history: RunHistory) {
    val measurer = rememberTextMeasurer()
    val marks = history.scoreMarks
    val final = marks.size - 1
    val labelled = if (final <= 0) marks else {
        val step = listOf(1, 2, 5, 10, 20, 25, 50, 100, 200).firstOrNull { final / it <= 4 } ?: 500
        marks.filter { it.score % step == 0 }
    }
    val ink = Theme.ink
    val muted = Theme.mutedInk
    val accent = Theme.highlight
    val warning = Theme.mutedInk
    val failure = Theme.failure
    val grid = Theme.surfaceStrong
    Column(Modifier.fillMaxWidth().card().padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text("Time left", style = AppFont.headline, color = ink)
        Canvas(Modifier.fillMaxWidth().height(190.dp)) {
            val left = 34.dp.toPx()
            val top = 16.dp.toPx()
            val bottom = 36.dp.toPx()
            val plotW = size.width - left
            val plotH = size.height - top - bottom
            val maxTime = max(history.playTime, 1.0)
            val maxBank = max(10.0, ceil((history.bankSamples.maxOfOrNull { it.bank } ?: 60.0) / 30.0) * 30.0)
            fun x(t: Double) = left + (t / maxTime * plotW).toFloat()
            fun y(b: Double) = top + plotH - (b / maxBank * plotH).toFloat()
            val small = androidx.compose.ui.text.TextStyle(fontSize = 11.sp, color = muted)
            // Y axis labels and grid.
            for (i in 0..3) {
                val value = maxBank * i / 3
                drawLine(grid, Offset(left, y(value)), Offset(size.width, y(value)), 1f)
                label(measurer, "${value.toInt()}s", Offset(0f, y(value) - 7.dp.toPx()), small)
            }
            history.suddenDeathStart?.let { start ->
                drawRect(failure.copy(alpha = 0.12f), Offset(x(start), top), Size(x(history.playTime) - x(start), plotH))
                label(measurer, "Sudden death", Offset(x(start) + 4f, top + 2f),
                    androidx.compose.ui.text.TextStyle(fontSize = 10.sp, fontWeight = FontWeight.Bold, color = failure))
            }
            for (start in history.levelStarts) {
                drawLine(warning.copy(alpha = 0.7f), Offset(x(start.playTime), top), Offset(x(start.playTime), top + plotH),
                    1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(8f, 8f)))
                label(measurer, "T${start.level}", Offset(x(start.playTime) + 2f, 0f),
                    androidx.compose.ui.text.TextStyle(fontSize = 10.sp, fontWeight = FontWeight.Bold, color = warning))
            }
            // Score labels along the bottom.
            for (mark in labelled) {
                drawLine(grid, Offset(x(mark.playTime), top), Offset(x(mark.playTime), top + plotH), 1f)
                label(measurer, "${mark.score}", Offset(x(mark.playTime) - 4.dp.toPx(), top + plotH + 4.dp.toPx()), small)
            }
            label(measurer, "Score", Offset(left + plotW / 2 - 14.dp.toPx(), size.height - 14.dp.toPx()), small)
            val path = Path()
            history.bankSamples.forEachIndexed { index, sample ->
                if (index == 0) path.moveTo(x(sample.playTime), y(sample.bank)) else path.lineTo(x(sample.playTime), y(sample.bank))
            }
            drawPath(path, accent, style = Stroke(3.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
        }
    }
}

private fun androidx.compose.ui.graphics.drawscope.DrawScope.label(
    measurer: TextMeasurer, text: String, at: Offset, style: androidx.compose.ui.text.TextStyle,
) {
    drawText(measurer, text, at, style)
}

/** The games played at one tier, in order. */
@Composable
private fun TierRounds(/** The tier's number, or past tier 6 the level's (`RunLevel`). */ level: Int, rounds: List<RunHistory.Round>) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Tier $level", style = AppFont.headline, color = Theme.ink)
            Spacer(Modifier.weight(1f))
            Text("${rounds.count { it.outcome == GameStats.Outcome.WIN }} of ${rounds.size} won", style = AppFont.subheadline, color = Theme.mutedInk)
        }
        Column(Modifier.fillMaxWidth().card()) {
            rounds.forEachIndexed { index, round ->
                if (index > 0) Divider(Modifier.padding(start = 44.dp), color = Theme.surfaceStrong)
                RoundRow(round)
            }
        }
    }
}

@Composable
private fun RoundRow(round: RunHistory.Round) {
    val (icon, color) = when (round.outcome) {
        GameStats.Outcome.WIN -> Icons.Filled.CheckCircle to Theme.success
        GameStats.Outcome.LOSS -> Icons.Filled.Cancel to Theme.failure
        GameStats.Outcome.TIMEOUT -> Icons.Filled.WatchLater to Theme.warning
    }
    Row(Modifier.fillMaxWidth().padding(10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(icon, null, tint = color, modifier = Modifier.size(24.dp))
        Text(round.title, style = AppFont.body, fontWeight = FontWeight.Medium, color = Theme.ink, maxLines = 1, modifier = Modifier.weight(1f))
        if (round.outcome == GameStats.Outcome.TIMEOUT) Text("Out of time", style = AppFont.subheadline, color = Theme.mutedInk)
        Text("%.1fs".format(round.seconds), style = AppFont.body, color = Theme.mutedInk)
    }
}

/** A menu button: ink for the main action on a screen, a flat card for any other. Set its width with `modifier`. */
@Composable
fun BarButton(title: String, prominent: Boolean, modifier: Modifier = Modifier, icon: ImageVector? = null, onClick: () -> Unit) {
    val color = if (prominent) Theme.background else Theme.ink
    Row(
        modifier
            .heightIn(min = 48.dp)
            .background(if (prominent) Theme.ink else Theme.surface, RoundedCornerShape(Theme.cornerRadius))
            .clickableNoRipple(onClick)
            .padding(horizontal = 18.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
    ) {
        if (icon != null) Icon(icon, null, tint = color, modifier = Modifier.size(20.dp))
        Text(title, style = AppFont.headline, fontWeight = AppFont.heavy, color = color)
    }
}

