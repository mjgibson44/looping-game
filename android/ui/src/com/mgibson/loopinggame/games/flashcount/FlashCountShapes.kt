package com.mgibson.loopinggame.games.flashcount

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import com.mgibson.loopinggame.ui.components.SystemColors
import kotlin.math.PI
import kotlin.math.acos
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin
import kotlin.math.tan

/**
 * Outlines for each kind, built inside the unit circle so a shape never leaves its item's bounding
 * circle (which is what the generator keeps apart).
 */
internal object FlashCountShapes {
    fun path(kind: FlashCountKind, center: Offset, radius: Float, rotation: Double): Path {
        // Scale, then rotate, then move into place.
        val c = cos(rotation)
        val s = sin(rotation)
        val map = { x: Double, y: Double ->
            Offset(
                (center.x + radius * (x * c - y * s)).toFloat(),
                (center.y + radius * (x * s + y * c)).toFloat(),
            )
        }
        return unitPath(kind, Pen(Path(), map))
    }

    /** Draws in unit space, mapping every point through `map` (an affine transform, so curves map exactly). */
    private class Pen(val path: Path, val map: (Double, Double) -> Offset) {
        fun moveTo(x: Double, y: Double) = map(x, y).let { path.moveTo(it.x, it.y) }
        fun lineTo(x: Double, y: Double) = map(x, y).let { path.lineTo(it.x, it.y) }
        fun cubicTo(x1: Double, y1: Double, x2: Double, y2: Double, x: Double, y: Double) {
            val a = map(x1, y1)
            val b = map(x2, y2)
            val e = map(x, y)
            path.cubicTo(a.x, a.y, b.x, b.y, e.x, e.y)
        }
    }

    /** The shape centred on the origin, inside the unit circle (y down). */
    private fun unitPath(kind: FlashCountKind, pen: Pen): Path {
        when (kind) {
            FlashCountKind.STAR -> {
                val points = (0 until 10).map { k ->
                    val angle = -PI / 2 + k * PI / 5
                    val r = if (k % 2 == 0) 1.0 else 0.46
                    r * cos(angle) to r * sin(angle)
                }
                roundedPolygon(pen, points, 0.07)
            }
            FlashCountKind.CIRCLE -> {
                // A circle from four cubic quarter arcs (rotation doesn't matter).
                val r = 0.92
                val k = 0.5522847498 * r
                pen.moveTo(r, 0.0)
                pen.cubicTo(r, k, k, r, 0.0, r)
                pen.cubicTo(-k, r, -r, k, -r, 0.0)
                pen.cubicTo(-r, -k, -k, -r, 0.0, -r)
                pen.cubicTo(k, -r, r, -k, r, 0.0)
                pen.path.close()
            }
            FlashCountKind.SQUARE -> {
                val h = 0.66
                roundedPolygon(pen, listOf(-h to -h, h to -h, h to h, -h to h), 0.2)
            }
            FlashCountKind.TRIANGLE -> {
                val points = (0 until 3).map { k ->
                    val angle = -PI / 2 + k * 2 * PI / 3
                    cos(angle) to sin(angle)
                }
                roundedPolygon(pen, points, 0.16)
            }
            FlashCountKind.DIAMOND -> roundedPolygon(pen, listOf(0.0 to -1.0, 0.7 to 0.0, 0.0 to 1.0, -0.7 to 0.0), 0.1)
            FlashCountKind.HEART -> {
                pen.moveTo(0.0, 0.785)
                pen.cubicTo(-0.432, 0.42, -0.912, 0.132, -0.912, -0.3)
                pen.cubicTo(-0.912, -0.78, -0.192, -0.924, 0.0, -0.492)
                pen.cubicTo(0.192, -0.924, 0.912, -0.78, 0.912, -0.3)
                pen.cubicTo(0.912, 0.132, 0.432, 0.42, 0.0, 0.785)
                pen.path.close()
            }
        }
        return pen.path
    }

    /**
     * A closed polygon with every corner rounded off by a circular arc of `cornerRadius` tangent to both
     * edges (which only ever pulls it inward), like Core Graphics' `addArc(tangent1End:tangent2End:)`.
     */
    private fun roundedPolygon(pen: Pen, points: List<Pair<Double, Double>>, cornerRadius: Double) {
        val first = points.first()
        val last = points.last()
        pen.moveTo((last.first + first.first) / 2, (last.second + first.second) / 2)
        for (index in points.indices) {
            val (px, py) = points[index]
            val (ax, ay) = points[(index - 1 + points.size) % points.size]
            val (bx, by) = points[(index + 1) % points.size]
            val la = hypot(ax - px, ay - py)
            val lb = hypot(bx - px, by - py)
            val ux = (ax - px) / la
            val uy = (ay - py) / la
            val vx = (bx - px) / lb
            val vy = (by - py) / lb
            val theta = acos((ux * vx + uy * vy).coerceIn(-1.0, 1.0)) // interior angle at the corner
            val d = cornerRadius / tan(theta / 2) // corner to each tangent point
            val sweep = PI - theta
            val handle = 4.0 / 3.0 * cornerRadius * tan(sweep / 4) // cubic control distance for the arc
            val t1x = px + ux * d
            val t1y = py + uy * d
            val t2x = px + vx * d
            val t2y = py + vy * d
            pen.lineTo(t1x, t1y)
            pen.cubicTo(t1x - ux * handle, t1y - uy * handle, t2x - vx * handle, t2y - vy * handle, t2x, t2y)
        }
        pen.path.close()
    }
}

internal object FlashCountPalette {
    /** One flat colour per colour index (`FlashCountPuzzle.COLOR_COUNT` of them). */
    val colors: List<Color>
        get() = listOf(SystemColors.red, SystemColors.orange, SystemColors.yellow, SystemColors.green,
            SystemColors.blue, SystemColors.purple, SystemColors.pink)

    /** Colour index used for the countdown glyph when targets come in mixed colours. */
    const val NEUTRAL_INDEX = 4

    fun color(index: Int): Color {
        val all = colors
        val n = all.size
        return all[((index % n) + n) % n]
    }
}
