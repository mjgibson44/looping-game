package com.mgibson.loopinggame.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.DailyChallenge
import com.mgibson.loopinggame.core.DailyDay
import com.mgibson.loopinggame.core.DailyKind
import com.mgibson.loopinggame.core.DailyStore
import com.mgibson.loopinggame.core.HighScoreStore
import com.mgibson.loopinggame.core.RunMode
import com.mgibson.loopinggame.core.RunModeStore
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.symbol
import kotlinx.coroutines.delay

/** The Solo menu: one row per run mode, each with its best score. */
@Composable
fun RunSetupSheet(onDismiss: () -> Unit, onStart: (RunMode) -> Unit) {
    MenuSheet(onDismiss) {
        for (mode in RunMode.all) {
            MenuRow(mode.style.symbol, mode.title, onClick = {
                RunModeStore.last = mode
                onStart(mode)
            }) { ScoreLabel(HighScoreStore.best(mode)) }
        }
    }
}

/** The Daily menu: today's four challenges, each with its score once it's been played (then it's greyed out). */
@Composable
fun DailySetupSheet(onDismiss: () -> Unit, onStart: (DailyChallenge) -> Unit) {
    val day = remember { DailyDay.today }
    var countdown by remember { mutableStateOf(DailyDay.countdown()) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(1000)
            countdown = DailyDay.countdown()
        }
    }
    MenuSheet(onDismiss) {
        Text("Today's challenges", style = AppFont.title3, fontWeight = AppFont.heavy, color = Theme.ink, modifier = Modifier.padding(bottom = 4.dp))
        for (kind in DailyKind.entries) {
            val challenge = DailyChallenge(kind, day)
            val today = DailyStore.record(challenge)
            val left = DailyStore.triesLeft(challenge)
            MenuRow(
                kind.symbol,
                // The menu is already titled "Today's challenges", so no "Daily" here.
                "${kind.title} #${day.number}",
                modifier = Modifier.alpha(if (left > 0) 1f else 0.5f).semantics {
                    contentDescription = if (left > 0) challenge.title else "${challenge.title}, played, scored ${today.best}"
                },
                // The try is used when the run starts, so backing out of it doesn't give it back.
                onClick = { if (DailyStore.beginTry(challenge)) onStart(challenge) },
            ) { if (today.tries > 0) ScoreLabel(today.best) }
        }
        Text("New games in $countdown", style = AppFont.footnote, fontWeight = FontWeight.SemiBold, color = Theme.mutedInk)
    }
}

/** A sheet from the bottom, like an iOS one: the page dims behind it, and a tap there closes it. */
@Composable
private fun MenuSheet(onDismiss: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    val scrim = Color.Black.copy(alpha = if (Theme.isDark) 0.6f else 0.35f)
    Box(Modifier.fillMaxSize().background(scrim).clickableNoRipple(onDismiss), contentAlignment = Alignment.BottomCenter) {
        Column(
            Modifier.widthIn(max = 560.dp).fillMaxWidth()
                .background(Theme.background, RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp))
                .clickableNoRipple {}
                .padding(start = 24.dp, end = 24.dp, top = 12.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Box(Modifier.size(36.dp, 5.dp).background(Theme.surfaceStrong, RoundedCornerShape(50)))
            Spacer(Modifier.size(4.dp))
            content()
        }
    }
}

/** A flame and a score, on the right of a menu row. */
@Composable
private fun ScoreLabel(score: Int) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Icon(Icons.Filled.LocalFireDepartment, null, tint = Theme.highlight, modifier = Modifier.size(18.dp))
        Text("$score", style = AppFont.headline, fontWeight = FontWeight.Bold, color = Theme.highlight)
    }
}

/** One choice in a menu: a symbol, a title and an optional detail on the right. */
@Composable
fun MenuRow(icon: ImageVector, title: String, modifier: Modifier = Modifier, onClick: () -> Unit, trailing: @Composable () -> Unit = {}) {
    Row(
        modifier.fillMaxWidth().heightIn(min = 60.dp)
            .background(Theme.surface, RoundedCornerShape(Theme.cornerRadius))
            .clickableNoRipple(onClick).padding(horizontal = 18.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(Modifier.width(28.dp), contentAlignment = Alignment.Center) { Icon(icon, null, tint = Theme.ink, modifier = Modifier.size(24.dp)) }
        Text(title, style = AppFont.title3, fontWeight = AppFont.heavy, color = Theme.ink, maxLines = 1, softWrap = false, modifier = Modifier.weight(1f))
        trailing()
    }
}
