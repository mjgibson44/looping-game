import CoreGraphics
import Foundation

/// Isometric projection shared by the renderer and the fairness check.
///
/// World axes: `x` runs to the screen's lower right, `y` to the lower left, `z` up. The viewer looks
/// along (-1, -1, -1), so the visible faces of a cube are its top, its +y face ("left") and its
/// +x face ("right"). Projected units: one cube edge is 1 unit long on screen.
enum CubeIso {
    static let cos30 = 0.8660254037844386

    enum Face: Int, CaseIterable {
        case top = 0
        /// The +y face, which faces the lower left of the screen.
        case left = 1
        /// The +x face, which faces the lower right of the screen.
        case right = 2
    }

    struct FaceRef: Hashable {
        let x: Int
        let y: Int
        let z: Int
        let face: Face
    }

    static func project(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
        CGPoint(x: (x - y) * cos30, y: (x + y) * 0.5 - z)
    }

    /// The face's four corners in projected units.
    static func polygon(_ ref: FaceRef) -> [CGPoint] {
        let x = Double(ref.x), y = Double(ref.y), z = Double(ref.z)
        switch ref.face {
        case .top:
            return [project(x, y, z + 1), project(x + 1, y, z + 1), project(x + 1, y + 1, z + 1), project(x, y + 1, z + 1)]
        case .left:
            return [project(x, y + 1, z), project(x + 1, y + 1, z), project(x + 1, y + 1, z + 1), project(x, y + 1, z + 1)]
        case .right:
            return [project(x + 1, y, z), project(x + 1, y + 1, z), project(x + 1, y + 1, z + 1), project(x + 1, y, z + 1)]
        }
    }

    /// The floor plate under the whole footprint.
    static func floorPolygon(size: Int) -> [CGPoint] {
        let n = Double(size)
        return [project(0, 0, 0), project(n, 0, 0), project(n, n, 0), project(0, n, 0)]
    }

    /// Every geometrically exposed face, in painter's order (back to front). Faces that touch a
    /// neighbouring cube are skipped since that cube is drawn later and would cover them anyway.
    static func exposedFaces(_ puzzle: CubeCountPuzzle) -> [FaceRef] {
        var cubes: [(x: Int, y: Int, z: Int)] = []
        for y in 0..<puzzle.size {
            for x in 0..<puzzle.size {
                for z in 0..<puzzle.height(x: x, y: y) { cubes.append((x, y, z)) }
            }
        }
        // x + y + z is a valid depth order for unit cubes on a grid: cubes with equal sums never
        // overlap in projection. Tie-break deterministically.
        cubes.sort { a, b in
            let da = a.x + a.y + a.z, db = b.x + b.y + b.z
            if da != db { return da < db }
            if a.z != b.z { return a.z < b.z }
            return a.x < b.x
        }
        var faces: [FaceRef] = []
        faces.reserveCapacity(cubes.count * 3)
        for c in cubes {
            if c.z == puzzle.height(x: c.x, y: c.y) - 1 { faces.append(FaceRef(x: c.x, y: c.y, z: c.z, face: .top)) }
            if puzzle.height(x: c.x, y: c.y + 1) <= c.z { faces.append(FaceRef(x: c.x, y: c.y, z: c.z, face: .left)) }
            if puzzle.height(x: c.x + 1, y: c.y) <= c.z { faces.append(FaceRef(x: c.x, y: c.y, z: c.z, face: .right)) }
        }
        return faces
    }

