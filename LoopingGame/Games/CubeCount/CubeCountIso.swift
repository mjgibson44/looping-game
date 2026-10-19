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

/// Rasterises the picture into a coarse face-ID buffer using the painter's algorithm: the floor
/// cells of empty columns first, then the exposed faces back to front. It reports how much of each
/// face survives (0...1), how much of the edge between two faces shows, and how much of a cube
/// that isn't there would show if it were.
struct CubeCountVisibility {
    let faces: [CubeIso.FaceRef]
    let visibleFraction: [Double]
    private let size: Int
    private let levels: Int
    /// Face ID by position (see `slot`), or -1 when that face isn't drawn.
    private let lookup: [Int32]
    /// Per face ID: x + y + z of its cube, or `Int.min` for a floor cell.
    private let depth: [Int]
    private let buffer: [Int32]
    private let width: Int
    private let height: Int
    private let origin: CGPoint
    private let pixelsPerUnit: Double

    /// The floor cell of an empty column, as a face: a top face one level below the floor.
    static func floor(x: Int, y: Int) -> CubeIso.FaceRef { CubeIso.FaceRef(x: x, y: y, z: -1, face: .top) }

    init(puzzle: CubeCountPuzzle, pixelsPerUnit: Double = 8) {
        // The floor is below every cube, so its cells go first.
        var faces: [CubeIso.FaceRef] = []
        for y in 0..<puzzle.size {
            for x in 0..<puzzle.size where puzzle.height(x: x, y: y) == 0 {
                faces.append(Self.floor(x: x, y: y))
            }
        }
        faces += CubeIso.exposedFaces(puzzle)
        // One extra unit on top, so a cube imagined on an empty back cell stays inside the buffer.
        let bounds = CubeIso.bounds(puzzle, faces: faces).insetBy(dx: 0, dy: -1)
        width = Int((bounds.width * pixelsPerUnit).rounded(.up)) + 1
        height = Int((bounds.height * pixelsPerUnit).rounded(.up)) + 1
        origin = bounds.origin
        self.pixelsPerUnit = pixelsPerUnit
        size = puzzle.size
        levels = (puzzle.heights.max() ?? 0) + 1

        var buffer = [Int32](repeating: -1, count: width * height)
        var total = [Int](repeating: 0, count: faces.count)
        for (id, face) in faces.enumerated() {
            let stamp = Int32(id)
            let count = Self.rasterise(CubeIso.polygon(face), origin: origin, scale: pixelsPerUnit, width: width, height: height) { pixel in
                buffer[pixel] = stamp
            }
            total[id] = count
        }
        var visible = [Int](repeating: 0, count: faces.count)
        for id in buffer where id >= 0 { visible[Int(id)] += 1 }

        self.faces = faces
        self.buffer = buffer
        visibleFraction = faces.indices.map { total[$0] > 0 ? Double(visible[$0]) / Double(total[$0]) : 0 }
        depth = faces.map { $0.z < 0 ? Int.min : $0.x + $0.y + $0.z }
        var lookup = [Int32](repeating: -1, count: size * size * (levels + 1) * 3)
        for (id, face) in faces.enumerated() { lookup[Self.slot(face, size: size)] = Int32(id) }
        self.lookup = lookup
    }

    /// Index into `lookup`: floor cells sit on level 0 and cube faces on level z + 1.
    private static func slot(_ face: CubeIso.FaceRef, size: Int) -> Int {
        (((face.z + 1) * size + face.y) * size + face.x) * 3 + face.face.rawValue
    }

    private func id(of face: CubeIso.FaceRef) -> Int32 {
        guard face.x >= 0, face.y >= 0, face.x < size, face.y < size, face.z >= -1, face.z < levels else { return -1 }
        return lookup[Self.slot(face, size: size)]
    }

