package com.mgibson.loopinggame.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.KeyboardArrowLeft
import androidx.compose.material.icons.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.SwapHoriz
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.abs

/**
 * A horizontal slider that steers something left and right. The thumb follows the finger and stays
 * where it's left. `value` is 0 (left) ... 1 (right). `thumb` is the thumb's diameter, the same in
 * every game that steers with a slider.
 */
@Composable
fun SteerSlider(
    value: Double,
    modifier: Modifier = Modifier,
    symbol: ImageVector = Icons.Filled.SwapHoriz,
    thumb: Dp = STEER_THUMB,
    onSteer: (Double) -> Unit,
) {
    val steer by rememberUpdatedState(onSteer)
    val currentValue by rememberUpdatedState(value)
    BoxWithConstraints(modifier.fillMaxWidth().height(thumb + 8.dp)) {
        val density = LocalDensity.current
        val thumbPx = with(density) { thumb.toPx() }
        val widthPx = with(density) { maxWidth.toPx() }
        val usable = maxOf(widthPx - thumbPx, 1f)
        val thumbX = thumbPx / 2 + value.coerceIn(0.0, 1.0).toFloat() * usable
        Box(
            Modifier
                .fillMaxWidth()
                .height(thumb + 8.dp)
                .pointerInput(usable) {
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        down.consume()
                        // Thumb centre minus the touch's start x, so grabbing the thumb off-centre doesn't jump it.
                        val currentThumbX = thumbPx / 2 + currentValue.coerceIn(0.0, 1.0).toFloat() * usable
                        val offset = currentThumbX - down.position.x
                        val grab = if (abs(offset) <= thumbPx / 2 + 8.dp.toPx()) offset else 0f
                        fun report(x: Float) = steer(((x + grab - thumbPx / 2) / usable).toDouble().coerceIn(0.0, 1.0))
                        report(down.position.x)
                        while (true) {
                            val event = awaitPointerEvent()
                            val pointer = event.changes.firstOrNull { it.id == down.id } ?: break
                            pointer.consume()
                            if (!pointer.pressed) break
                            report(pointer.position.x)
                        }
                    }
                },
        ) {
            Box(
                Modifier
                    .align(Alignment.Center)
                    .padding(horizontal = thumb / 2 - 6.dp)
                    .fillMaxWidth()
                    .height(12.dp)
                    .background(Theme.surfaceStrong, RoundedCornerShape(50)),
            )
            val muted = Theme.mutedInk.copy(alpha = Theme.mutedInk.alpha * 0.6f)
            Icon(Icons.Filled.KeyboardArrowLeft, null, tint = muted, modifier = Modifier.align(Alignment.CenterStart))
            Icon(Icons.Filled.KeyboardArrowRight, null, tint = muted, modifier = Modifier.align(Alignment.CenterEnd))
            Box(
                Modifier
                    .align(Alignment.CenterStart)
                    .offset(x = with(density) { (thumbX - thumbPx / 2).toDp() })
                    .size(thumb)
                    .background(Theme.ink, CircleShape),
                contentAlignment = Alignment.Center,
            ) {
                Icon(symbol, null, tint = Theme.background, modifier = Modifier.size(thumb / 2))
            }
        }
    }
}

/** The thumb's diameter in every game that steers with a slider (Slalom, Bricks, Spaceship Defense). */
val STEER_THUMB = 68.dp
