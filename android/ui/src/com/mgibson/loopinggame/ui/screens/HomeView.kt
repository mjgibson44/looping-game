package com.mgibson.loopinggame.ui.screens

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.Timer
import androidx.compose.material.icons.filled.VolumeOff
import androidx.compose.material.icons.filled.VolumeUp
import com.mgibson.loopinggame.ui.components.Divider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mgibson.loopinggame.core.GameStats
import com.mgibson.loopinggame.core.GameStatsStore
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.HighScoreStore
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.RunDifficulty
import com.mgibson.loopinggame.core.RunLog
import com.mgibson.loopinggame.core.RunLogStore
import com.mgibson.loopinggame.core.RunMode
import com.mgibson.loopinggame.core.RunStyle
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.card
import com.mgibson.loopinggame.ui.components.symbol
import kotlin.math.ceil
import kotlin.math.max

@Composable
fun HomeView(onPlay: (RunMode) -> Unit, onPractice: () -> Unit) {
    val bests = remember { RunMode.all.associateWith { HighScoreStore.best(it) } }
    val topBest = bests.values.maxOrNull() ?: 0
    var soundOn by remember { mutableStateOf(Sound.isEnabled) }
    var showsSetup by remember { mutableStateOf(false) }
    var showsStats by remember { mutableStateOf(false) }

    Box(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize().padding(horizontal = 24.dp).padding(bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(Modifier.fillMaxWidth().padding(top = 12.dp), verticalAlignment = Alignment.Top) {
                Wordmark(Modifier.weight(1f))
                IconButton(if (soundOn) Icons.Filled.VolumeUp else Icons.Filled.VolumeOff, if (soundOn) "Sound on" else "Sound off") {
                    soundOn = !soundOn
                    Sound.isEnabled = soundOn
                    Haptics.tap()
                }
                IconButton(Icons.Filled.BarChart, "Stats") { showsStats = true }
            }
            Spacer(Modifier.weight(1f))
            RunDifficulty.entries.forEach { difficulty ->
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    RunStyle.entries.forEach { style ->
                        ScoreCard(RunMode(style, difficulty), bests[RunMode(style, difficulty)] ?: 0, topBest, Modifier.weight(1f))
                    }
                }
            }
            Box(
                Modifier.fillMaxWidth().padding(top = 4.dp).heightIn(min = 68.dp).background(Theme.ink, RoundedCornerShape(18.dp))
                    .clickableNoRipple { showsSetup = true },
                contentAlignment = Alignment.Center,
            ) {
                Text("Play", style = AppFont.title, fontWeight = AppFont.heavy, color = Theme.background)
            }
            Box(
                Modifier.fillMaxWidth().heightIn(min = 50.dp).card().clickableNoRipple(onPractice),
                contentAlignment = Alignment.Center,
            ) {
                Text("Practice", style = AppFont.headline, fontWeight = AppFont.heavy, color = Theme.ink)
            }
        }
        if (showsStats) {
            BackHandler { showsStats = false }
            StatsScreen(onClose = { showsStats = false })
        }
        if (showsSetup) {
            BackHandler { showsSetup = false }
            RunSetupSheet(onDismiss = { showsSetup = false }, onStart = { mode ->
                showsSetup = false
                onPlay(mode)
            })
        }
    }
}

/** The name over a part-drained time bar, the game's clock. */
@Composable
private fun Wordmark(modifier: Modifier) {
    Column(modifier) {
        Text("Tiny", fontSize = 52.sp, lineHeight = 50.sp, fontWeight = AppFont.heavy, color = Theme.ink)
        Text("Trials", fontSize = 52.sp, lineHeight = 50.sp, fontWeight = AppFont.heavy, color = Theme.ink)
        Spacer(Modifier.height(10.dp))
        Box(Modifier.size(168.dp, 12.dp).background(Theme.surfaceStrong, RoundedCornerShape(50))) {
            Box(Modifier.size(104.dp, 12.dp).background(Theme.highlight, RoundedCornerShape(50)))
        }
    }
}

