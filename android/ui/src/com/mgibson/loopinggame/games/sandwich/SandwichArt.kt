package com.mgibson.loopinggame.games.sandwich

import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.lerp
import com.mgibson.loopinggame.ui.components.SystemColors
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Flat side-on drawings of each sandwich layer, shared by the stack and the ingredient grid. Every
 * filling has its own silhouette and its own colour, plus one or two flat details that say what it is
 * (a tomato's seed chambers, an avocado's pit, the holes in the cheese), so each one reads as that food
 * at a glance.
 */
internal object SandwichArt {
    sealed class Layer {
        data object BottomBun : Layer()
        data object TopBun : Layer()
        data class Filling(val ingredient: SandwichIngredient) : Layer()
    }

    /** Layer thickness relative to a bottom bun. */
    fun thickness(layer: Layer): Float = when (layer) {
        Layer.BottomBun -> 1f
        Layer.TopBun -> 1.6f
        is Layer.Filling -> when (layer.ingredient) {
            SandwichIngredient.LETTUCE -> 0.75f
            SandwichIngredient.TOMATO -> 0.8f
            SandwichIngredient.CHEESE -> 0.7f
            SandwichIngredient.PATTY -> 1.15f
            SandwichIngredient.BACON -> 0.65f
            SandwichIngredient.ONION -> 0.6f
            SandwichIngredient.PICKLES -> 0.75f
            SandwichIngredient.EGG -> 0.85f
            SandwichIngredient.HAM -> 0.75f
            SandwichIngredient.AVOCADO -> 0.9f
        }
    }

    /**
     * Flat colours, each filling its own hue and brightness. Ham is a pale pink and tomato a strong red;
     * lettuce is bright green, pickles dark green and avocado a pale yellow-green. SwiftUI's
     * `mix(with:by:)` blends perceptually; Compose's colour `lerp` blends in Oklab, which matches it.
     */
    private object Palette {
        private val white = Color.White
        private val black = Color.Black
        /** A light, opaque tan in both modes, so the dark brown patty always stands out from it. */
        val bun get() = lerp(SystemColors.brown, white, 0.4f)
        val lettuce get() = SystemColors.green
        val lettuceVein get() = lerp(SystemColors.green, white, 0.5f)
        val tomato get() = SystemColors.red
        val tomatoSeeds get() = lerp(SystemColors.red, white, 0.5f)
        val cheese get() = SystemColors.yellow
        val cheeseHoles get() = lerp(SystemColors.yellow, SystemColors.orange, 0.55f)
        val patty get() = lerp(SystemColors.brown, black, 0.4f)
        val pattySear get() = lerp(SystemColors.brown, black, 0.75f)
        val bacon get() = SystemColors.orange
        val onion get() = SystemColors.purple
        val onionInner get() = lerp(SystemColors.purple, white, 0.75f)
        val pickle get() = lerp(SystemColors.green, black, 0.38f)
        val pickleSeeds get() = lerp(SystemColors.green, white, 0.55f)
        val egg get() = white
        val yolk get() = SystemColors.orange
        val ham get() = lerp(SystemColors.pink, white, 0.4f)
        val hamFat get() = lerp(SystemColors.pink, white, 0.8f)
        val avocado get() = lerp(lerp(SystemColors.yellow, SystemColors.green, 0.35f), white, 0.25f)
        val avocadoRind get() = lerp(SystemColors.green, black, 0.45f)
        val avocadoPit get() = SystemColors.brown
    }

    /** Draws a layer filling `rect` (its full width and height). */
    fun DrawScope.drawLayer(layer: Layer, rect: Rect) {
        val h = rect.height
        when (layer) {
            Layer.BottomBun -> {
                val path = Path().apply {
                    addRoundRect(RoundRect(rect,
                        topLeft = CornerRadius(h * 0.15f), topRight = CornerRadius(h * 0.15f),
                        bottomRight = CornerRadius(h * 0.45f), bottomLeft = CornerRadius(h * 0.45f)))
                }
                drawPath(path, Palette.bun)
            }
            Layer.TopBun -> {
                val dome = Path().apply {
                    moveTo(rect.left, rect.bottom)
                    cubicTo(rect.left, rect.top - h * 0.25f, rect.right, rect.top - h * 0.25f, rect.right, rect.bottom)
                    close()
                }
                drawPath(dome, Palette.bun)
            }
            is Layer.Filling -> drawFilling(layer.ingredient, rect)
        }
    }

