package com.mgibson.loopinggame.games.flashcount

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.InlineTextContent
import androidx.compose.foundation.text.appendInlineContent
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.Placeholder
import androidx.compose.ui.text.PlaceholderVerticalAlign
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.PadToken
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.NumberPad
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.max
import kotlin.math.min

/** Shapes grow in over this long when they appear. */
private const val POP_IN_DURATION = 0.12
/** Shapes fade out over the last part of the flash (still inside the flash duration). */
private const val FADE_OUT_DURATION = 0.08

@Composable
fun FlashCountView(ctx: MiniGameContext) {
    val game = rememberModel { FlashCountModel(FlashCountGenerator.generate(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val puzzle = model.puzzle

    GameLoop(running = model.isTimed) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.countdownBeat) { if (model.countdownBeat > 0) Sound.play(Sound.Effect.TICK) }
    LaunchedEffect(model.phase) {
        when (model.phase) {
            FlashCountModel.Phase.SHOWING -> Sound.play(Sound.Effect.POP)
            FlashCountModel.Phase.REVEAL -> if (model.outcome == FlashCountModel.Outcome.LOST) Haptics.thud()
            FlashCountModel.Phase.FINISHED -> {
                if (model.isComplete && !reported.value) {
                    reported.value = true
                    ctx.finish(if (model.outcome == FlashCountModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
                }
            }
            FlashCountModel.Phase.LEAD_IN, FlashCountModel.Phase.INPUT -> Unit
        }
    }

    // Always shows the shape to count, drawn in its orange ("How many ★?").
    val finished = model.phase == FlashCountModel.Phase.REVEAL || model.phase == FlashCountModel.Phase.FINISHED
    val headline = buildAnnotatedString {
        if (finished && model.outcome == FlashCountModel.Outcome.LOST) {
            append("It was ${puzzle.count}")
        } else {
            append("How many ")
            appendInlineContent(SHAPE_ID, puzzle.targetKind.plural)
            append("?")
        }
    }

    MiniGameScaffold(headline, mapOf(SHAPE_ID to inlineShape(puzzle.targetKind))) {
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
                Field(game)
            }
            AnswerPad(model.entry, model.acceptsInput) { token -> game.update { press(token) } }
        }
    }
}

/** The id of the headline's inline shape. */
internal const val SHAPE_ID = "shape"

/** The shape to count, drawn in its orange, for a headline ("How many ★?"). */
internal fun inlineShape(kind: FlashCountKind) =
    InlineTextContent(Placeholder(1.em, 1.em, PlaceholderVerticalAlign.TextCenter)) {
        val color = Theme.accent
        Canvas(Modifier.fillMaxSize()) {
            drawPath(FlashCountShapes.path(kind, center, size.minDimension * 0.48f, 0.0), color)
        }
    }

/** The digits, dimmed and deaf to touches until it's time to answer. */
@Composable
internal fun AnswerPad(entry: List<PadToken>, accepts: Boolean, onKey: (PadToken) -> Unit) {
    val padAlpha by animateFloatAsState(if (accepts) 1f else 0.35f, tween(200), label = "pad")
    Box(Modifier.heightIn(max = 250.dp).alpha(padAlpha)) {
        NumberPad(entry = entry, showsConfirm = false, showsDelete = false, showsDisplay = false, onKey = onKey)
        if (!accepts) {
            // Swallows touches while the pad is dimmed.
            Box(Modifier.matchParentSize().pointerInput(Unit) {
                awaitEachGesture {
                    do {
                        val event = awaitPointerEvent()
                        event.changes.forEach { it.consume() }
                    } while (event.changes.any { it.pressed })
                }
            })
        }
    }
}

/**
 * The playing field, straight on the paper, where the countdown runs, the shapes flash, the typed answer shows,
 * and (after a miss) the shapes come back numbered. Everything time-based is drawn from the model's
 * phase clock, so it freezes with the game loop.
 */
@Composable
private fun Field(game: ModelState<FlashCountModel>) {
    val measurer = rememberTextMeasurer()
    val shape = RoundedCornerShape(Theme.cornerRadius)
    Box(
        Modifier
            .aspectRatio((FlashCountPuzzle.WIDTH / FlashCountPuzzle.HEIGHT).toFloat())
            .clip(shape),
        contentAlignment = Alignment.Center,
    ) {
        Canvas(Modifier.fillMaxSize()) { drawField(game.model, measurer) }
        EntryOverlay(game)
    }
}

/** The typed answer, shown during input and after a win. */
@Composable
private fun EntryOverlay(game: ModelState<FlashCountModel>) {
    val model = game.model
    val won = model.outcome == FlashCountModel.Outcome.WON
    if (model.phase == FlashCountModel.Phase.INPUT || won) TypedAnswer(model.entry, won)
}

/** The number typed so far, large, or a faint question mark. */
@Composable
internal fun TypedAnswer(entry: List<PadToken>, won: Boolean) {
    val digits = entry.filterIsInstance<PadToken.Digit>().joinToString("") { it.value.toString() }
    Text(
        if (digits.isEmpty()) "?" else digits,
        Modifier.alpha(if (entry.isEmpty()) 0.25f else 1f),
        style = TextStyle(fontSize = 92.sp, fontWeight = AppFont.heavy, fontFeatureSettings = "tnum"),
        color = if (won) Theme.success else Theme.ink,
        maxLines = 1,
        textAlign = TextAlign.Center,
    )
}

private fun DrawScope.drawField(model: FlashCountModel, measurer: TextMeasurer) {
    val puzzle = model.puzzle
    val scale = size.width / FlashCountPuzzle.WIDTH.toFloat()
    val t = model.phaseTime
    when (model.phase) {
        FlashCountModel.Phase.LEAD_IN -> drawCountdown(
            puzzle.targetKind, 0.085f * scale, FlashCountModel.COUNTDOWN_BEATS, model.countdownBeat, scale,
        )
        FlashCountModel.Phase.SHOWING -> {
            val grow = min(1.0, t / POP_IN_DURATION)
            val fade = min(1.0, max(0.0, (puzzle.flashDuration - t) / FADE_OUT_DURATION))
            for (item in puzzle.items) drawItem(item, scale, grow, fade)
        }
        FlashCountModel.Phase.REVEAL, FlashCountModel.Phase.FINISHED -> {
            if (model.outcome == FlashCountModel.Outcome.LOST) {
                drawAnswer(model, scale, if (model.phase == FlashCountModel.Phase.FINISHED) 10.0 else t, measurer)
            }
        }
        FlashCountModel.Phase.INPUT -> Unit
    }
}

/** The kind to count in the middle, with one dot per countdown beat below it. */
internal fun DrawScope.drawCountdown(kind: FlashCountKind, radius: Float, beats: Int, beat: Int, scale: Float) {
    drawPath(FlashCountShapes.path(kind, center, radius, 0.0), Theme.accent)
    val dotRadius = max(3 * density, 0.013f * scale)
    val spacing = dotRadius * 3.5f
    for (index in 0 until beats) {
        val offset = (index - (beats - 1) / 2f) * spacing
        val lit = index < beat
        drawCircle(
            if (lit) Theme.ink else Theme.mutedInk.copy(alpha = Theme.mutedInk.alpha * 0.3f),
            dotRadius,
            Offset(center.x + offset, center.y + 0.2f * scale),
        )
    }
}

/** After a miss: the distractors faded, every target back and numbered one by one. */
private fun DrawScope.drawAnswer(model: FlashCountModel, scale: Float, t: Double, measurer: TextMeasurer) {
    val puzzle = model.puzzle
    val grow = min(1.0, t / POP_IN_DURATION)
    for (item in puzzle.items) if (item.kind != puzzle.targetKind) drawItem(item, scale, grow, 0.2)
    val targets = readingOrder(puzzle.items.filter { it.kind == puzzle.targetKind })
    val stagger = min(0.07, 0.7 / max(1, targets.size))
    for ((index, item) in targets.withIndex()) {
        drawItem(item, scale, grow, 1.0)
        val shown = t - (POP_IN_DURATION + index * stagger)
        if (shown <= 0) continue
        drawBadge(index + 1, Offset(item.x.toFloat() * scale, item.y.toFloat() * scale), item.radius.toFloat() * scale, measurer)
    }
}

private fun DrawScope.drawItem(item: FlashCountItem, scale: Float, grow: Double, opacity: Double) {
    drawShape(
        item.kind, item.color,
        Offset(item.x.toFloat() * scale, item.y.toFloat() * scale),
        item.radius.toFloat() * scale * grow.toFloat(),
        item.rotation, opacity,
    )
}

private fun DrawScope.drawShape(kind: FlashCountKind, color: Int, center: Offset, radius: Float, rotation: Double, opacity: Double) {
    if (radius <= 0.5f * density || opacity <= 0) return
    drawPath(FlashCountShapes.path(kind, center, radius, rotation), FlashCountPalette.color(color).copy(alpha = opacity.toFloat()))
}

internal fun DrawScope.drawBadge(number: Int, center: Offset, radius: Float, measurer: TextMeasurer) {
    val r = max(9 * density, radius * 0.5f)
    drawCircle(Theme.ink, r, center)
    val label = measurer.measure(
        "$number",
        TextStyle(color = Theme.background, fontSize = (r * 1.15f).toSp(), fontWeight = AppFont.heavy),
    )
    drawText(label, topLeft = Offset(center.x - label.size.width / 2f, center.y - label.size.height / 2f))
}

/** Rows top to bottom, then left to right, so the numbering reads naturally. */
private fun readingOrder(items: List<FlashCountItem>): List<FlashCountItem> =
    items.sortedWith(compareBy<FlashCountItem>({ (it.y / 0.16).toInt() }, { it.x }))