/** A mode's best score: its style's symbol, its difficulty and the number. The top best is highlighted. */
@Composable
private fun ScoreCard(mode: RunMode, best: Int, topBest: Int, modifier: Modifier) {
    Column(modifier.height(116.dp).card(18.dp).padding(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Icon(if (mode.style == RunStyle.TIMED) Icons.Filled.Timer else Icons.Filled.Favorite, null, tint = Theme.mutedInk, modifier = Modifier.size(16.dp))
            Text(mode.difficulty.title, style = AppFont.subheadline, fontWeight = FontWeight.SemiBold, color = Theme.mutedInk)
        }
        Spacer(Modifier.weight(1f))
        Text(
            if (best > 0) "$best" else "–", fontSize = 44.sp, lineHeight = 46.sp, fontWeight = AppFont.heavy,
            color = when {
                best == 0 -> Theme.surfaceStrong
                best == topBest -> Theme.highlight
                else -> Theme.ink
            },
        )
    }
}

@Composable
private fun IconButton(icon: ImageVector, label: String, onClick: () -> Unit) {
    Box(Modifier.size(44.dp).clickableNoRipple(onClick), contentAlignment = Alignment.Center) {
        Icon(icon, label, tint = Theme.ink, modifier = Modifier.size(24.dp))
    }
}

/** Runs played, a bar per recent run, and every game's plays, win rate and average time. */
@Composable
private fun StatsScreen(onClose: () -> Unit) {
    val stats = remember { GameStatsStore.all() }
    val runLog = remember { RunLogStore.load() }
    Column(
        Modifier.fillMaxSize().background(Theme.background).clickableNoRipple {}.padding(horizontal = 24.dp).padding(top = 12.dp, bottom = 16.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("Stats", style = AppFont.largeTitle, fontWeight = AppFont.heavy, color = Theme.ink, modifier = Modifier.weight(1f))
            Box(Modifier.size(40.dp).background(Theme.surface, RoundedCornerShape(50)).clickableNoRipple(onClose), contentAlignment = Alignment.Center) {
                Icon(Icons.Filled.Close, "Close", tint = Theme.ink, modifier = Modifier.size(20.dp))
            }
        }
        if (runLog.totalRuns > 0) RunsCard(runLog)
        StatsTable(stats, Modifier.weight(1f))
    }
}

/** Totals and a bar per recent run's score. */
@Composable
private fun RunsCard(log: RunLog) {
    val measurer = rememberTextMeasurer()
    val accent = Theme.ink
    val warning = Theme.highlight
    val grid = Theme.surfaceStrong
    val muted = Theme.mutedInk
    val bests = remember { RunMode.all.associateWith { HighScoreStore.best(it) } }
    Column(Modifier.fillMaxWidth().card().padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("${log.totalRuns} ${if (log.totalRuns == 1) "run" else "runs"}", style = AppFont.headline, fontWeight = AppFont.heavy, color = Theme.ink)
            Text("${log.totalGames} games played", style = AppFont.subheadline, color = muted)
            Spacer(Modifier.weight(1f))
            if (log.totalRuns > log.recent.size) Text("Last ${log.recent.size}", style = AppFont.caption, color = muted)
        }
        Canvas(Modifier.fillMaxWidth().height(84.dp)) {
            val labelWidth = 26.dp.toPx()
            val plotW = size.width - labelWidth
            val maxScore = max(3.0, ceil((log.recent.maxOfOrNull { it.score } ?: 1) / 3.0) * 3.0)
            val slots = max(log.recent.size, 10)
            val barWidth = when {
                log.recent.size < 20 -> 12.dp.toPx()
                log.recent.size < 50 -> 5.dp.toPx()
                else -> 2.5.dp.toPx()
            }
            for (i in 0..3) {
                val value = maxScore * i / 3
                val y = size.height - (value / maxScore * size.height).toFloat()
                drawLine(grid, Offset(0f, y), Offset(plotW, y), 1f)
                drawText(measurer, "${value.toInt()}", Offset(plotW + 4.dp.toPx(), (y - 7.dp.toPx()).coerceIn(0f, size.height - 14.dp.toPx())),
                    TextStyle(fontSize = 10.sp, color = muted))
            }
            log.recent.forEachIndexed { index, run ->
                val cx = (index + 1) / (slots + 1f) * plotW
                val h = (run.score / maxScore * size.height).toFloat()
                val color = if (run.score == bests[run.runMode]) warning else accent
                drawRect(color, Offset(cx - barWidth / 2, size.height - h), androidx.compose.ui.geometry.Size(barWidth, h))
            }
        }
    }
}