    private fun DrawScope.drawFilling(ingredient: SandwichIngredient, rect: Rect) {
        val w = rect.width
        val h = rect.height
        val minLine = 1.5f * density
        when (ingredient) {
            SandwichIngredient.LETTUCE -> {
                // A frilly leaf, a little wider than the bread, with a pale vein along it.
                drawPath(lettuceLeaf(rect), Palette.lettuce)
                drawLine(Palette.lettuceVein, Offset(rect.left + w * 0.06f, rect.top + h * 0.32f),
                    Offset(rect.right - w * 0.06f, rect.top + h * 0.32f), max(minLine, h * 0.12f), StrokeCap.Round)
            }
            SandwichIngredient.TOMATO -> {
                // One wide red slice with a row of pale seed chambers.
                drawRoundRect(Palette.tomato, rect.topLeft, rect.size, CornerRadius(h * 0.5f))
                val seeds = Palette.tomatoSeeds
                for (slot in slots(4, Rect(rect.left + w * 0.1f, rect.top + h * 0.27f, rect.right - w * 0.1f, rect.bottom - h * 0.27f), w * 0.06f)) {
                    drawOval(seeds, slot.topLeft, slot.size)
                }
            }
            SandwichIngredient.CHEESE -> {
                // A slab with two drips, and holes.
                val slab = Rect(rect.left - w * 0.02f, rect.top, rect.left - w * 0.02f + w * 1.04f, rect.top + h * 0.62f)
                val path = Path().apply {
                    moveTo(slab.left, slab.top)
                    lineTo(slab.right, slab.top)
                    lineTo(slab.right, slab.bottom)
                    for (fx in listOf(0.62f, 0.1f)) {
                        lineTo(rect.left + w * (fx + 0.14f), slab.bottom)
                        lineTo(rect.left + w * (fx + 0.07f), rect.bottom)
                        lineTo(rect.left + w * fx, slab.bottom)
                    }
                    lineTo(slab.left, slab.bottom)
                    close()
                }
                drawPath(path, Palette.cheese)
                val holes = Palette.cheeseHoles
                for ((fx, fy, size) in listOf(Triple(0.3f, 0.3f, 0.42f), Triple(0.47f, 0.33f, 0.3f), Triple(0.86f, 0.29f, 0.38f))) {
                    val d = h * size
                    drawOval(holes, Offset(rect.left + w * fx - d * 0.7f, rect.top + h * fy - d / 2), Size(d * 1.4f, d))
                }
            }
            SandwichIngredient.PATTY -> {
                // A thick, lumpy-topped patty with a few dark sear marks.
                val patty = Palette.patty
                drawRoundRect(patty, Offset(rect.left, rect.top + h * 0.15f), Size(w, h * 0.85f), CornerRadius(h * 0.35f))
                for (fx in listOf(0.2f, 0.5f, 0.8f)) {
                    drawOval(patty, Offset(rect.left + w * (fx - 0.16f), rect.top), Size(w * 0.32f, h * 0.45f))
                }
                val sear = Palette.pattySear
                val marks = Rect(rect.left + w * 0.16f, rect.top + h * 0.5f, rect.left + w * 0.84f, rect.top + h * 0.64f)
                for (slot in slots(3, marks, w * 0.1f)) {
                    drawRoundRect(sear, slot.topLeft, slot.size, CornerRadius(slot.height / 2))
                }
            }
            SandwichIngredient.BACON -> {
                // Two wavy strips.
                val bacon = Palette.bacon
                for (row in 0 until 2) {
                    val y = rect.top + h * (if (row == 0) 0.28f else 0.72f)
                    val strip = Path().apply {
                        moveTo(rect.left, y)
                        val waves = 4
                        for (i in 0 until waves) {
                            val x0 = rect.left + w * i / waves
                            val x1 = rect.left + w * (i + 1) / waves
                            quadraticBezierTo((x0 + x1) / 2, y + (if (i % 2 == 0) -1 else 1) * h * 0.35f, x1, y)
                        }
                    }
                    drawPath(strip, bacon, style = Stroke(h * 0.3f, cap = StrokeCap.Round))
                }
            }
            SandwichIngredient.ONION -> {
                // Overlapping rings: purple skin with a pale inner ring.
                val line = max(2f * density, h * 0.2f)
                val rings = Rect(rect.left + w * 0.04f, rect.top, rect.left + w * 0.96f, rect.bottom)
                val ringSlots = slots(3, rings, -w * 0.04f).map { it.deflate(line / 2) }
                val onion = Palette.onion
                val inner = Palette.onionInner
                for (r in ringSlots) drawOval(onion, r.topLeft, r.size, style = Stroke(line))
                for (r in ringSlots) {
                    val i = r.deflate(line)
                    drawOval(inner, i.topLeft, i.size, style = Stroke(max(minLine, line * 0.45f)))
                }
            }
            SandwichIngredient.PICKLES -> {
                // Crinkle-cut chips: dark green with a bumpy edge and a pale ring of seeds.
                val body = Palette.pickle
                val seedColor = Palette.pickleSeeds
                val all = slots(h * 1.6f, rect, 2..5, w * 0.03f)
                for (slot in all) drawPath(crinkle(slot, 14, 0.12f), body)
                for (slot in all) {
                    val c = slot.center
                    val d = min(slot.width, slot.height) * 0.16f
                    for (k in 0 until 5) {
                        val a = k / 5.0 * 2 * PI
                        val p = Offset(c.x + cos(a).toFloat() * slot.width * 0.22f, c.y + sin(a).toFloat() * slot.height * 0.22f)
                        drawCircle(seedColor, d / 2, p)
                    }
                }
            }
            SandwichIngredient.EGG -> {
                drawRoundRect(Palette.egg, Offset(rect.left + w * 0.05f, rect.top), Size(w * 0.9f, h), CornerRadius(h * 0.5f))
                // The yolk, the egg's one detail.
                drawOval(Palette.yolk, Offset(rect.center.x - h * 0.5f, rect.top + h * 0.15f), Size(h, h * 0.7f))
            }
            SandwichIngredient.HAM -> {
                // A draped pink slice with a pale rim of fat.
                val slice = Rect(rect.left - w * 0.02f, rect.top, rect.left - w * 0.02f + w * 1.04f, rect.bottom)
                drawPath(drape(slice), Palette.hamFat)
                drawPath(drape(Rect(slice.left + h * 0.22f, slice.top + h * 0.2f, slice.right - h * 0.22f, slice.bottom - h * 0.2f)), Palette.ham)
            }
            SandwichIngredient.AVOCADO -> {
                // Halves lying side by side: a dark rind, pale flesh and a brown pit.
                val halves = slots(h * 2.3f, rect, 2..4, w * 0.04f)
                for ((index, wide) in halves.withIndex()) {
                    // No longer than about twice its height, so it keeps an avocado's proportions.
                    val length = min(wide.width, h * 2.2f)
                    val slot = Rect(wide.center.x - length / 2, wide.top, wide.center.x + length / 2, wide.bottom)
                    // Alternate the narrow end so neighbours pair up, round ends together.
                    val pointsLeft = index % 2 == 0
                    pear(slot, pointsLeft, Palette.avocadoRind)
                    val rind = max(minLine, h * 0.1f)
                    pear(slot.deflate(rind), pointsLeft, Palette.avocado)
                    val d = slot.height * 0.46f
                    val cx = if (pointsLeft) slot.right - slot.height * 0.5f else slot.left + slot.height * 0.5f
                    drawCircle(Palette.avocadoPit, d / 2, Offset(cx, slot.center.y))
                }
            }
        }
    }

