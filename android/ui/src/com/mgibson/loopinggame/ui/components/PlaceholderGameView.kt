package com.mgibson.loopinggame.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult

/** Stand-in for a mini game that hasn't been built yet. */
@Composable
fun PlaceholderGameView(headline: String, ctx: MiniGameContext) {
    MiniGameScaffold(headline) {
        Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                Text("Coming soon", color = Theme.mutedInk)
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                PressButton("Lose", Modifier.weight(1f), tint = Theme.failure) { ctx.finish(MiniGameResult.FAILURE) }
                PressButton("Win", Modifier.weight(1f), tint = Theme.success) { ctx.finish(MiniGameResult.SUCCESS) }
            }
        }
    }
}
