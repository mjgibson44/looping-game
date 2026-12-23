package com.mgibson.loopinggame.games.flurry

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.appendInlineContent
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.games.flashcount.AnswerPad
import com.mgibson.loopinggame.games.flashcount.FlashCountKind
import com.mgibson.loopinggame.games.flashcount.FlashCountShapes
import com.mgibson.loopinggame.games.flashcount.SHAPE_ID
import com.mgibson.loopinggame.games.flashcount.TypedAnswer
import com.mgibson.loopinggame.games.flashcount.drawBadge
import com.mgibson.loopinggame.games.flashcount.drawCountdown
import com.mgibson.loopinggame.games.flashcount.inlineShape
import com.mgibson.loopinggame.games.flurry.FlurryModel.Outcome
import com.mgibson.loopinggame.games.flurry.FlurryModel.Phase
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.ModelState
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGameEdgeToEdge
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlin.math.min

@Composable
fun FlurryView(ctx: MiniGameContext) {
    val game = rememberModel { FlurryModel(FlurryGenerator.generate(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model
    val puzzle = model.puzzle

    GameLoop(running = model.isTimed) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.countdownBeat) { if (model.countdownBeat > 0) Sound.play(Sound.Effect.TICK) }
    LaunchedEffect(model.phase) {
        when (model.phase) {
            Phase.FLURRY -> Sound.play(Sound.Effect.WHOOSH)
            Phase.REVEAL -> if (model.outcome == Outcome.LOST) Haptics.thud()
            Phase.FINISHED -> if (!reported.value) {
                reported.value = true
                ctx.finish(if (model.outcome == Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
            }
            Phase.LEAD_IN, Phase.INPUT -> Unit
        }
    }

    // Always shows the shape to count ("Count the ▲", then "How many ▲?").
    val counting = model.phase == Phase.LEAD_IN || model.phase == Phase.FLURRY
    val headline = buildAnnotatedString {
        if (model.outcome == Outcome.LOST && (model.phase == Phase.REVEAL || model.phase == Phase.FINISHED)) {
            append("It was ${puzzle.count}")
        } else {
            append(if (counting) "Count the " else "How many ")
            appendInlineContent(SHAPE_ID, puzzle.targetKind.plural)
            if (!counting) append("?")
        }
    }

    MiniGameScaffold(headline, mapOf(SHAPE_ID to inlineShape(puzzle.targetKind))) {
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) { Field(game) }
            AnswerPad(model.entry, model.acceptsInput) { token -> game.update { press(token) } }
        }
    }
}

/**
 * The field: the countdown, the shapes crossing, the typed answer, and (after a miss) the targets lined up
 * and numbered. Everything is drawn from the model's phase clock, so it freezes with the game loop.
 */
@Composable
private fun Field(game: ModelState<FlurryModel>) {
    val measurer = rememberTextMeasurer()
    Box(
        Modifier
            .miniGamePlayArea()
            .miniGameEdgeToEdge()
            .aspectRatio((FlurryPuzzle.WIDTH / FlurryPuzzle.HEIGHT).toFloat())
            // The shapes come in from the screen's edges.
            .clipToBounds()
            .semantics { contentDescription = "Shapes to count" },
        contentAlignment = Alignment.Center,
    ) {
        Canvas(Modifier.fillMaxSize()) { drawField(game.model, measurer) }
        val model = game.model
        val won = model.outcome == Outcome.WON
        if (model.phase == Phase.INPUT || won) TypedAnswer(model.entry, won)
    }
}

private fun DrawScope.drawField(model: FlurryModel, measurer: TextMeasurer) {
    val puzzle = model.puzzle
    val scale = size.width / FlurryPuzzle.WIDTH.toFloat()
    when (model.phase) {
        Phase.LEAD_IN ->
            drawCountdown(puzzle.targetKind, 0.1f * scale, FlurryModel.COUNTDOWN_BEATS, model.countdownBeat, scale)
        Phase.FLURRY -> {
            val t = model.phaseTime
            for (item in puzzle.items) {
                if (!item.isVisible(t)) continue
                val center = Offset(item.x(t).toFloat() * scale, item.y.toFloat() * scale)
                drawShape(item.kind, puzzle.targetKind, center, item.radius.toFloat() * scale, item.rotation)
            }
        }
        Phase.REVEAL, Phase.FINISHED ->
            if (model.outcome == Outcome.LOST) {
                drawAnswer(puzzle, if (model.phase == Phase.FINISHED) 10.0 else model.phaseTime, measurer)
            }
        Phase.INPUT -> Unit
    }
}

/** After a miss: every target lined up in rows and numbered one by one. */
private fun DrawScope.drawAnswer(puzzle: FlurryPuzzle, t: Double, measurer: TextMeasurer) {
    val count = puzzle.count
    if (count <= 0) return
    val columns = min(count, 6)
    val rows = (count + columns - 1) / columns
    val cell = min(size.width / (columns + 1), size.height / (rows + 1))
    val originX = (size.width - cell * columns) / 2
    val originY = (size.height - cell * rows) / 2
    val stagger = min(0.08, 0.8 / count)
    for (index in 0 until count) {
        if (t - index * stagger <= 0) continue
        val center = Offset(originX + (index % columns + 0.5f) * cell, originY + (index / columns + 0.5f) * cell)
        val radius = cell * 0.36f
        drawShape(puzzle.targetKind, puzzle.targetKind, center, radius, 0.0)
        drawBadge(index + 1, center, radius, measurer)
    }
}

/** The kind to count is orange, everything else ink. */
private fun DrawScope.drawShape(kind: FlashCountKind, target: FlashCountKind, center: Offset, radius: Float, rotation: Double) {
    if (radius <= 0.5f * density) return
    drawPath(FlashCountShapes.path(kind, center, radius, rotation), if (kind == target) Theme.accent else Theme.ink)
}
