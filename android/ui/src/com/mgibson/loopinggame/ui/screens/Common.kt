package com.mgibson.loopinggame.ui.screens

import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed

/** A click with no ripple, for flat buttons that show their own pressed state (or none). */
fun Modifier.clickableNoRipple(onClick: () -> Unit): Modifier = composed {
    clickable(remember { MutableInteractionSource() }, indication = null, onClick = onClick)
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
