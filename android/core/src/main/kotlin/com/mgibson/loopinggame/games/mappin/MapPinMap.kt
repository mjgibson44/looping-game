package com.mgibson.loopinggame.games.mappin

import com.mgibson.loopinggame.core.Vec2
import java.util.Base64
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/** A continent's map as `scripts/make_map_atlas.py` stores it: shapes packed in base64, places as tab-separated lines. */
class MapPinContinentData(
    val id: String,
    val name: String,
    val centerLon: Double,
    val centerLat: Double,
    val widthKm: Double,
    val heightKm: Double,
    val land: List<String>,
    val places: List<String>,
)

/** A latitude and longitude, in degrees. */
data class LatLon(val lat: Double, val lon: Double)

/**
 * Something to find: a country or region (band 1 well known, 2 the rest), or a city (band 3 best
 * known ... 6 most obscure).
 */
data class MapPinPlace(
    val name: String,
    /** The country, or the state for cities in big countries. Null for regions. */
    val hint: String?,
    val band: Int,
    val lat: Double,
    val lon: Double,
    /** Where it is on the map, 0...1 across and down. */
    val point: Vec2,
    /** A region's outline rings, in map units. Empty for a city. */
    val outline: List<List<Vec2>>,
) {
    val isRegion: Boolean get() = outline.isNotEmpty()

    /** "Kenya", or "Kisumu, Kenya". */
    val label: String get() = hint?.let { "$name, $it" } ?: name
}

/**
 * One continent's map: a Lambert azimuthal equal-area projection centred on it, cut to a
 * rectangle. Map units run 0...1 across (x) and down (y).
 */
class MapPinContinent(data: MapPinContinentData) {
    val id = data.id
    val name = data.name
    val centerLon = data.centerLon
    val centerLat = data.centerLat
    val widthKm = data.widthKm
    val heightKm = data.heightKm
    val land: List<List<Vec2>> = data.land.map(::unpack)
    val places: List<MapPinPlace> = data.places
        .flatMap { it.split("\n") }
        .filter { it.isNotEmpty() }
        .mapNotNull { line ->
            val f = line.split("\t")
            if (f.size < 8) return@mapNotNull null
            MapPinPlace(
                name = f[1],
                hint = f[2].ifEmpty { null },
                band = f[0].toInt(),
                lat = f[3].toDouble(),
                lon = f[4].toDouble(),
                point = Vec2(f[5].toDouble(), f[6].toDouble()),
                outline = f[7].split(" ").filter { it.isNotEmpty() }.map(::unpack),
            )
        }

    /** Width over height. */
    val aspect: Double get() = widthKm / heightKm

    fun places(band: Int): List<MapPinPlace> = places.filter { it.band == band }

    private val halfWidth get() = widthKm / EARTH_RADIUS_KM / 2
    private val halfHeight get() = heightKm / EARTH_RADIUS_KM / 2

    /** The map point of a latitude and longitude, in degrees. */
    fun point(lat: Double, lon: Double): Vec2 {
        val phi0 = Math.toRadians(centerLat)
        val lam = Math.toRadians(lon - centerLon)
        val phi = Math.toRadians(lat)
        val k = sqrt(2 / max(1e-12, 1 + sin(phi0) * sin(phi) + cos(phi0) * cos(phi) * cos(lam)))
        val x = k * cos(phi) * sin(lam)
        val y = k * (cos(phi0) * sin(phi) - sin(phi0) * cos(phi) * cos(lam))
        return Vec2(0.5 + x / (2 * halfWidth), 0.5 - y / (2 * halfHeight))
    }

    /** The latitude and longitude at a map point. */
    fun coordinate(at: Vec2): LatLon {
        val x = (at.x - 0.5) * 2 * halfWidth
        val y = (0.5 - at.y) * 2 * halfHeight
        val phi0 = Math.toRadians(centerLat)
        val rho = sqrt(x * x + y * y)
        if (rho <= 1e-12) return LatLon(centerLat, centerLon)
        val c = 2 * asin(min(1.0, rho / 2))
        val lat = asin(min(1.0, max(-1.0, cos(c) * sin(phi0) + y * sin(c) * cos(phi0) / rho)))
        val lon = Math.toRadians(centerLon) + atan2(x * sin(c), rho * cos(phi0) * cos(c) - y * sin(phi0) * sin(c))
        var lonDeg = Math.toDegrees(lon)
        if (lonDeg > 180) lonDeg -= 360 else if (lonDeg < -180) lonDeg += 360
        return LatLon(Math.toDegrees(lat), lonDeg)
    }