    // Shapes

    /** `count` equal slots across `rect`. */
    private fun slots(count: Int, rect: Rect, gap: Float): List<Rect> {
        val slot = (rect.width - gap * (count - 1)) / count
        return (0 until count).map { Rect(rect.left + it * (slot + gap), rect.top, rect.left + it * (slot + gap) + slot, rect.bottom) }
    }

    /** As many slots of about `length` as fit across `rect`, within `range`. */
    private fun slots(length: Float, rect: Rect, range: IntRange, gap: Float): List<Rect> {
        val count = (rect.width / max(length, 1f)).toInt().coerceIn(range.first, range.last)
        return slots(count, rect, gap)
    }

    /** A frilly band: flat top, scalloped bottom, a little wider than the bread. */
    private fun lettuceLeaf(rect: Rect): Path {
        val w = rect.width
        val h = rect.height
        val left = rect.left - w * 0.03f
        val right = rect.right + w * 0.03f
        return Path().apply {
            moveTo(left, rect.top)
            lineTo(right, rect.top)
            val bumps = 7
            for (i in (0 until bumps).reversed()) {
                val x0 = left + (right - left) * (i + 1) / bumps
                val x1 = left + (right - left) * i / bumps
                lineTo(x0, rect.top + h * 0.55f)
                quadraticBezierTo((x0 + x1) / 2, rect.bottom + h * 0.2f, x1, rect.top + h * 0.55f)
            }
            close()
        }
    }