/**
 * Plays, win rate and average time from real runs: a row with every game's totals, then a row per game,
 * best win rate first.
 */
@Composable
private fun StatsTable(stats: Map<com.mgibson.loopinggame.core.MiniGameID, GameStats>, modifier: Modifier) {
    val order = MiniGameRegistry.all.withIndex().associate { it.value.id to it.index }
    val games = MiniGameRegistry.all.sortedWith(
        compareByDescending<com.mgibson.loopinggame.core.MiniGameInfo> { stats[it.id]?.winRate ?: -1.0 }
            .thenByDescending { stats[it.id]?.plays ?: 0 }
            .thenBy { order[it.id] ?: 0 },
    )
    Column(modifier.fillMaxWidth().card().padding(12.dp)) {
        StatsRow(null, "Game", "Plays", "Won", "Avg", null, header = true)
        Spacer(Modifier.height(6.dp))
        Divider(color = Theme.surfaceStrong)
        StatsRow(Icons.Filled.GridView, "All games", GameStats.total(stats.values), total = true, modifier = Modifier.padding(vertical = 8.dp))
        Divider(color = Theme.surfaceStrong)
        LazyColumn(Modifier.fillMaxWidth().weight(1f)) {
            items(games, key = { it.id }) { game ->
                StatsRow(game.id.symbol, game.title, stats[game.id] ?: GameStats(), modifier = Modifier.padding(vertical = 7.dp))
                Divider(color = Theme.surfaceStrong)
            }
        }
    }
}

@Composable
private fun StatsRow(icon: ImageVector, name: String, entry: GameStats, total: Boolean = false, modifier: Modifier = Modifier) {
    StatsRow(
        icon, name,
        if (entry.plays > 0) "${entry.plays}" else "–",
        entry.winRate?.let { "${(it * 100).toInt()}%" } ?: "–",
        entry.averageSeconds?.let { "%.1fs".format(it) } ?: "–",
        entry.winRate, total = total, modifier = modifier,
    )
}

@Composable
private fun StatsRow(
    icon: ImageVector?, name: String, plays: String, wins: String, time: String, winRate: Double?,
    header: Boolean = false, total: Boolean = false, modifier: Modifier = Modifier,
) {
    val style = if (header) AppFont.caption.copy(fontWeight = FontWeight.SemiBold) else AppFont.subheadline.copy(fontWeight = if (total) FontWeight.Bold else FontWeight.Normal)
    val color = if (header) Theme.mutedInk else Theme.ink
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        if (icon != null) {
            Box(Modifier.size(26.dp), contentAlignment = Alignment.Center) {
                Icon(icon, null, tint = Theme.ink, modifier = Modifier.size(18.dp))
            }
        } else if (header) {
            Spacer(Modifier.width(26.dp))
        }
        // Long names shrink a little rather than cut off (SwiftUI's minimumScaleFactor).
        val nameStyle = if (name.length > 13 && !header) style.copy(fontSize = style.fontSize * 0.8f) else style
        Text(name, style = nameStyle, fontWeight = if (total) AppFont.heavy else style.fontWeight, color = color, maxLines = 1, softWrap = false, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
        Text(plays, style = style, color = color, textAlign = TextAlign.End, modifier = Modifier.width(44.dp))
        val winColor = when {
            header -> Theme.mutedInk
            winRate == null -> Theme.mutedInk
            winRate >= 0.7 -> Theme.success
            winRate >= 0.4 -> Theme.warning
            else -> Theme.failure
        }
        Text(wins, style = style, color = winColor, textAlign = TextAlign.End, modifier = Modifier.width(48.dp))
        Text(time, style = style, color = color, textAlign = TextAlign.End, modifier = Modifier.width(52.dp))
    }
}
