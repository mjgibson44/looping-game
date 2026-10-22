package com.mgibson.loopinggame.games.numberorder

import kotlin.math.abs
import kotlin.math.hypot

/**
 * Shapes drift around the field and bounce off the walls and each other. The player taps them in
 * order; a wrong tap loses straight away.
 */
class NumberOrderModel(val puzzle: NumberOrderPuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    data class Item(
        val id: Int,
        val value: NumberOrderValue,
        val shape: Int,
        val color: Int,
        var x: Double,
        var y: Double,
        var vx: Double,
        var vy: Double,
        /** Model time when the item was correctly tapped (it then pops and leaves the field). */
        var tappedAt: Double? = null,
    ) {
        val isActive: Boolean get() = tappedAt == null
    }

    /** The items. Mutated in place by [step]; the list itself is never replaced. */
    val items: List<Item> = puzzle.items.mapIndexed { index, item ->
        Item(index, item.value, item.shape, item.color, item.x, item.y, item.vx, item.vy)
    }
    var time: Double = 0.0
        private set
    /** Correctly tapped item ids, in tap order. */
    var tapped: List<Int> = emptyList()
        private set
    /** The item tapped out of order, if the round was lost that way. */
    var wrongItem: Int? = null
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set
    /** Item ids in the order they must be tapped. */
    val order: List<Int> = puzzle.order

    val nextExpected: Int? get() = if (tapped.size < order.size) order[tapped.size] else null

    fun step(dt: Double) {
        time += dt
        if (outcome != Outcome.PLAYING) return
        val r = NumberOrderPuzzle.RADIUS
        val w = NumberOrderPuzzle.WIDTH
        val h = NumberOrderPuzzle.HEIGHT

        for (item in items) if (item.isActive) {
            item.x += item.vx * dt
            item.y += item.vy * dt
        }
        resolveCollisions()
        // Walls last, so a collision push can never leave a shape outside the field.
        for (item in items) if (item.isActive) {
            if (item.x < r) { item.x = r; item.vx = abs(item.vx) }
            if (item.x > w - r) { item.x = w - r; item.vx = -abs(item.vx) }
            if (item.y < r) { item.y = r; item.vy = abs(item.vy) }
            if (item.y > h - r) { item.y = h - r; item.vy = -abs(item.vy) }
        }
    }

    /**
     * Equal-mass elastic bounces: approaching pairs swap their velocity along the line between them,
     * and any overlap is pushed apart evenly.
     */
    private fun resolveCollisions() {
        val minDistance = 2 * NumberOrderPuzzle.RADIUS
        for (i in items.indices) {
            val a = items[i]
            if (!a.isActive) continue
            for (j in i + 1 until items.size) {
                val b = items[j]
                if (!b.isActive) continue
                val dx = b.x - a.x
                val dy = b.y - a.y
                val d = hypot(dx, dy)
                if (d >= minDistance || d <= 1e-9) continue
                val nx = dx / d
                val ny = dy / d
                val closing = (a.vx - b.vx) * nx + (a.vy - b.vy) * ny
                if (closing > 0) {
                    a.vx -= closing * nx
                    a.vy -= closing * ny
                    b.vx += closing * nx
                    b.vy += closing * ny
                }
                val push = (minDistance - d) / 2
                a.x -= nx * push
                a.y -= ny * push
                b.x += nx * push
                b.y += ny * push
            }
        }
    }

    /** The active item under a point in field units, if any (the nearest one when shapes overlap). */
    fun itemAt(x: Double, y: Double): Int? {
        val reach = NumberOrderPuzzle.RADIUS * TOUCH_SLOP
        return items
            .filter { it.isActive && hypot(it.x - x, it.y - y) <= reach }
            .minByOrNull { hypot(it.x - x, it.y - y) }
            ?.id
    }

    /** A tap in field units. Taps on empty space are ignored. */
    fun tap(x: Double, y: Double) {
        val id = itemAt(x, y) ?: return
        tapItem(id)
    }

    fun tapItem(id: Int) {
        if (outcome != Outcome.PLAYING || id !in items.indices || !items[id].isActive) return
        if (id == nextExpected) {
            items[id].tappedAt = time
            tapped = tapped + id
            if (tapped.size == order.size) outcome = Outcome.WON
        } else {
            wrongItem = id
            outcome = Outcome.LOST
        }
    }

    companion object {
        /** How long a tapped shape takes to pop. */
        const val POP_DURATION = 0.25
        /** Taps count if they land within this multiple of the collision radius. */
        const val TOUCH_SLOP = 1.25
    }
}
