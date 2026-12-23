package com.mgibson.loopinggame.games.numberorder

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGameEdgeToEdge
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlinx.coroutines.delay

@Composable
fun NumberOrderView(ctx: MiniGameContext) {
    val game = rememberModel { NumberOrderModel(NumberOrderGenerator.make(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val measurer = rememberTextMeasurer()

    GameLoop(running = model.outcome == NumberOrderModel.Outcome.PLAYING) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == NumberOrderModel.Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (outcome == NumberOrderModel.Outcome.LOST) Haptics.thud()
        delay(if (outcome == NumberOrderModel.Outcome.LOST) 450 else 150)
        ctx.finish(if (outcome == NumberOrderModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold(if (model.puzzle.ascending) "Smallest to largest" else "Largest to smallest") {
        Column(
            Modifier.fillMaxSize(),
            verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Progress(game, Modifier.miniGamePlayArea())
            // No card: the numbers spread over all the space left, out to the screen's sides and down to
            // the bottom.
            Canvas(
                Modifier
                    .weight(1f)
                    .miniGameEdgeToEdge()
                    .fillMaxWidth()
                    .pointerInput(Unit) {
                        detectTapGestures { location ->
                            val scaleX = size.width / NumberOrderPuzzle.WIDTH
                            val scaleY = size.height / NumberOrderPuzzle.HEIGHT
                            Haptics.tap()
                            game.update { tap(location.x / scaleX, location.y / scaleY) }
                        }
                    },
            ) { drawField(game.model, measurer) }
        }
    }
}

/** The numbers tapped so far, in order, with a slot for each one still to go. */
@Composable
private fun Progress(game: ModelState<NumberOrderModel>, modifier: Modifier) {
    val model = game.model
    Row(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for (index in 0 until model.puzzle.count) {
            // Filled slots turn ink with the number; the next slot to fill is tinted with the accent.
            val isFilled = index < model.tapped.size
            val isNext = index == model.tapped.size && model.outcome == NumberOrderModel.Outcome.PLAYING
            val fill = if (isFilled) Theme.success else if (isNext) Theme.accent.copy(alpha = 0.25f) else Theme.surfaceStrong
            Box(
                Modifier.weight(1f).height(32.dp).background(fill, RoundedCornerShape(8.dp)).padding(horizontal = 2.dp),
                contentAlignment = Alignment.Center,
            ) {
                if (isFilled) {
                    val text = model.items[model.tapped[index]].value.text
                    Text(
                        text,
                        fontSize = if (text.length > 4) 11.sp else 15.sp,
                        fontWeight = FontWeight.Bold,
                        color = Theme.background,
                        maxLines = 1,
                        overflow = TextOverflow.Clip,
                    )
                }
            }
        }
    }
}

// Drawing

/**
 * The puzzle's field stretched over the whole space: positions scale on each axis separately, so the
 * numbers spread out to fill it, while the shapes keep the smaller scale and stay round. Items sit at
 * least a radius from the field's edges, so no shape is ever cut off.
 */
private fun DrawScope.drawField(model: NumberOrderModel, measurer: TextMeasurer) {
    if (size.width <= 0 || size.height <= 0) return
    val scaleX = size.width / NumberOrderPuzzle.WIDTH
    val scaleY = size.height / NumberOrderPuzzle.HEIGHT
    val shapeScale = min(scaleX, scaleY)

    for (item in model.items) {
        var pop = 0.0
        val tappedAt = item.tappedAt
        if (tappedAt != null) {
            pop = (model.time - tappedAt) / NumberOrderModel.POP_DURATION
            if (pop >= 1) continue
        }
        val center = Offset((item.x * scaleX).toFloat(), (item.y * scaleY).toFloat())
        val r = (NumberOrderPuzzle.RADIUS * shapeScale * (1 + 0.3 * pop)).toFloat()
        // Numbers to read are ink; a correct tap turns vermillion as it fades, a wrong one red.
        val fill = when {
            item.id == model.wrongItem -> Theme.failure
            item.tappedAt != null -> Theme.accent
            else -> Theme.ink
        }
        val alpha = (1 - pop).toFloat().coerceIn(0f, 1f)
        drawPath(shapePath(item.shape, center, r), fill.copy(alpha = fill.alpha * alpha))
        drawLabel(item.value, measurer, center, r, alpha)
    }
}

private fun DrawScope.drawLabel(value: NumberOrderValue, measurer: TextMeasurer, center: Offset, r: Float, alpha: Float) {
    val color = Theme.background.copy(alpha = alpha)
    fun label(string: String, sizePx: Float, at: Offset) {
        val style = TextStyle(fontSize = (sizePx / density / fontScale).sp, fontWeight = FontWeight.ExtraBold, color = color)
        val layout = measurer.measure(string, style)
        drawText(layout, topLeft = Offset(at.x - layout.size.width / 2f, at.y - layout.size.height / 2f))
    }
    if (value.style == NumberOrderValue.Style.FRACTION) {
        // Stacked: numerator over a bar over the denominator, with the sign to the left.
        val size = r * 0.48f
        val offsetX = if (value.isNegative) r * 0.14f else 0f
        val x = center.x + offsetX
        label("${abs(value.numerator)}", size, Offset(x, center.y - r * 0.3f))
        label("${value.denominator}", size, Offset(x, center.y + r * 0.32f))
        drawLine(color, Offset(x - r * 0.28f, center.y), Offset(x + r * 0.28f, center.y),
            strokeWidth = max(2f * density, r * 0.07f), cap = StrokeCap.Round)
        if (value.isNegative) label("−", size, Offset(x - r * 0.52f, center.y))
    } else {
        val text = value.text
        val size = r * when {
            text.length <= 2 -> 0.8f
            text.length == 3 -> 0.64f
            else -> 0.52f
        }
        label(text, size, center)
    }
}

/** Circle, rounded square, hexagon or pill, all sized to sit inside the collision circle. */
private fun shapePath(index: Int, c: Offset, r: Float): Path = Path().apply {
    when (index % NumberOrderPuzzle.SHAPE_COUNT) {
        0 -> addOval(androidx.compose.ui.geometry.Rect(c.x - r, c.y - r, c.x + r, c.y + r))
        1 -> {
            val side = r * 1.7f
            addRoundRect(androidx.compose.ui.geometry.RoundRect(
                androidx.compose.ui.geometry.Rect(Offset(c.x - side / 2, c.y - side / 2), Size(side, side)),
                CornerRadius(r * 0.3f),
            ))
        }
        2 -> {
            for (k in 0 until 6) {
                val a = k / 6.0 * 2 * Math.PI
                val px = c.x + r * cos(a).toFloat()
                val py = c.y + r * sin(a).toFloat()
                if (k == 0) moveTo(px, py) else lineTo(px, py)
            }
            close()
        }
        else -> addRoundRect(androidx.compose.ui.geometry.RoundRect(
            androidx.compose.ui.geometry.Rect(c.x - r, c.y - r * 0.72f, c.x + r, c.y + r * 0.72f),
            CornerRadius(r * 0.72f),
        ))
    }
}
