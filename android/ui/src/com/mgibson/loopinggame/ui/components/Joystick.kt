package com.mgibson.loopinggame.ui.components

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowLeft
import androidx.compose.material.icons.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import kotlinx.coroutines.launch

/**
 * Arcade-style vertical stick. Drag up/down to set the value in -1...1 (up is positive); it springs
 * back to 0 when released.
 */
@Composable
fun VerticalJoystick(value: Double, onValueChange: (Double) -> Unit, height: Dp = 170.dp, width: Dp = 64.dp) {
    Joystick(value, onValueChange, vertical = true, length = height, thickness = width)
}

/**
 * The horizontal twin of [VerticalJoystick]: drag left/right to set the value in -1...1 (right is
 * positive); it springs back to 0 when released.
 */
@Composable
fun HorizontalJoystick(value: Double, onValueChange: (Double) -> Unit, width: Dp = 170.dp, height: Dp = 64.dp) {
    Joystick(value, onValueChange, vertical = false, length = width, thickness = height)
}

@Composable
private fun Joystick(value: Double, onValueChange: (Double) -> Unit, vertical: Boolean, length: Dp, thickness: Dp) {
    val travel = (length - thickness) / 2
    val travelPx = with(LocalDensity.current) { travel.toPx() }
    val change by rememberUpdatedState(onValueChange)
    val scope = rememberCoroutineScope()
    val springBack = remember { Animatable(0f) }
    val shape = RoundedCornerShape(50)
    Box(
        Modifier
            .size(if (vertical) thickness else length, if (vertical) length else thickness)
            .background(Theme.surface, shape)
            .border(2.dp, Theme.surfaceStrong, shape)
            .pointerInput(travelPx) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    down.consume()
                    scope.launch { springBack.stop() }
                    Haptics.tap()
                    val start = down.position
                    while (true) {
                        val event = awaitPointerEvent()
                        val pointer = event.changes.firstOrNull { it.id == down.id } ?: break
                        pointer.consume()
                        if (!pointer.pressed) break
                        val delta = pointer.position - start
                        val raw = if (vertical) -delta.y / travelPx else delta.x / travelPx
                        change(raw.toDouble().coerceIn(-1.0, 1.0))
                    }
                    // Springs back to the middle.
                    scope.launch {
                        springBack.snapTo(1f)
                        val from = latestValue
                        springBack.animateTo(0f, spring(stiffness = 600f)) { change(from * this.value) }
                    }
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        latestValue = value
        val muted = Theme.mutedInk
        if (vertical) {
            Icon(Icons.Filled.KeyboardArrowUp, null, tint = muted, modifier = Modifier.align(Alignment.TopCenter).offset(y = 4.dp))
            Icon(Icons.Filled.KeyboardArrowDown, null, tint = muted, modifier = Modifier.align(Alignment.BottomCenter).offset(y = (-4).dp))
        } else {
            Icon(Icons.Filled.KeyboardArrowLeft, null, tint = muted, modifier = Modifier.align(Alignment.CenterStart).offset(x = 4.dp))
            Icon(Icons.Filled.KeyboardArrowRight, null, tint = muted, modifier = Modifier.align(Alignment.CenterEnd).offset(x = (-4).dp))
        }
        val knobOffset = travel * value.toFloat()
        Box(
            Modifier
                .offset(x = if (vertical) 0.dp else knobOffset, y = if (vertical) -knobOffset else 0.dp)
                .size(thickness - 8.dp)
                .background(Theme.accent, CircleShape),
        )
    }
}

/** The value last drawn, for the spring back to start from. One stick is touched at a time. */
private var latestValue = 0.0