    /// Calls `body` with the index of every buffer pixel whose centre is inside the convex polygon,
    /// and returns how many there were.
    @discardableResult
    private static func rasterise(
        _ polygon: [CGPoint], origin: CGPoint, scale: Double, width: Int, height: Int, body: (Int) -> Void
    ) -> Int {
        // Edge functions a*x + b*y + c, oriented so the inside is >= 0.
        let poly = polygon.map { CGPoint(x: ($0.x - origin.x) * scale, y: ($0.y - origin.y) * scale) }
        var area = 0.0
        for i in poly.indices {
            let a = poly[i], b = poly[(i + 1) % poly.count]
            area += a.x * b.y - b.x * a.y
        }
        let orientation = area >= 0 ? 1.0 : -1.0
        var ea: [Double] = [], eb: [Double] = [], ec: [Double] = []
        var minX = Double.infinity, maxX = -Double.infinity, minY = Double.infinity, maxY = -Double.infinity
        for i in poly.indices {
            let p = poly[i], q = poly[(i + 1) % poly.count]
            let a = -(q.y - p.y) * orientation, b = (q.x - p.x) * orientation
            ea.append(a)
            eb.append(b)
            ec.append(-(a * p.x + b * p.y))
            minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        let minPX = max(0, Int(minX.rounded(.down))), maxPX = min(width - 1, Int(maxX.rounded(.up)))
        let minPY = max(0, Int(minY.rounded(.down))), maxPY = min(height - 1, Int(maxY.rounded(.up)))
        guard minPX <= maxPX, minPY <= maxPY else { return 0 }
        var count = 0
        for py in minPY...maxPY {
            // Each edge bounds the row's pixel centres cx from one side: a * cx >= -(b * cy + c).
            let cy = Double(py) + 0.5
            var lo = Double(minPX) + 0.5, hi = Double(maxPX) + 0.5
            for e in ea.indices {
                let rest = -(eb[e] * cy + ec[e]) - 1e-9
                if ea[e] > 1e-12 {
                    lo = max(lo, rest / ea[e])
                } else if ea[e] < -1e-12 {
                    hi = min(hi, rest / ea[e])
                } else if rest > 0 {
                    hi = -.infinity  // a horizontal edge with the row outside it
                }
            }
            guard lo <= hi else { continue }
            let first = max(minPX, Int((lo - 0.5).rounded(.up))), last = min(maxPX, Int((hi - 0.5).rounded(.down)))
            guard first <= last else { continue }
            let row = py * width
            for px in first...last { body(row + px) }
            count += last - first + 1
        }
        return count
    }

    /// Visible fraction of a face, or 0 if the face is not exposed at all.
    func fraction(x: Int, y: Int, z: Int, face: CubeIso.Face) -> Double {
        fraction(CubeIso.FaceRef(x: x, y: y, z: z, face: face))
    }

    func fraction(_ face: CubeIso.FaceRef) -> Double {
        let id = id(of: face)
        return id < 0 ? 0 : visibleFraction[Int(id)]
    }

    /// How much of the edge where `upper` sits on `lower` can be seen (0...1): the share of the
    /// edge's width where a pixel of `upper` has a pixel of `lower` right below it. Every edge this
    /// is asked about is one cube wide and has `upper` above it on screen and `lower` below it.
    func junction(upper: CubeIso.FaceRef, lower: CubeIso.FaceRef) -> Double {
        let up = id(of: upper), down = id(of: lower)
        guard up >= 0, down >= 0 else { return 0 }
        // Only the upper face's bounding box can hold its pixels.
        let corners = CubeIso.polygon(upper)
        let xs = corners.map { ($0.x - origin.x) * pixelsPerUnit }, ys = corners.map { ($0.y - origin.y) * pixelsPerUnit }
        let minPX = max(0, Int(xs.min()!) - 1), maxPX = min(width - 1, Int(xs.max()!) + 1)
        let minPY = max(0, Int(ys.min()!) - 1), maxPY = min(height - 2, Int(ys.max()!) + 1)
        guard minPX <= maxPX, minPY <= maxPY else { return 0 }
        var columns = 0
        for px in minPX...maxPX {
            var py = minPY
            while py <= maxPY {
                if buffer[py * width + px] == up && buffer[(py + 1) * width + px] == down {
                    columns += 1
                    break
                }
                py += 1
            }
        }
        return min(1, Double(columns) / (CubeIso.cos30 * pixelsPerUnit))
    }

    /// The share of a cube imagined at (x, y, 0) that would show if it were there: the pixels inside
    /// its outline that nothing in front of it covers. Cubes with a larger x + y + z are in front;
    /// the floor and the cubes behind would be covered by it.
    func ghostVisibility(x: Int, y: Int) -> Double {
        let dx = Double(x), dy = Double(y)
        // The cube's outline is a hexagon.
        let outline = [
            CubeIso.project(dx, dy, 1), CubeIso.project(dx + 1, dy, 1), CubeIso.project(dx + 1, dy, 0),
            CubeIso.project(dx + 1, dy + 1, 0), CubeIso.project(dx, dy + 1, 0), CubeIso.project(dx, dy + 1, 1),
        ]
        var shown = 0
        let front = x + y
        let inside = Self.rasterise(outline, origin: origin, scale: pixelsPerUnit, width: width, height: height) { pixel in
            let id = Int(buffer[pixel])
            if id < 0 || depth[id] <= front { shown += 1 }
        }
        return inside > 0 ? Double(shown) / Double(inside) : 0
    }
}

/// The fairness rule: a layout is fair when the picture has only one reading, so the count can be
/// worked out for certain.
///
/// In isometric view a column's top alone is ambiguous: sliding a column one step back (−x, −y)
/// and one cube down projects to the same picture, so a tower whose foot is hidden could stand on
/// any of several cells at several heights. A column is only pinned down where it visibly meets a
/// surface whose height is already known. So every non-empty column must be:
///
/// 1. **Seen**: at least `minTopVisible` of its top face survives occlusion.
/// 2. **Anchored** through one of its two front sides (+x or +y). The neighbour on that side must be
///    no taller and itself anchored (empty cells and the floor beyond the footprint count, at height
///    0). Every cube face on that side from the neighbour's height up to the top must be at least
///    `minSideVisible` visible, and every edge along the way must show over at least `minJunction`
///    of its width: the column's foot on the neighbour's top (or on the floor), each edge between
///    stacked faces, and the top's front edge. The player can then follow the column from a known
///    surface up to its top, counting faces as they go.
///
/// And every empty cell must be **provably empty**: a cube standing on it would show at least
/// `minGhostVisible` of itself, so no cube can hide behind the pile.
///
/// Columns are resolved front to back, so neighbours are decided first.
enum CubeCountFairness {
    static let minTopVisible = 0.6
    static let minSideVisible = 0.4
    static let minJunction = 0.35
    static let minGhostVisible = 0.25

