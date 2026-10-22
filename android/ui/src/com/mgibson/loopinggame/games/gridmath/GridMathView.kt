package com.mgibson.loopinggame.games.gridmath

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlinx.coroutines.delay
import kotlin.math.max
import kotlin.math.min

@Composable
fun GridMathView(ctx: MiniGameContext) {
    val game = rememberModel { GridMathModel(GridMathGenerator.generate(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model

    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == GridMathModel.Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (outcome == GridMathModel.Outcome.WON) {
            ctx.finish(MiniGameResult.SUCCESS)
            return@LaunchedEffect
        }
        Haptics.thud()
        // Long enough to see which tap couldn't be part of an answer.
        delay(700)
        ctx.finish(MiniGameResult.FAILURE)
    }

    MiniGameScaffold("Make the number") {
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val targetHeight = 96.dp
            val side = max(0f, min(maxWidth.value, (maxHeight - targetHeight - 16.dp).value)).dp
            Column(
                Modifier.fillMaxSize(),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically),
            ) {
                Box(Modifier.height(targetHeight).miniGamePlayArea(), contentAlignment = Alignment.Center) {
                    TargetBadge(model.puzzle.target)
                }
                Grid(game, side) { index ->
                    Haptics.tap()
                    game.update { toggle(index) }
                }
            }
        }
    }
}

/** The target number on a flat panel. */
@Composable
private fun TargetBadge(target: Int) {
    Row(
        Modifier
            .height(84.dp)
            .widthIn(min = 170.dp)
            .background(Theme.surface, RoundedCornerShape(Theme.cornerRadius))
            .padding(horizontal = 28.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text("=", style = TextStyle(fontSize = 32.sp, fontWeight = FontWeight.Bold), color = Theme.mutedInk)
        Text("$target", style = TextStyle(fontSize = 64.sp, fontWeight = FontWeight.ExtraBold), color = Theme.ink, maxLines = 1)
    }
}

@Composable
private fun Grid(game: ModelState<GridMathModel>, side: Dp, onTap: (Int) -> Unit) {
    // Read here, not passed in: the model is one mutable object, so a parameter would never look changed.
    val model = game.model
    val n = model.puzzle.size
    val spacing = if (n >= 4) 8.dp else 10.dp
    val cell = max(0f, ((side - spacing * (n - 1)) / n).value).dp
    Column(Modifier.size(side), verticalArrangement = Arrangement.spacedBy(spacing)) {
        for (row in 0 until n) {
            Row(horizontalArrangement = Arrangement.spacedBy(spacing)) {
                for (col in 0 until n) {
                    val index = row * n + col
                    Tile(
                        text = "${model.puzzle.values[index]}",
                        isSelected = index in model.selected,
                        isWrong = model.wrongCell == index,
                        size = cell,
                        enabled = model.outcome == GridMathModel.Outcome.PLAYING,
                    ) { onTap(index) }
                }
            }
        }
    }
}

/** A flat tile: empty until selected, then filled with the accent; red when it lost the round. */
@Composable
private fun Tile(text: String, isSelected: Boolean, isWrong: Boolean, size: Dp, enabled: Boolean, onTap: () -> Unit) {
    var pressed by remember { mutableStateOf(false) }
    val currentEnabled by rememberUpdatedState(enabled)
    val tap by rememberUpdatedState(onTap)
    // A quick squeeze while a finger is down.
    val scale by animateFloatAsState(
        if (pressed && enabled) 0.95f else 1f,
        spring(dampingRatio = 0.6f, stiffness = Spring.StiffnessMedium * 3),
        label = "squeeze",
    )
    val target = when {
        isWrong -> Theme.failure
        isSelected -> Theme.accent
        else -> Theme.surfaceStrong
    }
    val fill by animateColorAsState(target, tween(120), label = "fill")
    Box(
        Modifier
            .size(size)
            .scale(scale)
            .background(fill, RoundedCornerShape(Theme.cornerRadius))
            .pointerInput(Unit) {
                // Fires on release over the tile, like a SwiftUI Button.
                awaitEachGesture {
                    awaitFirstDown(requireUnconsumed = false)
                    pressed = true
                    val up = waitForUpOrCancellation()
                    pressed = false
                    if (up != null && currentEnabled) {
                        up.consume()
                        tap()
                    }
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        // Sized so two digits fit comfortably, even in a 4×4 grid on an SE.
        Text(
            text,
            style = TextStyle(fontSize = (size.value * 0.34f).sp, fontWeight = FontWeight.Bold),
            color = if (isSelected || isWrong) Color.White else Theme.ink,
            maxLines = 1,
        )
    }
}