    /** An ellipse whose edge ripples `bumps` times, like a crinkle-cut slice. */
    private fun crinkle(rect: Rect, bumps: Int, depth: Float): Path {
        val path = Path()
        val samples = bumps * 6
        for (i in 0..samples) {
            val a = i.toDouble() / samples * 2 * PI
            val r = 1 - depth * (0.5f + 0.5f * cos(bumps * a).toFloat())
            val x = rect.center.x + cos(a).toFloat() * rect.width / 2 * r
            val y = rect.center.y + sin(a).toFloat() * rect.height / 2 * r
            if (i == 0) path.moveTo(x, y) else path.lineTo(x, y)
        }
        path.close()
        return path
    }

    /** A slice of ham hanging in gentle folds: rounded top corners, a wavy lower edge. */
    private fun drape(rect: Rect): Path {
        val h = rect.height
        val r = h * 0.4f
        return Path().apply {
            moveTo(rect.left, rect.bottom - h * 0.15f)
            lineTo(rect.left, rect.top + r)
            quadraticBezierTo(rect.left, rect.top, rect.left + r, rect.top)
            lineTo(rect.right - r, rect.top)
            quadraticBezierTo(rect.right, rect.top, rect.right, rect.top + r)
            lineTo(rect.right, rect.bottom - h * 0.15f)
            val folds = 3
            for (i in (0 until folds).reversed()) {
                val x0 = rect.left + rect.width * i / folds
                val x1 = rect.left + rect.width * (i + 1) / folds
                quadraticBezierTo((x0 + x1) / 2, rect.bottom + h * 0.15f, x0, rect.bottom - h * 0.15f)
            }
            close()
        }
    }

    /**
     * An avocado half lying on its side: a round end and a narrower end, joined by straight sides. Drawn
     * as three opaque fills of one colour, so overlaps never cancel out.
     */
    private fun DrawScope.pear(rect: Rect, pointsLeft: Boolean, color: Color) {
        val h = rect.height
        val big = h
        val small = h * 0.62f
        val bigRect = if (pointsLeft) Rect(rect.right - big, rect.top, rect.right, rect.top + big)
        else Rect(rect.left, rect.top, rect.left + big, rect.top + big)
        val smallRect = if (pointsLeft) Rect(rect.left, rect.center.y - small / 2, rect.left + small, rect.center.y + small / 2)
        else Rect(rect.right - small, rect.center.y - small / 2, rect.right, rect.center.y + small / 2)
        drawOval(color, bigRect.topLeft, bigRect.size)
        drawOval(color, smallRect.topLeft, smallRect.size)
        val leftEnd = if (pointsLeft) smallRect else bigRect
        val rightEnd = if (pointsLeft) bigRect else smallRect
        val waist = Path().apply {
            moveTo(leftEnd.center.x, leftEnd.top)
            lineTo(rightEnd.center.x, rightEnd.top)
            lineTo(rightEnd.center.x, rightEnd.bottom)
            lineTo(leftEnd.center.x, leftEnd.bottom)
            close()
        }
        drawPath(waist, color)
    }
}
