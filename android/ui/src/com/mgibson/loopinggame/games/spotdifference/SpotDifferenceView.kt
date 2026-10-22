package com.mgibson.loopinggame.games.spotdifference

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.games.spotdifference.SpotDifferenceModel.Outcome
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.min

/**
 * Four ring colours, chosen to stay far apart with any common colour blindness and in both
 * appearances: ink plus vermillion, sky blue and a deep yellow from the Okabe–Ito set. There is no
 * red/green pair, the three colours sit on the blue/orange/yellow axes that every kind of colour
 * vision keeps apart, and each colour has its own brightness. Ink is black in light mode and white
 * in dark mode, so the yellow is deepened to stay clearly darker than white there.
 */
internal object SpotDifferencePalette {
    val colors: List<Color>
        get() = listOf(
            Theme.ink,
            Theme.dynamic(Color(0.84f, 0.37f, 0.0f), Color(0.92f, 0.42f, 0.06f)),
            Theme.dynamic(Color(0.30f, 0.66f, 0.88f), Color(0.34f, 0.71f, 0.91f)),
            Theme.dynamic(Color(0.92f, 0.76f, 0.10f), Color(0.90f, 0.72f, 0.08f)),
        ).also { check(it.size == SpotDifferenceGenerator.PALETTE_SIZE) }
}

/** A combo's concentric rings, filling a square of this size. */
@Composable
private fun SpotDifferenceRings(combo: SpotDifferenceCombo, modifier: Modifier) {
    val palette = SpotDifferencePalette.colors
    val gap = Theme.background
    Canvas(modifier) {
        val side = min(size.width, size.height)
        val count = combo.rings.size
        val center = Offset(size.width / 2, size.height / 2)
        val line = 1.5.dp.toPx()
        // Outermost first; each ring is an equal step smaller (3 rings: 1, 0.67, 0.33).
        for ((index, color) in combo.rings.withIndex()) {
            val radius = side * (count - index) / count / 2
            drawCircle(palette[color], radius, center)
            // A thin gap between rings, so each ring's edge reads without relying on colour.
            drawCircle(gap, radius - line / 2, center, style = Stroke(line))
        }
    }
}

@Composable
fun SpotDifferenceView(ctx: MiniGameContext) {
    val game = rememberModel { SpotDifferenceModel(SpotDifferenceGenerator.make(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model

    LaunchedEffect(model.outcome) {
        if (reported.value) return@LaunchedEffect
        when (model.outcome) {
            Outcome.PLAYING -> return@LaunchedEffect
            Outcome.WON -> { reported.value = true; ctx.finish(MiniGameResult.SUCCESS) }
            Outcome.LOST -> { reported.value = true; ctx.finish(MiniGameResult.FAILURE) }
        }
    }

    MiniGameScaffold("Find the match") {
        Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
            // The combo to find, on its own flat card.
            Box(
                Modifier
                    .background(Theme.surface, RoundedCornerShape(Theme.cornerRadius))
                    .padding(horizontal = 24.dp)
                    .size(80.dp)
                    .semantics { contentDescription = "Target" },
                contentAlignment = Alignment.Center,
            ) { SpotDifferenceRings(model.puzzle.target, Modifier.size(64.dp)) }

            BoxWithConstraints(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.TopCenter) {
                val columns = model.puzzle.columns
                val rows = model.puzzle.rows
                val spacing = if (columns <= 5) 8.dp else 4.dp
                val cell = min(
                    ((maxWidth - spacing * (columns - 1)) / columns).value,
                    ((maxHeight - spacing * (rows - 1)) / rows).value,
                ).dp
                val surface = Theme.surface
                Column(
                    Modifier.drawBehind {
                        // The play area behind the board, spilling a few points into the margins so the cells keep their size.
                        val spill = 6.dp.toPx()
                        drawRoundRect(
                            surface,
                            Offset(-spill, -spill),
                            Size(size.width + spill * 2, size.height + spill * 2),
                            CornerRadius(Theme.cornerRadius.toPx()),
                        )
                    },
                    verticalArrangement = Arrangement.spacedBy(spacing),
                ) {
                    for (row in 0 until rows) {
                        Row(horizontalArrangement = Arrangement.spacedBy(spacing)) {
                            for (column in 0 until columns) {
                                Cell(game, row * columns + column, cell) {
                                    Haptics.tap()
                                    game.update { tap(it) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Cell(game: ModelState<SpotDifferenceModel>, index: Int, size: Dp, onTap: (Int) -> Unit) {
    val model = game.model
    val isTapped = model.tappedIndex == index
    val fill = if (isTapped) {
        (if (model.outcome == Outcome.WON) Theme.success else Theme.failure).copy(alpha = 0.4f)
    } else {
        Theme.surfaceStrong
    }
    Box(
        Modifier
            .size(size)
            .background(fill, RoundedCornerShape(7.dp))
            .clickable(remember { MutableInteractionSource() }, indication = null) { onTap(index) }
            .padding(size * 0.08f),
        contentAlignment = Alignment.Center,
    ) { SpotDifferenceRings(model.puzzle.cells[index], Modifier.fillMaxSize()) }
}
