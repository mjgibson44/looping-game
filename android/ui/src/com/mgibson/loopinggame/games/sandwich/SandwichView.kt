package com.mgibson.loopinggame.games.sandwich

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.TouchApp
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.games.sandwich.SandwichArt.drawLayer
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.min
import kotlinx.coroutines.delay

@Composable
fun SandwichView(ctx: MiniGameContext) {
    val game = rememberModel { SandwichModel(SandwichGenerator.make(ctx.difficulty, ctx.makeRNG()), ctx.rules.untimedStudy) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val isStudying = model.phase == SandwichModel.Phase.STUDYING

    GameLoop(running = isStudying) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == SandwichModel.Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (outcome == SandwichModel.Outcome.LOST) Haptics.thud()
        delay(if (outcome == SandwichModel.Outcome.LOST) 450 else 250)
        ctx.finish(if (outcome == SandwichModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold(if (isStudying) "Memorize the sandwich" else "Rebuild it") {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Canvas(
                Modifier
                    .fillMaxWidth()
                    .weight(1f),
            ) { drawStack(game.model) }
            StudyControls(isStudying, showsBar = !ctx.rules.untimedStudy, model.studyRemainingFraction.toFloat()) {
                Haptics.tap()
                game.update { startEarly() }
            }
            IngredientGrid(game, isStudying)
        }
    }
}

/** The whole sandwich while studying; the player's stack while building. */
private fun DrawScope.drawStack(model: SandwichModel) {
    val layers = mutableListOf<SandwichArt.Layer>(SandwichArt.Layer.BottomBun)
    if (model.phase == SandwichModel.Phase.STUDYING) {
        model.puzzle.layers.mapTo(layers) { SandwichArt.Layer.Filling(it) }
        layers.add(SandwichArt.Layer.TopBun)
    } else {
        model.built.mapTo(layers) { SandwichArt.Layer.Filling(it) }
        model.wrong?.let { layers.add(SandwichArt.Layer.Filling(it)) }
        if (model.outcome == SandwichModel.Outcome.WON) layers.add(SandwichArt.Layer.TopBun)
    }
    val wrongIndex = if (model.wrong == null) null else layers.size - 1
    val maxThickness = SandwichIngredient.entries.maxOf { SandwichArt.thickness(SandwichArt.Layer.Filling(it)) }

    // Size the layers so the tallest possible sandwich for this round fits.
    // Bottom and top bun, the fillings at their thickest, and a little headroom.
    val slots = 3f + model.puzzle.layers.size * maxThickness
    val unit = min(size.height / slots, size.width * 0.12f)
    val width = min(size.width * 0.75f, unit * 9)
    var y = size.height - unit * 0.3f
    for ((index, layer) in layers.withIndex()) {
        val h = unit * SandwichArt.thickness(layer)
        // Fillings sit slightly into the layer below so the stack looks squashed together.
        y -= h * 0.92f
        val rect = Rect((size.width - width) / 2, y, (size.width + width) / 2, y + h)
        if (index == wrongIndex) {
            // The wrong ingredient lands askew.
            translate(width * 0.12f, 0f) {
                rotate(8f, pivot = Offset(size.width / 2, y + h / 2)) { drawLayer(layer, rect) }
            }
        } else {
            drawLayer(layer, rect)
        }
    }
}

@Composable
private fun StudyControls(isStudying: Boolean, showsBar: Boolean, remaining: Float, onStart: () -> Unit) {
    Column(Modifier.alpha(if (isStudying) 1f else 0f), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        // With no time limit there's nothing to count down, but the bar keeps its space.
        BoxWithConstraints(Modifier.fillMaxWidth().height(4.dp).alpha(if (showsBar) 1f else 0f).background(Theme.surfaceStrong, RoundedCornerShape(50))) {
            Box(Modifier.fillMaxHeight().width(maxWidth * remaining).background(Theme.accent, RoundedCornerShape(50)))
        }
        // iOS's bordered button: an accent label on a light accent tint.
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 40.dp)
                .background(Theme.accent.copy(alpha = 0.15f), RoundedCornerShape(10.dp))
                .clickable(remember { MutableInteractionSource() }, indication = null, enabled = isStudying, onClick = onStart)
                .padding(vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(Icons.Filled.TouchApp, null, tint = Theme.accent, modifier = Modifier.size(20.dp))
            Text("Start building", style = AppFont.headline, color = Theme.accent)
        }
    }
}

@Composable
private fun IngredientGrid(game: ModelState<SandwichModel>, isStudying: Boolean) {
    val model = game.model
    val enabled = !isStudying && model.outcome == SandwichModel.Outcome.PLAYING
    val alpha by animateFloatAsState(if (isStudying) 0.35f else 1f, tween(200), label = "grid")
    Column(Modifier.alpha(alpha), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        for (row in model.puzzle.grid.chunked(SandwichPuzzle.COLUMNS)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                for (ingredient in row) {
                    IngredientTile(ingredient, model.wrong == ingredient, enabled, Modifier.weight(1f)) {
                        Haptics.tap()
                        game.update { tap(ingredient) }
                    }
                }
            }
        }
    }
}

@Composable
private fun IngredientTile(ingredient: SandwichIngredient, isWrong: Boolean, enabled: Boolean, modifier: Modifier, onTap: () -> Unit) {
    Column(
        modifier
            .background(if (isWrong) Theme.failure.copy(alpha = 0.25f) else Theme.surface, RoundedCornerShape(Theme.cornerRadius))
            .clickable(remember { MutableInteractionSource() }, indication = null, enabled = enabled, onClick = onTap)
            .padding(vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Canvas(Modifier.fillMaxWidth().height(34.dp)) {
            // Chunkier than in the stack, so the details read at tile size.
            val layer = SandwichArt.Layer.Filling(ingredient)
            val h = min(size.height / 1.25f, size.width * 0.2f) * SandwichArt.thickness(layer)
            val w = size.width * 0.82f
            drawLayer(layer, Rect((size.width - w) / 2, (size.height - h) / 2, (size.width + w) / 2, (size.height + h) / 2))
        }
        Text(ingredient.title, style = AppFont.caption, fontWeight = FontWeight.SemiBold, color = Theme.ink)
    }
}
