package com.mgibson.loopinggame.ui.components

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.InlineTextContent
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import kotlin.math.max
import kotlin.math.roundToInt

/** The scaffold's gap at each side of the screen. */
private val SIDE_INSET = 16.dp

/** How much wider a board with [miniGameEdgeToEdge] can be than the space its game is given. */
val EDGE_TO_EDGE_EXTRA = SIDE_INSET * 2

/** Where the scaffold is on screen, so a play area inside it can report its top. */
private class PlayAreaTracker {
    var scaffold: LayoutCoordinates? = null
    var onTop: (Float) -> Unit = {}
}

private val LocalPlayAreaTracker = staticCompositionLocalOf<PlayAreaTracker?> { null }

/**
 * Standard layout for every mini game: a short headline, then the game.
 *
 * The headline sits at the top by default. When the game marks the part the player works with using
 * [miniGamePlayArea] and that part is lower down (a grid centred in a tall space), the headline moves
 * down to sit just above it, so the instruction is next to the action.
 */
@Composable
fun MiniGameScaffold(headline: String, content: @Composable BoxScope.() -> Unit) =
    MiniGameScaffold(AnnotatedString(headline), content = content)

/** A headline built from an [AnnotatedString], so it can draw a symbol inline (Flash Count's orange star). */
@Composable
fun MiniGameScaffold(
    headline: AnnotatedString,
    inlineContent: Map<String, InlineTextContent> = emptyMap(),
    content: @Composable BoxScope.() -> Unit,
) {
    val gap = 12.dp
    val density = LocalDensity.current
    var headlineHeight by remember { mutableIntStateOf(0) }
    var playTop by remember { mutableFloatStateOf(0f) }
    val tracker = remember { PlayAreaTracker() }
    tracker.onTop = { playTop = it }
    val gapPx = with(density) { gap.toPx() }
    val target = max(0f, playTop - gapPx - headlineHeight)
    val offset by animateFloatAsState(target, tween(200), label = "headline")

    Box(
        Modifier
            .fillMaxSize()
            .padding(start = SIDE_INSET, end = SIDE_INSET, bottom = 12.dp)
            .onGloballyPositioned { tracker.scaffold = it },
    ) {
        Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(gap)) {
            // Reserves the headline's space at the top; the visible copy is drawn on top. Hidden from TalkBack.
            Headline(headline, inlineContent, Modifier.alpha(0f).clearAndSetSemantics {}.onSizeChanged { headlineHeight = it.height })
            CompositionLocalProvider(LocalPlayAreaTracker provides tracker) {
                Box(Modifier.fillMaxWidth().weight(1f), content = content)
            }
        }
        Headline(headline, inlineContent, Modifier.offset { IntOffset(0, offset.roundToInt()) })
    }
}

@Composable
private fun Headline(text: AnnotatedString, inlineContent: Map<String, InlineTextContent>, modifier: Modifier) {
    Text(
        text,
        modifier.fillMaxWidth(),
        inlineContent = inlineContent,
        style = AppFont.title2,
        fontWeight = AppFont.heavy,
        textAlign = TextAlign.Center,
        color = Theme.ink,
    )
}

/**
 * Marks the top of what the player looks at and touches (the grid, the board, the first row of the
 * cluster) so [MiniGameScaffold] can put the headline right above it. Mark one view only: the topmost
 * part of the cluster the headline belongs to.
 */
fun Modifier.miniGamePlayArea(): Modifier = composed {
    val tracker = LocalPlayAreaTracker.current
    if (tracker == null) {
        this
    } else {
        onGloballyPositioned { coordinates ->
            val scaffold = tracker.scaffold ?: return@onGloballyPositioned
            if (!scaffold.isAttached || !coordinates.isAttached) return@onGloballyPositioned
            tracker.onTop(scaffold.localPositionOf(coordinates, Offset.Zero).y)
        }
    }
}

/**
 * Lets a board reach the sides of the screen, through the scaffold's side gaps. Put it before the
 * board's `aspectRatio` (so the board scales up to the full width) and before any `clip`.
 */
fun Modifier.miniGameEdgeToEdge(): Modifier = layout { measurable, constraints ->
    val inset = SIDE_INSET.roundToPx()
    val wider = constraints.copy(
        minWidth = if (constraints.minWidth > 0) constraints.minWidth + 2 * inset else 0,
        maxWidth = if (constraints.hasBoundedWidth) constraints.maxWidth + 2 * inset else constraints.maxWidth,
    )
    val board = measurable.measure(wider)
    // A board the full width of the screen takes the scaffold's width and hangs over both sides.
    val overhang = (board.width - constraints.maxWidth).coerceIn(0, 2 * inset)
    layout(board.width - overhang, board.height) { board.place(-overhang / 2, 0) }
}
