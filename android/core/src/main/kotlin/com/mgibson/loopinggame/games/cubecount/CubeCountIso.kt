package com.mgibson.loopinggame.games.cubecount

import com.mgibson.loopinggame.core.Rect
import com.mgibson.loopinggame.core.Vec2
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/**
 * Isometric projection shared by the renderer and the fairness check.
 *
 * World axes: `x` runs to the screen's lower right, `y` to the lower left, `z` up. The viewer looks
 * along (-1, -1, -1), so the visible faces of a cube are its top, its +y face ("left") and its +x face
 * ("right"). Projected units: one cube edge is 1 unit long on screen.
 */
object CubeIso {
    const val COS30 = 0.8660254037844386

    enum class Face {
        TOP,
        /** The +y face, which faces the lower left of the screen. */
        LEFT,
        /** The +x face, which faces the lower right of the screen. */
        RIGHT,
    }

    data class FaceRef(val x: Int, val y: Int, val z: Int, val face: Face)

    fun project(x: Double, y: Double, z: Double): Vec2 = Vec2((x - y) * COS30, (x + y) * 0.5 - z)

    /** The face's four corners in projected units. */
    fun polygon(ref: FaceRef): List<Vec2> {
        val x = ref.x.toDouble()
        val y = ref.y.toDouble()
        val z = ref.z.toDouble()
        return when (ref.face) {
            Face.TOP -> listOf(project(x, y, z + 1), project(x + 1, y, z + 1), project(x + 1, y + 1, z + 1), project(x, y + 1, z + 1))
            Face.LEFT -> listOf(project(x, y + 1, z), project(x + 1, y + 1, z), project(x + 1, y + 1, z + 1), project(x, y + 1, z + 1))
            Face.RIGHT -> listOf(project(x + 1, y, z), project(x + 1, y + 1, z), project(x + 1, y + 1, z + 1), project(x + 1, y, z + 1))
        }
    }

    /** The floor plate under the whole footprint. */
    fun floorPolygon(size: Int): List<Vec2> {
        val n = size.toDouble()
        return listOf(project(0.0, 0.0, 0.0), project(n, 0.0, 0.0), project(n, n, 0.0), project(0.0, n, 0.0))
    }

    /**
     * Every geometrically exposed face, in painter's order (back to front). Faces that touch a
     * neighbouring cube are skipped since that cube is drawn later and would cover them anyway.
     */
    fun exposedFaces(puzzle: CubeCountPuzzle): List<FaceRef> {
        data class Cube(val x: Int, val y: Int, val z: Int)

        val cubes = mutableListOf<Cube>()
        for (y in 0 until puzzle.size) {
            for (x in 0 until puzzle.size) {
                for (z in 0 until puzzle.height(x, y)) cubes += Cube(x, y, z)
            }
        }
        // x + y + z is a valid depth order for unit cubes on a grid: cubes with equal sums never
        // overlap in projection. Tie-break deterministically.
        cubes.sortWith(compareBy<Cube>({ it.x + it.y + it.z }, { it.z }, { it.x }))
        val faces = ArrayList<FaceRef>(cubes.size * 3)
        for (c in cubes) {
            if (c.z == puzzle.height(c.x, c.y) - 1) faces += FaceRef(c.x, c.y, c.z, Face.TOP)
            if (puzzle.height(c.x, c.y + 1) <= c.z) faces += FaceRef(c.x, c.y, c.z, Face.LEFT)
            if (puzzle.height(c.x + 1, c.y) <= c.z) faces += FaceRef(c.x, c.y, c.z, Face.RIGHT)
        }
        return faces
    }

    /** Bounding box of the floor plate plus every exposed face, in projected units. */
    fun bounds(puzzle: CubeCountPuzzle, faces: List<FaceRef>): Rect {
        val points = floorPolygon(puzzle.size).toMutableList()
        for (face in faces) points += polygon(face)
        val minX = points.minOf { it.x }
        val maxX = points.maxOf { it.x }
        val minY = points.minOf { it.y }
        val maxY = points.maxOf { it.y }
        return Rect(minX, minY, maxX - minX, maxY - minY)
    }
}

/**
 * Rasterises the picture into a coarse face-ID buffer using the painter's algorithm: the floor cells
 * of empty columns first, then the exposed faces back to front. It reports how much of each face
 * survives (0...1), how much of the edge between two faces shows, and how much of a cube that isn't
 * there would show if it were.
 */
