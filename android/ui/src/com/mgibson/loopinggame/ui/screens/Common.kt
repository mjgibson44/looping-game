package com.mgibson.loopinggame.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.ui.components.Theme

/** A click with no ripple, for flat buttons that show their own pressed state (or none). */
fun Modifier.clickableNoRipple(onClick: () -> Unit): Modifier = composed {
    clickable(remember { MutableInteractionSource() }, indication = null, role = Role.Button, onClick = onClick)
}

/**
 * Hooks the system Back button (Android) to `onBack` while `enabled`. The Android app provides
 * `BackHandler`; the desktop build has no Back button.
 */
val LocalBackHandler = compositionLocalOf<@Composable (enabled: Boolean, onBack: () -> Unit) -> Unit> { { _, _ -> } }

@Composable
fun BackHandler(enabled: Boolean = true, onBack: () -> Unit) {
    LocalBackHandler.current(enabled, onBack)
}

/** Opens the system's share sheet with a line of text. The Android app provides it; null hides sharing. */
val LocalShare = compositionLocalOf<((String) -> Unit)?> { null }

/** A round close button for screens that cover the page (Stats, Practice). */
@Composable
fun CloseButton(modifier: Modifier = Modifier, onClick: () -> Unit) {
    Box(modifier.size(36.dp).background(Theme.surface, CircleShape).clickableNoRipple(onClick), contentAlignment = Alignment.Center) {
        Icon(Icons.Filled.Close, "Close", tint = Theme.ink, modifier = Modifier.size(18.dp))
    }
}
