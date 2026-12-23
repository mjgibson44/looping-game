package com.mgibson.loopinggame.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Backspace
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.PadSymbol
import com.mgibson.loopinggame.core.PadToken

/** Draws a pad shape (diamond, square, circle, triangle) as a flat fill. */
@Composable
fun PadSymbolShape(symbol: PadSymbol, size: Dp, color: Color, modifier: Modifier = Modifier) {
    Canvas(modifier.size(size)) { drawPadSymbol(symbol, color) }
}

/** Draws a pad shape filling this draw scope. */
fun androidx.compose.ui.graphics.drawscope.DrawScope.drawPadSymbol(symbol: PadSymbol, color: Color) {
    val w = size.width
    val h = size.height
    when (symbol) {
        PadSymbol.CIRCLE -> drawCircle(color, radius = minOf(w, h) * 0.45f, center = Offset(w / 2, h / 2))
        PadSymbol.SQUARE -> drawRect(color, topLeft = Offset(w * 0.1f, h * 0.1f),
            size = androidx.compose.ui.geometry.Size(w * 0.8f, h * 0.8f))
        PadSymbol.DIAMOND -> drawPath(Path().apply {
            moveTo(w / 2, 0f); lineTo(w * 0.9f, h / 2); lineTo(w / 2, h); lineTo(w * 0.1f, h / 2); close()
        }, color)
        PadSymbol.TRIANGLE -> drawPath(Path().apply {
            moveTo(w / 2, h * 0.08f); lineTo(w * 0.98f, h * 0.9f); lineTo(w * 0.02f, h * 0.9f); close()
        }, color)
    }
}

/** Renders one token (digit or shape) at a given size. */
@Composable
fun PadTokenView(token: PadToken, size: Float = 24f, color: Color = Theme.ink) {
    when (token) {
        is PadToken.Digit -> Text("${token.value}", fontSize = size.sp, fontWeight = FontWeight.Bold, color = color)
        is PadToken.Symbol -> PadSymbolShape(token.symbol, (size * 0.8f).dp, color)
    }
}

/**
 * Phone-style keypad: digit grid on the left (plus an optional shape key left of 0), and Delete / entry
 * display / Confirm stacked on the right. With all three turned off the digits take the full width.
 */
@Composable
fun NumberPad(
    entry: List<PadToken>,
    modifier: Modifier = Modifier,
    /** A shape key shown in the bottom-left slot, beside 0. */
    symbolKey: PadSymbol? = null,
    showsConfirm: Boolean = true,
    showsDelete: Boolean = true,
    confirmEnabled: Boolean = true,
    /** When false, the entry isn't shown on the pad (the game shows it elsewhere). */
    showsDisplay: Boolean = true,
    /** Number of display slots to show (e.g. 10 for a memory sequence). null shows the entry inline. */
    slotCount: Int? = null,
    onDelete: () -> Unit = {},
    onConfirm: () -> Unit = {},
    onKey: (PadToken) -> Unit,
) {
    val digitRows = listOf(listOf(1, 2, 3), listOf(4, 5, 6), listOf(7, 8, 9), listOf(null, 0, null))
    val showsSideColumn = showsDelete || showsDisplay || showsConfirm
    Row(modifier.heightIn(max = 300.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            for ((row, digits) in digitRows.withIndex()) {
                Row(Modifier.weight(1f).heightIn(min = 52.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    for ((col, digit) in digits.withIndex()) {
                        val cell = Modifier.weight(1f).fillMaxSize()
                        when {
                            digit != null -> PadKey(cell, onClick = { Haptics.tap(); onKey(PadToken.Digit(digit)) }) {
                                PadTokenView(PadToken.Digit(digit), 26f)
                            }
                            row == 3 && col == 0 && symbolKey != null ->
                                PadKey(cell, onClick = { Haptics.tap(); onKey(PadToken.Symbol(symbolKey)) }) {
                                    PadTokenView(PadToken.Symbol(symbolKey), 26f)
                                }
                            else -> Spacer(cell)
                        }
                    }
                }
            }
        }
        if (showsSideColumn) {
            Column(Modifier.width(104.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                if (showsDelete) {
                    PadKey(Modifier.fillMaxWidth().height(56.dp), enabled = entry.isNotEmpty(),
                        onClick = { Haptics.tap(); onDelete() }) {
                        Icon(Icons.Filled.Backspace, "Delete", tint = Theme.ink)
                    }
                }
                if (showsDisplay) {
                    Display(entry, slotCount, Modifier.fillMaxWidth().weight(1f))
                } else {
                    Spacer(Modifier.weight(1f))
                }
                if (showsConfirm) {
                    val canConfirm = confirmEnabled && entry.isNotEmpty()
                    PadKey(Modifier.fillMaxWidth().height(56.dp), confirm = true, enabled = canConfirm,
                        onClick = { Haptics.tap(); onConfirm() }) {
                        Icon(Icons.Filled.Check, "Confirm", tint = Theme.background)
                    }
                }
            }
        }
    }
}

@Composable
private fun Display(entry: List<PadToken>, slotCount: Int?, modifier: Modifier) {
    val well = modifier.background(Theme.surfaceStrong.copy(alpha = Theme.surfaceStrong.alpha * 0.6f),
        RoundedCornerShape(Theme.cornerRadius)).padding(8.dp)
    if (slotCount != null) {
        // Two columns of slots so a 10-token sequence fits the narrow column.
        Column(well, verticalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterVertically)) {
            for (row in 0 until (slotCount + 1) / 2) {
                Row(Modifier.fillMaxWidth()) {
                    for (col in 0..1) {
                        val index = row * 2 + col
                        Box(Modifier.weight(1f).height(18.dp), contentAlignment = Alignment.Center) {
                            if (index < slotCount) {
                                if (index < entry.size) PadTokenView(entry[index], 16f)
                                else Text("·", color = Theme.mutedInk)
                            }
                        }
                    }
                }
            }
        }
    } else {
        Box(well, contentAlignment = Alignment.Center) {
            val size = when {
                entry.size <= 2 -> 34f
                entry.size <= 4 -> 22f
                else -> 16f
            }
            Row(horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically) {
                for (token in entry) PadTokenView(token, size)
            }
        }
    }
}

/** A flat key that darkens while pressed. Only the fill changes, so the pad's layout never moves. */
@Composable
private fun PadKey(
    modifier: Modifier,
    confirm: Boolean = false,
    enabled: Boolean = true,
    onClick: () -> Unit,
    content: @Composable () -> Unit,
) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val isDown = pressed && enabled
    val fill = if (confirm) Theme.accent.copy(alpha = if (isDown) 0.75f else 1f)
    else if (isDown) Theme.surfaceStrong else Theme.surface
    Box(
        modifier
            .alpha(if (enabled) 1f else 0.45f)
            .background(fill, RoundedCornerShape(Theme.cornerRadius))
            .clickable(interaction, indication = null, enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) { content() }
}