class CubeCountVisibility(puzzle: CubeCountPuzzle, private val pixelsPerUnit: Double = 8.0) {
    val faces: List<CubeIso.FaceRef>
    val visibleFraction: List<Double>
    private val size: Int = puzzle.size
    private val levels: Int = (puzzle.heights.maxOrNull() ?: 0) + 1
    /** Face ID by position (see [slot]), or -1 when that face isn't drawn. */
    private val lookup: IntArray
    /** Per face ID: x + y + z of its cube, or `Int.MIN_VALUE` for a floor cell. */
    private val depth: IntArray
    private val buffer: IntArray
    private val width: Int
    private val height: Int
    private val origin: Vec2

    init {
        // The floor is below every cube, so its cells go first.
        val all = mutableListOf<CubeIso.FaceRef>()
        for (y in 0 until puzzle.size) {
            for (x in 0 until puzzle.size) if (puzzle.height(x, y) == 0) all += floor(x, y)
        }
        all += CubeIso.exposedFaces(puzzle)
        // One extra unit on top, so a cube imagined on an empty back cell stays inside the buffer.
        val bounds = CubeIso.bounds(puzzle, all).insetBy(0.0, -1.0)
        width = ceil(bounds.width * pixelsPerUnit).toInt() + 1
        height = ceil(bounds.height * pixelsPerUnit).toInt() + 1
        origin = Vec2(bounds.x, bounds.y)

        val buffer = IntArray(width * height) { -1 }
        val total = IntArray(all.size)
        for ((id, face) in all.withIndex()) {
            total[id] = rasterise(CubeIso.polygon(face), origin, pixelsPerUnit, width, height) { pixel -> buffer[pixel] = id }
        }
        val visible = IntArray(all.size)
        for (id in buffer) if (id >= 0) visible[id] += 1

        faces = all
        this.buffer = buffer
        visibleFraction = all.indices.map { if (total[it] > 0) visible[it].toDouble() / total[it] else 0.0 }
        depth = IntArray(all.size) { if (all[it].z < 0) Int.MIN_VALUE else all[it].x + all[it].y + all[it].z }
        val lookup = IntArray(size * size * (levels + 1) * 3) { -1 }
        for ((id, face) in all.withIndex()) lookup[slot(face, size)] = id
        this.lookup = lookup
    }

    private fun id(face: CubeIso.FaceRef): Int {
        if (face.x < 0 || face.y < 0 || face.x >= size || face.y >= size || face.z < -1 || face.z >= levels) return -1
        return lookup[slot(face, size)]
    }

    /** Visible fraction of a face, or 0 if the face is not exposed at all. */
    fun fraction(x: Int, y: Int, z: Int, face: CubeIso.Face): Double = fraction(CubeIso.FaceRef(x, y, z, face))

    fun fraction(face: CubeIso.FaceRef): Double {
        val id = id(face)
        return if (id < 0) 0.0 else visibleFraction[id]
    }

    /**
     * How much of the edge where `upper` sits on `lower` can be seen (0...1): the share of the edge's
     * width where a pixel of `upper` has a pixel of `lower` right below it. Every edge this is asked
     * about is one cube wide and has `upper` above it on screen and `lower` below it.
     */
    fun junction(upper: CubeIso.FaceRef, lower: CubeIso.FaceRef): Double {
        val up = id(upper)
        val down = id(lower)
        if (up < 0 || down < 0) return 0.0
        // Only the upper face's bounding box can hold its pixels.
        val corners = CubeIso.polygon(upper)
        val xs = corners.map { (it.x - origin.x) * pixelsPerUnit }
        val ys = corners.map { (it.y - origin.y) * pixelsPerUnit }
        val minPX = max(0, xs.min().toInt() - 1)
        val maxPX = min(width - 1, xs.max().toInt() + 1)
        val minPY = max(0, ys.min().toInt() - 1)
        val maxPY = min(height - 2, ys.max().toInt() + 1)
        if (minPX > maxPX || minPY > maxPY) return 0.0
        var columns = 0
        for (px in minPX..maxPX) {
            var py = minPY
            while (py <= maxPY) {
                if (buffer[py * width + px] == up && buffer[(py + 1) * width + px] == down) {
                    columns++
                    break
                }
                py++
            }
        }
        return min(1.0, columns / (CubeIso.COS30 * pixelsPerUnit))
    }

