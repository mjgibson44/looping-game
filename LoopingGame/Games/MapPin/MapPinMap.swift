import CoreGraphics
import Foundation

/// A continent's map as `scripts/make_map_atlas.py` stores it: shapes packed in base64, places as
/// tab-separated lines.
struct MapPinContinentData {
    let id: String
    let name: String
    let centerLon: Double
    let centerLat: Double
    let widthKm: Double
    let heightKm: Double
    let land: [String]
    let places: [String]
}

/// Something to find: a country or region (band 1 well known, 2 the rest), or a city (band 3 best
/// known ... 6 most obscure).
struct MapPinPlace: Equatable {
    let name: String
    /// The country, or the state for cities in big countries. Nil for regions.
    let hint: String?
    let band: Int
    let lat: Double
    let lon: Double
    /// Where it is on the map, 0...1 across and down.
    let point: CGPoint
    /// A region's outline rings, in map units. Empty for a city.
    let outline: [[CGPoint]]

    var isRegion: Bool { !outline.isEmpty }

    /// "Kenya", or "Kisumu, Kenya".
    var label: String { hint.map { "\(name), \($0)" } ?? name }
}

/// One continent's map: a Lambert azimuthal equal-area projection centred on it, cut to a
/// rectangle. Map units run 0...1 across (x) and down (y).
struct MapPinContinent: Identifiable {
    static let earthRadiusKm = 6371.0088

    let id: String
    let name: String
    let centerLon: Double
    let centerLat: Double
    let widthKm: Double
    let heightKm: Double
    let land: [[CGPoint]]
    let places: [MapPinPlace]

    /// Width over height.
    var aspect: Double { widthKm / heightKm }

    func places(inBand band: Int) -> [MapPinPlace] { places.filter { $0.band == band } }

    static let all: [MapPinContinent] = MapPinAtlas.continents.map { MapPinContinent(data: $0) }

    init(data: MapPinContinentData) {
        id = data.id
        name = data.name
        centerLon = data.centerLon
        centerLat = data.centerLat
        widthKm = data.widthKm
        heightKm = data.heightKm
        land = data.land.map { Self.unpack($0) }
        places = data.places
            .flatMap { $0.split(separator: "\n", omittingEmptySubsequences: true) }
            .compactMap { line in
                let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard f.count >= 8, let band = Int(f[0]), let lat = Double(f[3]), let lon = Double(f[4]),
                      let x = Double(f[5]), let y = Double(f[6]) else { return nil }
                return MapPinPlace(
                    name: f[1], hint: f[2].isEmpty ? nil : f[2], band: band, lat: lat, lon: lon,
                    point: CGPoint(x: x, y: y),
                    outline: f[7].split(separator: " ").map { Self.unpack(String($0)) }
                )
            }
    }

    /// Little-endian UInt16 pairs, 0...65535 across the map.
    private static func unpack(_ base64: String) -> [CGPoint] {
        guard let data = Data(base64Encoded: base64) else { return [] }
        let bytes = [UInt8](data)
        return stride(from: 0, to: bytes.count - 3, by: 4).map { i in
            let x = UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8
            let y = UInt16(bytes[i + 2]) | UInt16(bytes[i + 3]) << 8
            return CGPoint(x: Double(x) / 65535, y: Double(y) / 65535)
        }
    }

    // MARK: - Projection

    private var halfWidth: Double { widthKm / Self.earthRadiusKm / 2 }
    private var halfHeight: Double { heightKm / Self.earthRadiusKm / 2 }

    /// The map point of a latitude and longitude, in degrees.
    func point(lat: Double, lon: Double) -> CGPoint {
        let phi0 = centerLat * .pi / 180, lam = (lon - centerLon) * .pi / 180, phi = lat * .pi / 180
        let k = (2 / max(1e-12, 1 + sin(phi0) * sin(phi) + cos(phi0) * cos(phi) * cos(lam))).squareRoot()
        let x = k * cos(phi) * sin(lam)
        let y = k * (cos(phi0) * sin(phi) - sin(phi0) * cos(phi) * cos(lam))
        return CGPoint(x: 0.5 + x / (2 * halfWidth), y: 0.5 - y / (2 * halfHeight))
    }

