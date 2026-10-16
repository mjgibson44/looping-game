import Foundation

/// One Ice Cold Beer board. Coordinates are abstract: x runs 0...width left to right and
/// y runs 0...height **bottom to top** (the view flips it). The bar spans the full width and
/// each end slides on a vertical rail at x = 0 and x = width.
struct IceColdBeerPuzzle: Equatable {
    struct Point: Equatable {
        let x: Double
        let y: Double

        func distance(to other: Point) -> Double { hypot(x - other.x, y - other.y) }
    }

    /// Ordinary holes (the ball is lost if it drops into one).
    let holes: [Point]
    /// The lit hole in the top band.
    let target: Point
    /// Where the ball starts along the bar (the bar starts level at the bottom).
    let startX: Double
    /// Gravity in units/s², before the rolling factor.
    let gravity: Double
    /// Free-space margin the generator's path check guaranteed around every hole's capture circle.
    let clearance: Double

    static let width = 1.0
    static let height = 1.3
    static let holeRadius = 0.05
    /// The ball drops once its centre is within `holeRadius - captureTolerance` of a hole centre.
    static let captureTolerance = 0.012
    static var captureRadius: Double { holeRadius - captureTolerance }
    static let ballRadius = 0.034
    /// Lowest and highest positions of each bar end.
    static let barMin = 0.06
    static let barMax = height - 0.04
    /// Maximum height difference between the two ends.
    static let maxTilt = 0.3
    /// Speed of a bar end at full stick deflection (units/s).
    static let endSpeed = 0.42
    /// Solid-sphere rolling factor: a = 5/7 · g · sinθ.
    static let rollingFactor = 5.0 / 7.0
    /// Linear rolling resistance (1/s).
    static let friction = 0.4

    /// The band the target is placed in.
    static let targetBand = (height - 0.2)...(height - 0.1)
    /// Ordinary holes stay above this so the start area is clear.
    static let holeFloor = 0.22

    var start: Point { Point(x: startX, y: Self.barMin) }
}

enum IceColdBeerGenerator {
    struct Settings: Equatable {
        /// Ordinary holes on the board.
        let holeCount: Int
        /// Holes deliberately dropped near the straight line from start to target.
        let blockers: Int
        /// Free-space margin the path check guarantees around every hole's capture circle.
        let clearance: Double
        /// Poisson-disc minimum distance between hole centres.
        let minSpacing: Double
    }