    /**
     * The share of a cube imagined at (x, y, 0) that would show if it were there: the pixels inside its
     * outline that nothing in front of it covers. Cubes with a larger x + y + z are in front; the floor
     * and the cubes behind would be covered by it.
     */
    fun ghostVisibility(x: Int, y: Int): Double {
        val dx = x.toDouble()
        val dy = y.toDouble()
        // The cube's outline is a hexagon.
        val outline = listOf(
            CubeIso.project(dx, dy, 1.0), CubeIso.project(dx + 1, dy, 1.0), CubeIso.project(dx + 1, dy, 0.0),
            CubeIso.project(dx + 1, dy + 1, 0.0), CubeIso.project(dx, dy + 1, 0.0), CubeIso.project(dx, dy + 1, 1.0),
        )
        var shown = 0
        val front = x + y
        val inside = rasterise(outline, origin, pixelsPerUnit, width, height) { pixel ->
            val id = buffer[pixel]
            if (id < 0 || depth[id] <= front) shown++
        }
        return if (inside > 0) shown.toDouble() / inside else 0.0
    }

    companion object {
        /** The floor cell of an empty column, as a face: a top face one level below the floor. */
        fun floor(x: Int, y: Int) = CubeIso.FaceRef(x, y, -1, CubeIso.Face.TOP)

        /** Index into `lookup`: floor cells sit on level 0 and cube faces on level z + 1. */
        private fun slot(face: CubeIso.FaceRef, size: Int): Int =
            (((face.z + 1) * size + face.y) * size + face.x) * 3 + face.face.ordinal

        /**
         * Calls `body` with the index of every buffer pixel whose centre is inside the convex polygon,
         * and returns how many there were.
         */
        private inline fun rasterise(
            polygon: List<Vec2>, origin: Vec2, scale: Double, width: Int, height: Int, body: (Int) -> Unit,
        ): Int {
            // Edge functions a*x + b*y + c, oriented so the inside is >= 0.
            val poly = polygon.map { Vec2((it.x - origin.x) * scale, (it.y - origin.y) * scale) }
            var area = 0.0
            for (i in poly.indices) {
                val a = poly[i]
                val b = poly[(i + 1) % poly.size]
                area += a.x * b.y - b.x * a.y
            }
            val orientation = if (area >= 0) 1.0 else -1.0
            val ea = DoubleArray(poly.size)
            val eb = DoubleArray(poly.size)
            val ec = DoubleArray(poly.size)
            var minX = Double.POSITIVE_INFINITY
            var maxX = Double.NEGATIVE_INFINITY
            var minY = Double.POSITIVE_INFINITY
            var maxY = Double.NEGATIVE_INFINITY
            for (i in poly.indices) {
                val p = poly[i]
                val q = poly[(i + 1) % poly.size]
                val a = -(q.y - p.y) * orientation
                val b = (q.x - p.x) * orientation
                ea[i] = a
                eb[i] = b
                ec[i] = -(a * p.x + b * p.y)
                minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y)
            }
            val minPX = max(0, floor(minX).toInt())
            val maxPX = min(width - 1, ceil(maxX).toInt())
            val minPY = max(0, floor(minY).toInt())
            val maxPY = min(height - 1, ceil(maxY).toInt())
            if (minPX > maxPX || minPY > maxPY) return 0
            var count = 0
            for (py in minPY..maxPY) {
                // Each edge bounds the row's pixel centres cx from one side: a * cx >= -(b * cy + c).
                val cy = py + 0.5
                var lo = minPX + 0.5
                var hi = maxPX + 0.5
                for (e in ea.indices) {
                    val rest = -(eb[e] * cy + ec[e]) - 1e-9
                    if (ea[e] > 1e-12) {
                        lo = max(lo, rest / ea[e])
                    } else if (ea[e] < -1e-12) {
                        hi = min(hi, rest / ea[e])
                    } else if (rest > 0) {
                        hi = Double.NEGATIVE_INFINITY // a horizontal edge with the row outside it
                    }
                }
                if (lo > hi) continue
                val first = max(minPX, ceil(lo - 0.5).toInt())
                val last = min(maxPX, floor(hi - 0.5).toInt())
                if (first > last) continue
                val row = py * width
                for (px in first..last) body(row + px)
                count += last - first + 1
            }
            return count
        }
    }
}

/**
 * The fairness rule: a layout is fair when the picture has only one reading, so the count can be
 * worked out for certain.
 *
 * In isometric view a column's top alone is ambiguous: sliding a column one step back (−x, −y) and one
 * cube down projects to the same picture, so a tower whose foot is hidden could stand on any of several
 * cells at several heights. A column is only pinned down where it visibly meets a surface whose height
 * is already known. So every non-empty column must be:
 *
 * 1. **Seen**: at least `MIN_TOP_VISIBLE` of its top face survives occlusion.
 * 2. **Anchored** through one of its two front sides (+x or +y). The neighbour on that side must be no
 *    taller and itself anchored (empty cells and the floor beyond the footprint count, at height 0).
 *    Every cube face on that side from the neighbour's height up to the top must be at least
 *    `MIN_SIDE_VISIBLE` visible, and every edge along the way must show over at least `MIN_JUNCTION` of
 *    its width: the column's foot on the neighbour's top (or on the floor), each edge between stacked
 *    faces, and the top's front edge.
 *
 * And every empty cell must be **provably empty**: a cube standing on it would show at least
 * `MIN_GHOST_VISIBLE` of itself, so no cube can hide behind the pile.
 *
 * Columns are resolved front to back, so neighbours are decided first.
 */
