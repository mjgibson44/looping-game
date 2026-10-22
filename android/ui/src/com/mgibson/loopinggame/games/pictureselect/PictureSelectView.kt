package com.mgibson.loopinggame.games.pictureselect

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import androidx.compose.ui.unit.sp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel

private val SPACING = 10.dp

@Composable
fun PictureSelectView(ctx: MiniGameContext) {
    val game = rememberModel { PictureSelectModel(PictureSelectGenerator.make(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model

    LaunchedEffect(model.outcome) {
        if (reported.value) return@LaunchedEffect
        when (model.outcome) {
            PictureSelectModel.Outcome.PLAYING -> return@LaunchedEffect
            PictureSelectModel.Outcome.WON -> { reported.value = true; ctx.finish(MiniGameResult.SUCCESS) }
            PictureSelectModel.Outcome.LOST -> { reported.value = true; ctx.finish(MiniGameResult.FAILURE) }
        }
    }

    MiniGameScaffold(model.puzzle.rule.phrase) {
        BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            val columns = model.puzzle.columns
            // Tile indices split into rows; a short last row is centred.
            val rows = (0 until model.puzzle.tiles.size step columns).map { start ->
                (start until minOf(start + columns, model.puzzle.tiles.size)).toList()
            }
            val side = min(
                min((maxWidth - SPACING * (columns - 1)) / columns, (maxHeight - SPACING * (rows.size - 1)) / rows.size),
                150.dp,
            )
            Column(
                Modifier.miniGamePlayArea(),
                verticalArrangement = Arrangement.spacedBy(SPACING),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                for (row in rows) {
                    Row(horizontalArrangement = Arrangement.spacedBy(SPACING)) {
                        for (tile in row) Tile(game, tile, side)
                    }
                }
            }
        }
    }
}

/** A flat picture tile. Tinted green once picked, red when it was the wrong one. */
@Composable
private fun Tile(game: ModelState<PictureSelectModel>, tile: Int, side: Dp) {
    val model = game.model
    val item = model.puzzle.tiles[tile]
    val isSelected = tile in model.selected
    val isWrong = model.wrongTile == tile
    val fill = when {
        isWrong -> Theme.failure.copy(alpha = 0.35f)
        isSelected -> Theme.success.copy(alpha = 0.3f)
        else -> Theme.surfaceStrong
    }
    Box(
        Modifier
            .size(side)
            .background(fill, RoundedCornerShape(Theme.cornerRadius))
            .semantics { contentDescription = item.name; role = Role.Button }
            .pointerInput(tile) {
                detectTapGestures {
                    Haptics.tap()
                    game.update { tap(tile) }
                }
            },
    ) {
        Text(
            item.emoji,
            Modifier.align(Alignment.Center).padding(4.dp),
            fontSize = (side.value * 0.55f).sp,
            // Colour emoji ignore this; a monochrome fallback font (desktop) stays readable in dark mode.
            color = Theme.ink,
            textAlign = TextAlign.Center,
            maxLines = 1,
        )
        // A small green circle in the tile's corner, holding a checkmark or an order number.
        val number = if (model.puzzle.goal is PictureSelectPuzzle.Goal.Order) model.orderNumber(tile) else null
        if (number != null || isSelected) {
            Box(
                Modifier.align(Alignment.TopEnd).padding(6.dp).size(28.dp).background(Theme.success, CircleShape),
                contentAlignment = Alignment.Center,
            ) {
                if (number != null) {
                    Text("$number", style = AppFont.headline, fontWeight = AppFont.heavy, color = Color.White)
                } else {
                    Icon(Icons.Filled.Check, null, tint = Color.White, modifier = Modifier.size(18.dp))
                }
            }
        }
    }
}