    /// Gravity in units/s² (before the rolling factor). The same at every tier so the ball always
    /// handles the same way; only the board gets harder.
    static let gravity = 3.8

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier board settings. Edit here to tune. Higher tiers pack in more holes, put more of
    /// them on the direct line and leave narrower corridors.
    static func settings(for tier: Tier) -> Settings {
        //               holes  blockers  clearance  spacing
        tier.pick(
            /* tier 1 */ Settings(holeCount: 15, blockers: 2, clearance: 0.040, minSpacing: 0.17),
            /* tier 2 */ Settings(holeCount: 18, blockers: 3, clearance: 0.036, minSpacing: 0.16),
            /* tier 3 */ Settings(holeCount: 21, blockers: 4, clearance: 0.032, minSpacing: 0.15),
            /* tier 4 */ Settings(holeCount: 23, blockers: 4, clearance: 0.029, minSpacing: 0.14)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> IceColdBeerPuzzle {
        let settings = settings(difficulty: difficulty)
        let count = settings.holeCount
        let spacing = settings.minSpacing
        let clearance = settings.clearance
        let gravity = Self.gravity
        let blockerCount = settings.blockers

        var fallback: IceColdBeerPuzzle?
        for _ in 0..<500 {
            let target = IceColdBeerPuzzle.Point(
                x: Double.lerp(0.15, 0.85, rng.unit()),
                y: Double.lerp(IceColdBeerPuzzle.targetBand.lowerBound, IceColdBeerPuzzle.targetBand.upperBound, rng.unit())
            )
            let startX = Double.lerp(0.25, 0.75, rng.unit())
            // The lit hole is never straight above the start.
            guard abs(target.x - startX) >= 0.3 else { continue }
            let holes = placeHoles(
                count: count, spacing: spacing, target: target, startX: startX, blockers: blockerCount, rng: &rng
            )
            guard holes.count == count else { continue }
            let puzzle = IceColdBeerPuzzle(
                holes: holes, target: target, startX: startX, gravity: gravity, clearance: clearance
            )
            if fallback == nil { fallback = puzzle }
            if path(for: puzzle) != nil { return puzzle }
        }
        // Practically unreachable (tests check thousands of seeds); return something playable-looking.
        return fallback ?? IceColdBeerPuzzle(holes: [], target: .init(x: 0.5, y: 1.15), startX: 0.5, gravity: gravity, clearance: clearance)
    }

    /// Dart-throwing Poisson-disc sampling, seeded with a few "blocker" holes on the direct line.
    private static func placeHoles(
        count: Int, spacing: Double, target: IceColdBeerPuzzle.Point, startX: Double, blockers: Int,
        rng: inout SeededRNG
    ) -> [IceColdBeerPuzzle.Point] {
        let xRange = 0.06...(IceColdBeerPuzzle.width - 0.06)
        let yRange = IceColdBeerPuzzle.holeFloor...(IceColdBeerPuzzle.height - 0.06)
        var placed: [IceColdBeerPuzzle.Point] = [target]
        var holes: [IceColdBeerPuzzle.Point] = []

        func accept(_ p: IceColdBeerPuzzle.Point) -> Bool {
            guard xRange.contains(p.x), yRange.contains(p.y) else { return false }
            guard placed.allSatisfy({ $0.distance(to: p) >= spacing }) else { return false }
            placed.append(p)
            holes.append(p)
            return true
        }

        // Holes directly above the start, so raising the bar level never works on its own.
        for y in [0.4, 0.75] {
            for _ in 0..<20 {
                let p = IceColdBeerPuzzle.Point(x: startX + (rng.unit() - 0.5) * 0.06, y: y + (rng.unit() - 0.5) * 0.08)
                if accept(p) { break }
            }
        }

        if blockers > 0 {
            for k in 0..<blockers {
                let f = 0.3 + 0.5 * (Double(k) + 0.5) / Double(blockers)
                for _ in 0..<20 {
                    let p = IceColdBeerPuzzle.Point(
                        x: Double.lerp(startX, target.x, f) + (rng.unit() - 0.5) * 0.08,
                        y: Double.lerp(IceColdBeerPuzzle.holeFloor, target.y, f) + (rng.unit() - 0.5) * 0.08
                    )
                    if accept(p) { break }
                }
            }
        }

        var attempts = 0
        while holes.count < count, attempts < 4000 {
            attempts += 1
            let p = IceColdBeerPuzzle.Point(
                x: Double.lerp(xRange.lowerBound, xRange.upperBound, rng.unit()),
                y: Double.lerp(yRange.lowerBound, yRange.upperBound, rng.unit())
            )
            _ = accept(p)
        }
        return holes
    }

    // MARK: - Path check

    /// Grid spacing for the corridor search.
    static let cell = 0.02
    /// The search keeps the ball this far inside the rails...
    static let sideMargin = 0.04
    /// ...and this far below the top limit of the bar, so the bar can still tilt around the ball.
    static let topMargin = 0.05

    /// A 4-connected BFS over a grid of ball-centre positions. A cell is free when every ordinary
    /// hole's capture circle is at least `clearance` away. Returns the cell centres from the start
    /// to the target, or nil when the target is unreachable.
    static func path(for puzzle: IceColdBeerPuzzle) -> [IceColdBeerPuzzle.Point]? {
        let x0 = sideMargin
        let y0 = IceColdBeerPuzzle.barMin
        let columns = Int(((IceColdBeerPuzzle.width - sideMargin) - x0) / cell) + 1
        let rows = Int(((IceColdBeerPuzzle.barMax - topMargin) - y0) / cell) + 1
        let keepOut = IceColdBeerPuzzle.captureRadius + puzzle.clearance

        func point(_ c: Int, _ r: Int) -> IceColdBeerPuzzle.Point {
            .init(x: x0 + Double(c) * cell, y: y0 + Double(r) * cell)
        }
        var free = [Bool](repeating: false, count: columns * rows)
        for r in 0..<rows {
            for c in 0..<columns {
                let p = point(c, r)
                free[r * columns + c] = puzzle.holes.allSatisfy { $0.distance(to: p) >= keepOut }
            }
        }

        func nearest(_ p: IceColdBeerPuzzle.Point) -> (Int, Int) {
            let c = min(max(Int(((p.x - x0) / cell).rounded()), 0), columns - 1)
            let r = min(max(Int(((p.y - y0) / cell).rounded()), 0), rows - 1)
            return (c, r)
        }
        let (sc, sr) = nearest(puzzle.start)
        let (gc, gr) = nearest(puzzle.target)
        let startIndex = sr * columns + sc
        let goalIndex = gr * columns + gc
        guard free[startIndex], free[goalIndex] else { return nil }

        var parent = [Int](repeating: -1, count: columns * rows)
        parent[startIndex] = startIndex
        var queue = [startIndex]
        var head = 0
        while head < queue.count {
            let index = queue[head]
            head += 1
            if index == goalIndex { break }
            let c = index % columns, r = index / columns
            for (dc, dr) in [(0, 1), (1, 0), (-1, 0), (0, -1)] {
                let nc = c + dc, nr = r + dr
                guard nc >= 0, nc < columns, nr >= 0, nr < rows else { continue }
                let next = nr * columns + nc
                guard free[next], parent[next] == -1 else { continue }
                parent[next] = index
                queue.append(next)
            }
        }
        guard parent[goalIndex] != -1 else { return nil }

        var cells: [Int] = [goalIndex]
        while cells.last! != startIndex { cells.append(parent[cells.last!]) }
        var result = cells.reversed().map { point($0 % columns, $0 / columns) }
        // Start exactly at the ball and end exactly at the hole.
        result[0] = puzzle.start
        result.append(puzzle.target)
        return result
    }
}