object CubeCountFairness {
    const val MIN_TOP_VISIBLE = 0.6
    const val MIN_SIDE_VISIBLE = 0.4
    const val MIN_JUNCTION = 0.35
    const val MIN_GHOST_VISIBLE = 0.25

    fun isFair(puzzle: CubeCountPuzzle): Boolean = problem(puzzle) == null

    fun isFair(puzzle: CubeCountPuzzle, visibility: CubeCountVisibility): Boolean = problem(puzzle, visibility) == null

    /** The first cell (row-major index) that breaks the rule, or null when the layout is fair. */
    fun problem(puzzle: CubeCountPuzzle): Int? {
        buriedTop(puzzle)?.let { return it }
        return problem(puzzle, CubeCountVisibility(puzzle))
    }

    fun hasBuriedTop(puzzle: CubeCountPuzzle): Boolean = buriedTop(puzzle) != null

    /**
     * Cheap exact pre-check: a top at height h is completely hidden when some column k steps toward the
     * viewer (along the x = y diagonal) reaches height h + k or more.
     */
    fun buriedTop(puzzle: CubeCountPuzzle): Int? {
        val n = puzzle.size
        for (y in 0 until n) {
            for (x in 0 until n) {
                val h = puzzle.height(x, y)
                if (h <= 0) continue
                var k = 1
                while (x + k < n && y + k < n) {
                    if (puzzle.height(x + k, y + k) >= h + k) return y * n + x
                    k++
                }
            }
        }
        return null
    }

    fun problem(puzzle: CubeCountPuzzle, visibility: CubeCountVisibility): Int? {
        val n = puzzle.size
        for (y in 0 until n) {
            for (x in 0 until n) {
                if (puzzle.height(x, y) != 0) continue
                if (visibility.ghostVisibility(x, y) < MIN_GHOST_VISIBLE) return y * n + x
            }
        }

        val anchored = BooleanArray(n * n)
        // Front to back: larger x + y first.
        val order = (0 until n * n).sortedWith { a, b ->
            val sa = a % n + a / n
            val sb = b % n + b / n
            if (sa != sb) sb.compareTo(sa) else a.compareTo(b)
        }
        fun isAnchored(x: Int, y: Int): Boolean {
            if (x < 0 || y < 0 || x >= n || y >= n) return true
            return anchored[y * n + x]
        }
        for (index in order) {
            val x = index % n
            val y = index / n
            val h = puzzle.height(x, y)
            if (h == 0) {
                anchored[index] = true
                continue
            }
            val top = CubeIso.FaceRef(x, y, h - 1, CubeIso.Face.TOP)
            if (visibility.fraction(top) < MIN_TOP_VISIBLE) return index

            fun anchoredVia(side: CubeIso.Face, nx: Int, ny: Int): Boolean {
                val hn = puzzle.height(nx, ny)
                if (hn > h || !isAnchored(nx, ny)) return false
                // The known surface the column rises from. Beyond the footprint there is none to check:
                // nothing can stand in front of the column's outer faces there.
                val base: CubeIso.FaceRef? = when {
                    nx >= n || ny >= n -> null
                    hn == 0 -> CubeCountVisibility.floor(nx, ny)
                    else -> CubeIso.FaceRef(nx, ny, hn - 1, CubeIso.Face.TOP)
                }
                val sides = (hn until h).map { CubeIso.FaceRef(x, y, it, side) }
                if (!sides.all { visibility.fraction(it) >= MIN_SIDE_VISIBLE }) return false
                // Bottom to top: the base, each side face, then the top.
                val chain = listOfNotNull(base) + sides + top
                return chain.zipWithNext().all { (lower, upper) -> visibility.junction(upper, lower) >= MIN_JUNCTION }
            }
            if (!anchoredVia(CubeIso.Face.RIGHT, x + 1, y) && !anchoredVia(CubeIso.Face.LEFT, x, y + 1)) return index
            anchored[index] = true
        }
        return null
    }
}
