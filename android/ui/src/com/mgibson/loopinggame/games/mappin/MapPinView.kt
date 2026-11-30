package com.mgibson.loopinggame.games.mappin

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Place
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Vec2
import com.mgibson.loopinggame.games.mappin.MapPinModel.Outcome
import com.mgibson.loopinggame.games.mappin.MapPinModel.Phase
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MIN_HEIGHT
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import java.text.NumberFormat
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** A bullseye's bonus, in seconds. */
private const val BULLSEYE_SECONDS = 2.0
private val CAPTION_HEIGHT = 24.dp

@Composable
fun MapPinView(ctx: MiniGameContext) {
    val game = rememberModel { MapPinModel(MapPinGenerator.make(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val puzzle = model.puzzle

    GameLoop(running = model.phase == Phase.REVEALING && model.outcome == Outcome.PLAYING) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.phase) {
        if (model.phase != Phase.REVEALING) return@LaunchedEffect
        if (model.isHit && model.isBullseye && ctx.rules.bonuses) ctx.bonus(BULLSEYE_SECONDS)
    }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (ctx.rules.scored) ctx.score(model.quality)
        ctx.finish(if (outcome == Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    val headline = when (model.phase) {
        Phase.PLACING -> "Find ${puzzle.place.label}"
        Phase.REVEALING -> if (model.isHit) (if (model.isBullseye) "Spot on!" else "Close enough") else "Too far"
    }

    MiniGameScaffold(headline) {
        BoxWithConstraints {
            val spacing = 12.dp
            val aspect = puzzle.continent.aspect.toFloat()
            // The map takes what it needs first; the button fills the rest.
            val mapHeight = floor(min(
                (maxWidth / aspect).value,
                (maxHeight - CAPTION_HEIGHT - spacing * 2 - MIN_HEIGHT).value,
            )).dp
            Column(verticalArrangement = Arrangement.spacedBy(spacing)) {
                Column(
                    Modifier.fillMaxWidth(),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    MapBoard(game, Modifier.miniGamePlayArea().size(mapHeight * aspect, mapHeight))
                    Caption(game, ctx.rules.bonuses)
                }
                PressButton(
                    "Drop pin",
                    Modifier.weight(1f),
                    icon = Icons.Filled.Place,
                    isEnabled = model.phase == Phase.PLACING && model.pin != null,
                    fillsHeight = true,
                ) { game.update { confirm() } }
            }
        }
    }
}

/** "480 km" or "1,250 km". */
private fun km(km: Double): String {
    val rounded = if (km < 100) km.roundToInt() else (km / 10).roundToInt() * 10
    return "${NumberFormat.getIntegerInstance().format(rounded)} km"
}

/** The distance to land within, then how far off the pin was. */
@Composable
private fun Caption(game: ModelState<MapPinModel>, bonuses: Boolean) {
    val model = game.model
    val style = TextStyle(fontSize = 17.sp, fontWeight = AppFont.heavy, fontFeatureSettings = "tnum")
    Row(Modifier.height(CAPTION_HEIGHT), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        when (model.phase) {
            Phase.PLACING -> Text("Within ${km(model.puzzle.toleranceKm)}", style = style, color = Theme.mutedInk)
            Phase.REVEALING -> {
                val d = model.distanceKm ?: 0.0
                Text(
                    if (d == 0.0) "Inside ${model.puzzle.place.name}" else "${km(d)} away",
                    style = style,
                    color = if (model.isHit) Theme.ink else Theme.failure,
                )
                if (model.isBullseye && bonuses) {
                    Text("+${BULLSEYE_SECONDS.toInt()}", style = style, color = Theme.warning)
                }
            }
        }
    }
}

@Composable
private fun MapBoard(game: ModelState<MapPinModel>, modifier: Modifier) {
    val colors = MapColors(
        land = Theme.surfaceStrong, target = Theme.success, guide = Theme.mutedInk, pin = Theme.accent,
        miss = Theme.failure, background = Theme.background,
    )
    Canvas(
        modifier.pointerInput(Unit) {
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false)
                down.consume()
                fun move(p: Offset) {
                    if (size.width <= 0 || size.height <= 0) return
                    val first = game.model.pin == null
                    game.update { place(Vec2(p.x.toDouble() / size.width, p.y.toDouble() / size.height)) }
                    if (first && game.model.pin != null) Haptics.tap()
                }
                move(down.position)
                do {
                    val event = awaitPointerEvent()
                    event.changes.forEach {
                        if (it.pressed) move(it.position)
                        it.consume()
                    }
                } while (event.changes.any { it.pressed })
            }
        },
    ) { drawMap(game.model, colors) }
}

private class MapColors(
    val land: Color, val target: Color, val guide: Color, val pin: Color, val miss: Color, val background: Color,
)

private fun DrawScope.drawMap(model: MapPinModel, colors: MapColors) {
    val puzzle = model.puzzle
    val continent = puzzle.continent
    fun at(p: Vec2) = Offset((p.x * size.width).toFloat(), (p.y * size.height).toFloat())
    fun path(rings: List<List<Vec2>>) = Path().apply {
        for (ring in rings) {
            if (ring.size < 3) continue
            moveTo(at(ring[0]).x, at(ring[0]).y)
            for (i in 1 until ring.size) lineTo(at(ring[i]).x, at(ring[i]).y)
            close()
        }
    }
    val line = max(1.5.dp.toPx(), size.width * 0.004f)
    val dash = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 4.dp.toPx()))

    drawPath(path(continent.land), colors.land)

    val revealing = model.phase == Phase.REVEALING
    if (revealing) {
        val place = puzzle.place
        if (place.isRegion) {
            val outline = path(place.outline)
            drawPath(outline, colors.target.copy(alpha = colors.target.alpha * 0.3f))
            drawPath(outline, colors.target, style = Stroke(line))
        }
        val pin = model.pin
        val nearest = model.nearest
        if (pin != null && nearest != null && (model.distanceKm ?: 0.0) > 0) {
            drawLine(colors.guide, at(pin), at(nearest), line, pathEffect = dash)
        }
        if (!place.isRegion) drawCircle(colors.target, max(5.dp.toPx(), size.width * 0.016f), at(place.point))
    }

    val pin = model.pin ?: return
    // How far the pin reaches: anything inside the ring wins.
    val ringColor = if (revealing && !model.isHit) colors.miss else colors.pin
    val ring = path(listOf(continent.circle(pin, puzzle.toleranceKm)))
    drawPath(ring, ringColor.copy(alpha = ringColor.alpha * 0.12f))
    drawPath(ring, ringColor.copy(alpha = ringColor.alpha * 0.8f),
        style = Stroke(line, pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx()))))
    val r = max(7.dp.toPx(), size.width * 0.022f)
    drawCircle(ringColor, r, at(pin))
    drawCircle(colors.background, r, at(pin), style = Stroke(2.dp.toPx()))
}