    static func isFair(_ puzzle: CubeCountPuzzle) -> Bool {
        problem(in: puzzle) == nil
    }

    static func isFair(_ puzzle: CubeCountPuzzle, visibility: CubeCountVisibility) -> Bool {
        problem(in: puzzle, visibility: visibility) == nil
    }

    /// The first cell (row-major index) that breaks the rule, or nil when the layout is fair.
    static func problem(in puzzle: CubeCountPuzzle) -> Int? {
        if let buried = buriedTop(puzzle) { return buried }
        return problem(in: puzzle, visibility: CubeCountVisibility(puzzle: puzzle))
    }

    static func hasBuriedTop(_ puzzle: CubeCountPuzzle) -> Bool { buriedTop(puzzle) != nil }

    /// Cheap exact pre-check: a top at height h is completely hidden when some column k steps
    /// toward the viewer (along the x = y diagonal) reaches height h + k or more.
    static func buriedTop(_ puzzle: CubeCountPuzzle) -> Int? {
        let n = puzzle.size
        for y in 0..<n {
            for x in 0..<n {
                let h = puzzle.height(x: x, y: y)
                guard h > 0 else { continue }
                var k = 1
                while x + k < n, y + k < n {
                    if puzzle.height(x: x + k, y: y + k) >= h + k { return y * n + x }
                    k += 1
                }
            }
        }
        return nil
    }

    static func problem(in puzzle: CubeCountPuzzle, visibility: CubeCountVisibility) -> Int? {
        let n = puzzle.size
        for y in 0..<n {
            for x in 0..<n where puzzle.height(x: x, y: y) == 0 {
                guard visibility.ghostVisibility(x: x, y: y) >= minGhostVisible else { return y * n + x }
            }
        }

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
            let top = CubeIso.FaceRef(x: x, y: y, z: h - 1, face: .top)
            guard visibility.fraction(top) >= minTopVisible else { return index }

            func anchoredVia(_ side: CubeIso.Face, nx: Int, ny: Int) -> Bool {
                let hn = puzzle.height(x: nx, y: ny)
                guard hn <= h, isAnchored(nx, ny) else { return false }
                // The known surface the column rises from. Beyond the footprint there is none to
                // check: nothing can stand in front of the column's outer faces there.
                let base: CubeIso.FaceRef? = nx >= n || ny >= n ? nil
                    : hn == 0 ? CubeCountVisibility.floor(x: nx, y: ny)
                    : CubeIso.FaceRef(x: nx, y: ny, z: hn - 1, face: .top)
                let sides = (hn..<h).map { CubeIso.FaceRef(x: x, y: y, z: $0, face: side) }
                guard sides.allSatisfy({ visibility.fraction($0) >= minSideVisible }) else { return false }
                // Bottom to top: the base, each side face, then the top.
                let chain = (base.map { [$0] } ?? []) + sides + [top]
                return zip(chain, chain.dropFirst()).allSatisfy { lower, upper in
                    visibility.junction(upper: upper, lower: lower) >= minJunction
                }
            }
            guard anchoredVia(.right, nx: x + 1, ny: y) || anchoredVia(.left, nx: x, ny: y + 1) else { return index }
            anchored[index] = true
        }
        return nil
    }
}