    /// The latitude and longitude, in degrees, at a map point.
    func coordinate(at point: CGPoint) -> (lat: Double, lon: Double) {
        let x = (point.x - 0.5) * 2 * halfWidth, y = (0.5 - point.y) * 2 * halfHeight
        let phi0 = centerLat * .pi / 180
        let rho = (x * x + y * y).squareRoot()
        guard rho > 1e-12 else { return (centerLat, centerLon) }
        let c = 2 * asin(min(1, rho / 2))
        let lat = asin(min(1, max(-1, cos(c) * sin(phi0) + y * sin(c) * cos(phi0) / rho)))
        let lon = centerLon * .pi / 180 + atan2(x * sin(c), rho * cos(phi0) * cos(c) - y * sin(phi0) * sin(c))
        var lonDeg = lon * 180 / .pi
        if lonDeg > 180 { lonDeg -= 360 } else if lonDeg < -180 { lonDeg += 360 }
        return (lat * 180 / .pi, lonDeg)
    }

    /// Great-circle distance in km.
    static func distanceKm(_ a: (lat: Double, lon: Double), _ b: (lat: Double, lon: Double)) -> Double {
        let p1 = a.lat * .pi / 180, p2 = b.lat * .pi / 180
        let dp = p2 - p1, dl = (b.lon - a.lon) * .pi / 180
        let h = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * earthRadiusKm * asin(min(1, h.squareRoot()))
    }

    /// The map points `radiusKm` from a map point, all the way round.
    func circle(around center: CGPoint, radiusKm: Double, segments: Int = 48) -> [CGPoint] {
        let c = coordinate(at: center)
        let phi1 = c.lat * .pi / 180, lam1 = c.lon * .pi / 180, d = radiusKm / Self.earthRadiusKm
        return (0..<segments).map { i in
            let bearing = Double(i) / Double(segments) * 2 * .pi
            let phi2 = asin(sin(phi1) * cos(d) + cos(phi1) * sin(d) * cos(bearing))
            let lam2 = lam1 + atan2(sin(bearing) * sin(d) * cos(phi1), cos(d) - sin(phi1) * sin(phi2))
            return point(lat: phi2 * 180 / .pi, lon: lam2 * 180 / .pi)
        }
    }

    /// How far a map point is from a place, in km, and the nearest point of the place to it. A point
    /// inside a region is 0 km away.
    func distance(from p: CGPoint, to place: MapPinPlace) -> (km: Double, nearest: CGPoint) {
        guard place.isRegion else {
            return (Self.distanceKm(coordinate(at: p), (place.lat, place.lon)), place.point)
        }
        if place.outline.contains(where: { Self.contains($0, p) }) { return (0, p) }
        // The nearest point on the outline, measured with the map's own km scale on each axis.
        var best = place.point, bestDistance = Double.infinity
        for ring in place.outline {
            for i in ring.indices {
                let a = ring[i], b = ring[(i + 1) % ring.count]
                let q = nearestPoint(on: a, b, to: p)
                let dx = (q.x - p.x) * widthKm, dy = (q.y - p.y) * heightKm
                let d = dx * dx + dy * dy
                if d < bestDistance { bestDistance = d; best = q }
            }
        }
        return (Self.distanceKm(coordinate(at: p), coordinate(at: best)), best)
    }

    private func nearestPoint(on a: CGPoint, _ b: CGPoint, to p: CGPoint) -> CGPoint {
        let ax = a.x * widthKm, ay = a.y * heightKm, bx = b.x * widthKm, by = b.y * heightKm
        let px = p.x * widthKm, py = p.y * heightKm
        let dx = bx - ax, dy = by - ay, length = dx * dx + dy * dy
        let t = length > 0 ? min(1, max(0, ((px - ax) * dx + (py - ay) * dy) / length)) : 0
        return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    /// Even-odd point-in-polygon test.
    static func contains(_ ring: [CGPoint], _ p: CGPoint) -> Bool {
        var inside = false
        var j = ring.count - 1
        for i in ring.indices {
            let a = ring[i], b = ring[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x {
                inside.toggle()
            }
            j = i
        }
        return inside
    }
}