    /// Bounding box of the floor plate plus every exposed face, in projected units.
    static func bounds(_ puzzle: CubeCountPuzzle, faces: [FaceRef]) -> CGRect {
        var points = floorPolygon(size: puzzle.size)
        for face in faces { points.append(contentsOf: polygon(face)) }
        let xs = points.map(\.x), ys = points.map(\.y)
        let minX = xs.min() ?? 0, maxX = xs.max() ?? 0, minY = ys.min() ?? 0, maxY = ys.max() ?? 0
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

/// Rasterises the exposed faces into a coarse face-ID buffer using the painter's algorithm and
/// reports how much of each face survives (0...1).
struct CubeCountVisibility {
    let faces: [CubeIso.FaceRef]
    let visibleFraction: [Double]
    private let lookup: [CubeIso.FaceRef: Int]

    init(puzzle: CubeCountPuzzle, pixelsPerUnit: Double = 7) {
        let faces = CubeIso.exposedFaces(puzzle)
        let bounds = CubeIso.bounds(puzzle, faces: faces)
        let width = Int((bounds.width * pixelsPerUnit).rounded(.up)) + 1
        let height = Int((bounds.height * pixelsPerUnit).rounded(.up)) + 1
        var buffer = [Int32](repeating: -1, count: width * height)
        var total = [Int](repeating: 0, count: faces.count)

        for (id, face) in faces.enumerated() {
            // Edge functions a*x + b*y + c, oriented so the inside is >= 0.
            let poly = CubeIso.polygon(face).map {
                (x: ($0.x - bounds.minX) * pixelsPerUnit, y: ($0.y - bounds.minY) * pixelsPerUnit)
            }
            var area = 0.0
            for i in 0..<4 {
                let a = poly[i], b = poly[(i + 1) % 4]
                area += a.x * b.y - b.x * a.y
            }
            let orientation = area >= 0 ? 1.0 : -1.0
            var edges: [(a: Double, b: Double, c: Double)] = []
            for i in 0..<4 {
                let p = poly[i], q = poly[(i + 1) % 4]
                let a = -(q.y - p.y) * orientation, b = (q.x - p.x) * orientation
                edges.append((a, b, -(a * p.x + b * p.y)))
            }
            let xs = poly.map(\.x), ys = poly.map(\.y)
            let minPX = max(0, Int(xs.min()!.rounded(.down)))
            let maxPX = min(width - 1, Int(xs.max()!.rounded(.up)))
            let minPY = max(0, Int(ys.min()!.rounded(.down)))
            let maxPY = min(height - 1, Int(ys.max()!.rounded(.up)))
            guard minPX <= maxPX, minPY <= maxPY else { continue }
            let e0 = edges[0], e1 = edges[1], e2 = edges[2], e3 = edges[3]
            let tolerance = -1e-9
            for py in minPY...maxPY {
                let cy = Double(py) + 0.5
                for px in minPX...maxPX {
                    let cx = Double(px) + 0.5
                    if e0.a * cx + e0.b * cy + e0.c >= tolerance,
                       e1.a * cx + e1.b * cy + e1.c >= tolerance,
                       e2.a * cx + e2.b * cy + e2.c >= tolerance,
                       e3.a * cx + e3.b * cy + e3.c >= tolerance {
                        buffer[py * width + px] = Int32(id)
                        total[id] += 1
                    }
                }
            }
        }

        var visible = [Int](repeating: 0, count: faces.count)
        for id in buffer where id >= 0 { visible[Int(id)] += 1 }

        self.faces = faces
        self.visibleFraction = faces.indices.map { total[$0] > 0 ? Double(visible[$0]) / Double(total[$0]) : 0 }
        var lookup: [CubeIso.FaceRef: Int] = [:]
        for (id, face) in faces.enumerated() { lookup[face] = id }
        self.lookup = lookup
    }

    /// Visible fraction of a face, or 0 if the face is not exposed at all.
    func fraction(x: Int, y: Int, z: Int, face: CubeIso.Face) -> Double {
        guard let id = lookup[CubeIso.FaceRef(x: x, y: y, z: z, face: face)] else { return 0 }
        return visibleFraction[id]
    }
}

/// The fairness rule. A layout is fair when every non-empty column is both *seen* and *measurable*:
///
/// 1. **Seen**: at least `minTopVisible` of its top face survives occlusion.
/// 2. **Measurable**: its height can be read off the picture. In isometric view a top face alone is
///    ambiguous (a column one step further back and one cube taller projects to the same spot), so
///    a column must be *anchored* through one of its two front sides (+x or +y). The side is usable
///    when the neighbour on that side is no taller than the column and is itself anchored (the floor
///    beyond the footprint and empty cells count as anchored at height 0), and every cube face on
///    that side from the neighbour's height up to the column's top is at least `minSideVisible`
///    visible. The player can then count the edge-separated faces from the neighbour's top (or the
///    floor) up to this column's top. Columns are resolved front to back, so neighbours are decided first.
enum CubeCountFairness {
    static let minTopVisible = 0.6
    static let minSideVisible = 0.35

    static func isFair(_ puzzle: CubeCountPuzzle) -> Bool {
        guard !hasBuriedTop(puzzle) else { return false }
        return isFair(puzzle, visibility: CubeCountVisibility(puzzle: puzzle))
    }

    /// Cheap exact pre-check: a top at height h is completely hidden when some column k steps
    /// toward the viewer (along the x = y diagonal) reaches height h + k or more.
    static func hasBuriedTop(_ puzzle: CubeCountPuzzle) -> Bool {
        let n = puzzle.size
        for y in 0..<n {
            for x in 0..<n {
                let h = puzzle.height(x: x, y: y)
                guard h > 0 else { continue }
                var k = 1
                while x + k < n, y + k < n {
                    if puzzle.height(x: x + k, y: y + k) >= h + k { return true }
                    k += 1
                }
            }
        }
        return false
    }

    static func isFair(_ puzzle: CubeCountPuzzle, visibility: CubeCountVisibility) -> Bool {
        let n = puzzle.size
        var anchored = [Bool](repeating: false, count: n * n)
        // Front to back: larger x + y first.
        let order = (0..<(n * n)).sorted { a, b in
            let sa = a % n + a / n, sb = b % n + b / n
            return sa != sb ? sa > sb : a < b
        }
        func isAnchored(_ x: Int, _ y: Int) -> Bool {
            guard x >= 0, y >= 0, x < n, y < n else { return true }
            return anchored[y * n + x]
        }
        for index in order {
            let x = index % n, y = index / n
            let h = puzzle.height(x: x, y: y)
            if h == 0 {
                anchored[index] = true
                continue
            }
            guard visibility.fraction(x: x, y: y, z: h - 1, face: .top) >= minTopVisible else { return false }

            func anchoredVia(_ face: CubeIso.Face, nx: Int, ny: Int) -> Bool {
                let hn = puzzle.height(x: nx, y: ny)
                guard hn <= h, isAnchored(nx, ny) else { return false }
                return (hn..<h).allSatisfy { visibility.fraction(x: x, y: y, z: $0, face: face) >= minSideVisible }
            }
            guard anchoredVia(.right, nx: x + 1, ny: y) || anchoredVia(.left, nx: x, ny: y + 1) else { return false }
            anchored[index] = true
        }
        return true
    }
}
