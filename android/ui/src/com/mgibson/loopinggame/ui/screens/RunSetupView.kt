package com.mgibson.loopinggame.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.Timer
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.HighScoreStore
import com.mgibson.loopinggame.core.RunMode
import com.mgibson.loopinggame.core.RunModeStore
import com.mgibson.loopinggame.core.RunStyle
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.Theme

/** The Play menu, as a sheet from the bottom: one row per run mode, each with its best score. */
@Composable
fun RunSetupSheet(onDismiss: () -> Unit, onStart: (RunMode) -> Unit) {
    // Like an iOS sheet: the page dims, and in dark mode the sheet is a shade lighter than the page.
    val scrim = Color.Black.copy(alpha = if (Theme.isDark) 0.6f else 0.35f)
    Box(Modifier.fillMaxSize().background(scrim).clickableNoRipple(onDismiss), contentAlignment = Alignment.BottomCenter) {
        Column(
            Modifier.fillMaxWidth()
                .background(Theme.dynamic(Theme.background, Color(0xFF1C1C1E)), RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp))
                .clickableNoRipple {}
                .padding(start = 24.dp, end = 24.dp, top = 12.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Box(Modifier.size(36.dp, 5.dp).background(Theme.surfaceStrong, RoundedCornerShape(50)))
            Spacer(Modifier.size(4.dp))
            for (mode in RunMode.all) {
                val best = HighScoreStore.best(mode)
                MenuRow(if (mode.style == RunStyle.TIMED) Icons.Filled.Timer else Icons.Filled.Favorite, mode.title, onClick = {
                    RunModeStore.last = mode
                    onStart(mode)
                }) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        Icon(Icons.Filled.LocalFireDepartment, null, tint = Theme.warning, modifier = Modifier.size(18.dp))
                        Text("$best", style = AppFont.headline, fontWeight = FontWeight.Bold, color = Theme.warning)
                    }
                }
            }
        }
    }
}

/** One choice in a menu: a symbol, a title and an optional detail on the right. */
@Composable
fun MenuRow(icon: ImageVector, title: String, onClick: () -> Unit, trailing: @Composable () -> Unit = {}) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 60.dp)
            .background(Theme.dynamic(Theme.surface, Color(0xFF2C2C2E)), RoundedCornerShape(Theme.cornerRadius))
            .clickableNoRipple(onClick).padding(horizontal = 18.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(Modifier.width(28.dp), contentAlignment = Alignment.Center) { Icon(icon, null, tint = Theme.ink, modifier = Modifier.size(24.dp)) }
        Text(title, style = AppFont.title3, fontWeight = AppFont.heavy, color = Theme.ink, modifier = Modifier.weight(1f))
        trailing()
    }
}
