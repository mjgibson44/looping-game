package com.mgibson.loopinggame.core

import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

/** A 2D point or vector in game units (Swift's `CGPoint`). */
data class Vec2(val x: Double, val y: Double) {
    operator fun plus(o: Vec2) = Vec2(x + o.x, y + o.y)
    operator fun minus(o: Vec2) = Vec2(x - o.x, y - o.y)
    operator fun times(s: Double) = Vec2(x * s, y * s)
    operator fun div(s: Double) = Vec2(x / s, y / s)
    operator fun unaryMinus() = Vec2(-x, -y)

    val length: Double get() = hypot(x, y)

    fun distance(to: Vec2): Double = (this - to).length

    fun dot(o: Vec2): Double = x * o.x + y * o.y

    companion object {
        val zero = Vec2(0.0, 0.0)

        /** Unit vector for an angle in radians (0 = +x, counter-clockwise in math space). */
        fun unit(angle: Double) = Vec2(cos(angle), sin(angle))
    }
}

/** An axis-aligned rectangle in game units (Swift's `CGRect`). */
data class Rect(val x: Double, val y: Double, val width: Double, val height: Double) {
    val minX get() = x
    val minY get() = y
    val maxX get() = x + width
    val maxY get() = y + height
    val midX get() = x + width / 2
    val midY get() = y + height / 2
    val center get() = Vec2(midX, midY)

    fun contains(p: Vec2) = p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY

    fun intersects(o: Rect) = minX < o.maxX && o.minX < maxX && minY < o.maxY && o.minY < maxY

    fun insetBy(dx: Double, dy: Double) = Rect(x + dx, y + dy, width - 2 * dx, height - 2 * dy)

    companion object {
        fun centered(center: Vec2, width: Double, height: Double) =
            Rect(center.x - width / 2, center.y - height / 2, width, height)
    }
}
