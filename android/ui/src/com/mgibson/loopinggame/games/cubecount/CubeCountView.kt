package com.mgibson.loopinggame.games.cubecount

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Rect
import com.mgibson.loopinggame.core.Vec2
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.NumberPad
import com.mgibson.loopinggame.ui.components.PadTokenView
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.max
import kotlin.math.min

@Composable
fun CubeCountView(ctx: MiniGameContext) {
    val game = rememberModel { CubeCountModel(CubeCountGenerator.generate(ctx.difficulty, ctx.makeRNG())) }
    val model = game.model

    LaunchedEffect(model.outcome) {
        when (model.outcome) {
            CubeCountModel.Outcome.WON -> ctx.finish(MiniGameResult.SUCCESS)
            CubeCountModel.Outcome.LOST -> ctx.finish(MiniGameResult.FAILURE)
            CubeCountModel.Outcome.PLAYING -> Unit
        }
    }

    MiniGameScaffold("Count the cubes") {
        Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            CubeCountCanvas(model.puzzle, Modifier.fillMaxWidth().weight(1f))
            Row(
                Modifier.fillMaxWidth().height(40.dp),
                horizontalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterHorizontally),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                val color = if (model.outcome == CubeCountModel.Outcome.LOST) Theme.failure else Theme.ink
                for (token in model.entry) PadTokenView(token, 34f, color)
            }
            Box(Modifier.heightIn(max = 250.dp)) {
                NumberPad(
                    model.entry,
                    showsConfirm = false,
                    showsDelete = false,
                    showsDisplay = false,
                    onKey = { token -> game.update { press(token) } },
                )
                // Locked once the count is in.
                if (model.outcome != CubeCountModel.Outcome.PLAYING) {
                    Box(Modifier.matchParentSize().pointerInput(Unit) {
                        awaitPointerEventScope { while (true) awaitPointerEvent().changes.forEach { it.consume() } }
                    })
                }
            }
        }
    }
}

/** Thickness of the floor tile, in cube edges. */
private const val SLAB = 0.22

/** Draws the cube pile with the painter's algorithm: a floor tile, then exposed faces back to front. */
@Composable
private fun CubeCountCanvas(puzzle: CubeCountPuzzle, modifier: Modifier) {
    val layout = remember(puzzle) {
        val exposed = CubeIso.exposedFaces(puzzle)
        // The faces and floor, plus the tile's thickness below the front corner.
        val base = CubeIso.bounds(puzzle, exposed)
        val n = puzzle.size.toDouble()
        val lowest = CubeIso.project(n, n, -SLAB).y
        exposed to Rect(base.minX, base.minY, base.width, max(base.maxY, lowest) - base.minY)
    }
    Canvas(modifier) { drawPile(puzzle, layout.first, layout.second) }
}

private fun DrawScope.drawPile(puzzle: CubeCountPuzzle, faces: List<CubeIso.FaceRef>, bounds: Rect) {
    if (bounds.width <= 0 || bounds.height <= 0) return
    val scale = min(size.width / bounds.width, size.height / bounds.height) * 0.94
    val offsetX = (size.width - bounds.width * scale) / 2 - bounds.minX * scale
    val offsetY = (size.height - bounds.height * scale) / 2 - bounds.minY * scale
    fun screen(p: Vec2) = Offset((p.x * scale + offsetX).toFloat(), (p.y * scale + offsetY).toFloat())
    fun project(x: Double, y: Double, z: Double) = screen(CubeIso.project(x, y, z))
    fun polygon(points: List<Offset>) = Path().apply {
        moveTo(points[0].x, points[0].y)
        for (p in points.drop(1)) lineTo(p.x, p.y)
        close()
    }

    // Floor: a flat tile with a faint cell grid.
    val n = puzzle.size.toDouble()
    drawPath(polygon(listOf(project(0.0, 0.0, 0.0), project(n, 0.0, 0.0), project(n, n, 0.0), project(0.0, n, 0.0))), Theme.surfaceStrong)
    val gridColor = Theme.mutedInk.copy(alpha = Theme.mutedInk.alpha * 0.25f)
    for (i in 0..puzzle.size) {
        val t = i.toDouble()
        drawLine(gridColor, project(t, 0.0, 0.0), project(t, n, 0.0), 0.75f * density)
        drawLine(gridColor, project(0.0, t, 0.0), project(n, t, 0.0), 0.75f * density)
    }

    // Cubes: three flat tints of the accent, one per face direction, with background-coloured edges.
    val edge = Stroke(max(1f * density, (scale * 0.04).toFloat()), join = StrokeJoin.Round)
    val background = Theme.background
    val accent = Theme.accent
    for (face in faces) {
        val path = polygon(CubeIso.polygon(face).map { screen(it) })
        val strength = when (face.face) {
            CubeIso.Face.TOP -> 0.35f
            CubeIso.Face.LEFT -> 0.7f
            CubeIso.Face.RIGHT -> 1.0f
        }
        drawPath(path, background)
        drawPath(path, accent.copy(alpha = strength))
        drawPath(path, background, style = edge)
    }
}
