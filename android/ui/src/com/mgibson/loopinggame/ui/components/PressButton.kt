package com.mgibson.loopinggame.ui.components

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

/**
 * Large game button that fires on touch-down (not release), so timing games feel precise. `onRelease`
 * lets a button be held. A game with a single button sets `fillsHeight` and gives its board the space
 * it needs first, so the button grows into any spare height. `iconOnly` shows only the symbol, larger;
 * the title is still the button's spoken label.
 */
@Composable
fun PressButton(
    title: String,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    tint: Color = Theme.accent,
    isEnabled: Boolean = true,
    fillsHeight: Boolean = false,
    iconOnly: Boolean = false,
    onRelease: (() -> Unit)? = null,
    onPress: () -> Unit,
) {
    var isPressed by remember { mutableStateOf(false) }
    val enabled by rememberUpdatedState(isEnabled)
    val press by rememberUpdatedState(onPress)
    val release by rememberUpdatedState(onRelease)
    val scale by animateFloatAsState(
        if (isPressed) 0.96f else 1f,
        spring(dampingRatio = 0.6f, stiffness = Spring.StiffnessMediumLow * 4),
        label = "press",
    )
    val shape = RoundedCornerShape(Theme.cornerRadius)
    Box(
        modifier
            .fillMaxWidth()
            .heightIn(min = MIN_HEIGHT)
            .then(if (fillsHeight) Modifier.fillMaxHeight() else Modifier)
            .scale(scale)
            .alpha(if (isEnabled) (if (isPressed) 0.8f else 1f) else 0.35f)
            .background(tint, shape)
            // Raw pointer events: fires the moment a finger lands, and releases when the last one lifts
            // (even if it slid off the button).
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    down.consume()
                    if (!enabled || isPressed) return@awaitEachGesture
                    isPressed = true
                    press()
                    Haptics.tap()
                    do {
                        val event = awaitPointerEvent()
                        event.changes.forEach { it.consume() }
                    } while (event.changes.any { it.pressed })
                    isPressed = false
                    release?.invoke()
                }
            }
            .semantics {
                role = Role.Button
                contentDescription = title
                onClick {
                    if (enabled) {
                        press()
                        release?.invoke()
                    }
                    true
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            if (icon != null) Icon(icon, null, tint = Theme.background, modifier = Modifier.size(if (iconOnly) 30.dp else 22.dp))
            if (title.isNotEmpty() && !iconOnly) Text(title, style = AppFont.title3, fontWeight = AppFont.heavy, color = Theme.background, maxLines = 1,
                overflow = TextOverflow.Ellipsis)
        }
    }
}

/** The smallest a [PressButton] gets. */
val MIN_HEIGHT = 64.dp

/** A row of buttons the whole game is played on (Road Crossing, Ledges) is framed to this height. */
val CONTROL_ROW_HEIGHT = 88.dp

private typealias Haptics = com.mgibson.loopinggame.core.Haptics