    /** The map points `radiusKm` from a map point, all the way round. */
    fun circle(around: Vec2, radiusKm: Double, segments: Int = 48): List<Vec2> {
        val c = coordinate(around)
        val phi1 = Math.toRadians(c.lat)
        val lam1 = Math.toRadians(c.lon)
        val d = radiusKm / EARTH_RADIUS_KM
        return (0 until segments).map { i ->
            val bearing = i.toDouble() / segments * 2 * Math.PI
            val phi2 = asin(sin(phi1) * cos(d) + cos(phi1) * sin(d) * cos(bearing))
            val lam2 = lam1 + atan2(sin(bearing) * sin(d) * cos(phi1), cos(d) - sin(phi1) * sin(phi2))
            point(Math.toDegrees(phi2), Math.toDegrees(lam2))
        }
    }

    /** How far a map point is from a place, in km, and the nearest point of the place. Inside a region is 0 km. */
    fun distance(from: Vec2, to: MapPinPlace): Pair<Double, Vec2> {
        if (!to.isRegion) return distanceKm(coordinate(from), LatLon(to.lat, to.lon)) to to.point
        if (to.outline.any { contains(it, from) }) return 0.0 to from
        // The nearest point on the outline, measured with the map's own km scale on each axis.
        var best = to.point
        var bestDistance = Double.POSITIVE_INFINITY
        for (ring in to.outline) {
            for (i in ring.indices) {
                val q = nearestPoint(ring[i], ring[(i + 1) % ring.size], from)
                val dx = (q.x - from.x) * widthKm
                val dy = (q.y - from.y) * heightKm
                val d = dx * dx + dy * dy
                if (d < bestDistance) {
                    bestDistance = d
                    best = q
                }
            }
        }
        return distanceKm(coordinate(from), coordinate(best)) to best
    }

    private fun nearestPoint(a: Vec2, b: Vec2, p: Vec2): Vec2 {
        val ax = a.x * widthKm; val ay = a.y * heightKm
        val bx = b.x * widthKm; val by = b.y * heightKm
        val px = p.x * widthKm; val py = p.y * heightKm
        val dx = bx - ax; val dy = by - ay
        val length = dx * dx + dy * dy
        val t = if (length > 0) min(1.0, max(0.0, ((px - ax) * dx + (py - ay) * dy) / length)) else 0.0
        return Vec2(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
    }

    companion object {
        const val EARTH_RADIUS_KM = 6371.0088

        val all: List<MapPinContinent> by lazy { MapPinAtlas.continents.map(::MapPinContinent) }

        /** Little-endian UInt16 pairs, 0...65535 across the map. */
        private fun unpack(base64: String): List<Vec2> {
            val bytes = Base64.getDecoder().decode(base64)
            fun u16(i: Int) = (bytes[i].toInt() and 0xFF) or ((bytes[i + 1].toInt() and 0xFF) shl 8)
            return (0 until bytes.size / 4).map { Vec2(u16(it * 4) / 65535.0, u16(it * 4 + 2) / 65535.0) }
        }

        /** Great-circle distance in km. */
        fun distanceKm(a: LatLon, b: LatLon): Double {
            val p1 = Math.toRadians(a.lat)
            val p2 = Math.toRadians(b.lat)
            val dp = p2 - p1
            val dl = Math.toRadians(b.lon - a.lon)
            val h = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
            return 2 * EARTH_RADIUS_KM * asin(min(1.0, sqrt(h)))
        }

        /** Even-odd point-in-polygon test. */
        fun contains(ring: List<Vec2>, p: Vec2): Boolean {
            var inside = false
            var j = ring.size - 1
            for (i in ring.indices) {
                val a = ring[i]
                val b = ring[j]
                if ((a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x) inside = !inside
                j = i
            }
            return inside
        }
    }
}
