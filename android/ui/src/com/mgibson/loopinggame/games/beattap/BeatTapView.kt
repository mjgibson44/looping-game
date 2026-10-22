package com.mgibson.loopinggame.games.beattap

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.input.pointer.changedToDown
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.LocalGameLoopPaused
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlinx.coroutines.delay
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

@Composable
fun BeatTapView(ctx: MiniGameContext) {
    val game = rememberModel { BeatTapModel(BeatTapGenerator.make(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val isPaused = LocalGameLoopPaused.current
    val isPlaying = model.outcome == BeatTapModel.Outcome.PLAYING

    GameLoop(running = isPlaying) { dt -> game.update { step(dt) } }
    LaunchedEffect(Unit) { Sound.prepareTones(game.model.chart.pitches) }
    LaunchedEffect(model.misses) { if (model.misses > 0) Haptics.thud() }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == BeatTapModel.Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        delay((BeatTapGenerator.FINISH_DELAY * 1000).toLong())
        if (ctx.rules.scored) ctx.score(game.model.quality)
        ctx.finish(if (outcome == BeatTapModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    val canTap by rememberUpdatedState(isPlaying && !isPaused)

    MiniGameScaffold("Tap the tiles") {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            StatusRow(model.progress)
            BoxWithConstraints(Modifier.fillMaxWidth().weight(1f)) {
                Canvas(
                    Modifier
                        .fillMaxSize()
                        // The moving tiles and grid, and the touches on them (several fingers at once).
                        .pointerInput(Unit) {
                            awaitPointerEventScope {
                                while (true) {
                                    val event = awaitPointerEvent()
                                    for (change in event.changes) {
                                        if (!change.changedToDown()) continue
                                        change.consume()
                                        if (!canTap) continue
                                        val layout = BeatTapLayout(Size(size.width.toFloat(), size.height.toFloat()), this)
                                        val current = game.model
                                        val song = current.time +
                                            ((layout.lanesBottom - change.position.y) / layout.lanesHeight) * current.chart.lookAhead
                                        val result = game.update { tap(layout.lane(change.position.x), song) }
                                        if (result is BeatTapModel.TapResult.Hit) Sound.tone(current.chart.notes[result.index].pitch)
                                    }
                                }
                            }
                        },
                ) { drawField(game.model, BeatTapLayout(size, this)) }
            }
        }
    }
}

/** How far through the song you are. There are no hearts to show: any miss loses. */
@Composable
private fun StatusRow(progress: Double) {
    Box(Modifier.fillMaxWidth().height(22.dp), contentAlignment = Alignment.CenterStart) {
        BoxWithConstraints(Modifier.fillMaxWidth().height(6.dp).background(Theme.surfaceStrong, RoundedCornerShape(50))) {
            Box(
                Modifier
                    .width(max(maxHeight.value, maxWidth.value * progress.toFloat()).dp)
                    .height(6.dp)
                    .background(Theme.accent, RoundedCornerShape(50)),
            )
        }
    }
}

/** Seconds a lane flashes after a stray tap. */
private const val FLASH_TIME = 0.2

/**
 * The board and lanes, a stray tap flashing its lane red, then the scrolling grid and tiles. The lanes
 * run the full height: there's no hit line, a tile is tapped wherever it is.
 */
private fun DrawScope.drawField(model: BeatTapModel, layout: BeatTapLayout) {
    if (size.width <= 0) return
    drawRoundRect(Theme.surface, Offset.Zero, size, CornerRadius(Theme.cornerRadius.toPx()))
    val laneCorner = CornerRadius(8.dp.toPx())
    for (lane in 0 until BeatTapChart.LANE_COUNT) {
        val rect = layout.laneRect(lane)
        drawRoundRect(Theme.surfaceStrong, rect.topLeft, rect.size, laneCorner)
        val tap = model.lastTaps[lane]
        if (tap != null && !tap.hit) {
            val flash = max(0.0, 1 - (model.time - tap.time) / FLASH_TIME)
            if (flash > 0) drawRoundRect(Theme.failure.copy(alpha = (0.35 * flash).toFloat()), rect.topLeft, rect.size, laneCorner)
        }
    }

    val chart = model.chart
    val now = model.time
    fun y(t: Double): Float = layout.lanesBottom - ((t - now) / chart.lookAhead).toFloat() * layout.lanesHeight

    clipRect(0f, layout.lanesTop, size.width, layout.lanesBottom) {
        // The beat grid, between the rows of tiles.
        val gridColor = Theme.mutedInk.let { it.copy(alpha = it.alpha * 0.3f) }
        val first = floor((now - chart.firstBeat) / chart.beat).toInt() - 1
        val last = ceil((now + chart.lookAhead - chart.firstBeat) / chart.beat).toInt() + 1
        for (beat in first..max(first, last)) {
            val lineY = y(chart.firstBeat + (beat + 0.5) * chart.beat)
            drawLine(gridColor, Offset(0f, lineY), Offset(size.width, lineY), 1.dp.toPx())
        }

        for ((index, note) in chart.notes.withIndex()) {
            val rect = layout.tileRect(note.lane, y(note.time + chart.tileLength / 2), y(note.time - chart.tileLength / 2))
            if (rect.bottom <= layout.lanesTop || rect.top >= layout.lanesBottom + 1) continue
            val color: Color = when (model.states[index]) {
                BeatTapModel.NoteState.HIT -> Theme.accent.copy(alpha = 0.3f)
                BeatTapModel.NoteState.MISSED -> {
                    if (model.time - (model.judgedAt[index] ?: model.time) >= 0.4) continue
                    Theme.failure.copy(alpha = 0.7f)
                }
                BeatTapModel.NoteState.PENDING -> Theme.accent
            }
            val corner = min(layout.tileCorner, min(rect.width / 2, rect.height / 2))
            drawRoundRect(color, rect.topLeft, rect.size, CornerRadius(corner))
        }
    }
}

/** Where the lanes and tiles sit in the play area, in pixels. */
private class BeatTapLayout(val size: Size, density: Density) {
    private val inset = with(density) { 8.dp.toPx() }
    private val gap = with(density) { 6.dp.toPx() }
    private val tileInset = with(density) { 3.dp.toPx() }
    val tileCorner = with(density) { 10.dp.toPx() }

    val laneWidth: Float
        get() = (size.width - inset * 2 - gap * (BeatTapChart.LANE_COUNT - 1)) / BeatTapChart.LANE_COUNT
    val lanesTop: Float get() = inset
    val lanesBottom: Float get() = size.height - inset
    val lanesHeight: Float get() = lanesBottom - lanesTop

    fun laneX(lane: Int): Float = inset + lane * (laneWidth + gap)

    fun laneRect(lane: Int) = Rect(Offset(laneX(lane), lanesTop), Size(laneWidth, lanesHeight))

    fun tileRect(lane: Int, top: Float, bottom: Float) =
        Rect(Offset(laneX(lane) + tileInset, top), Size(laneWidth - tileInset * 2, bottom - top))

    /** The lane under `x`; touches in a gap go to the nearer lane. */
    fun lane(x: Float): Int {
        val pitch = laneWidth + gap
        val index = floor((x - inset + gap / 2) / pitch).toInt()
        return min(BeatTapChart.LANE_COUNT - 1, max(0, index))
    }
}
