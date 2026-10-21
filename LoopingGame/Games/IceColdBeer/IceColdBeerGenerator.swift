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
    /// The optional bonus hole about halfway up, or nil if none could be placed. Sinking the ball
    /// in it awards `bonusSeconds` and the ball carries on along the bar; it never ends the round.
    var bonus: Point? = nil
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
    static let endSpeed = 0.5
    /// Solid-sphere rolling factor: a = 5/7 · g · sinθ.
    static let rollingFactor = 5.0 / 7.0
    /// Linear rolling resistance (1/s). Enough that a counter-tilt brings the ball back, but low
    /// enough that it still carries some momentum and needs catching.
    static let friction = 1.5
    /// Seconds the bonus hole is worth.
    static let bonusSeconds = 3.0
    /// The band the bonus hole is placed in, around halfway up the board.
    static let bonusBand = 0.58...0.72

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
    static let gravity = 6.0

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier board settings. Edit here to tune. Higher tiers pack in more holes, put more of
    /// them on the direct line and leave narrower corridors.
    static func settings(for tier: Tier) -> Settings {
        //               holes  blockers  clearance  spacing
        tier.pick(
            /* tier 1 */ Settings(holeCount: 10, blockers: 1, clearance: 0.050, minSpacing: 0.20),
            /* tier 2 */ Settings(holeCount: 12, blockers: 2, clearance: 0.046, minSpacing: 0.19),
            /* tier 3 */ Settings(holeCount: 14, blockers: 2, clearance: 0.042, minSpacing: 0.18),
            /* tier 4 */ Settings(holeCount: 16, blockers: 3, clearance: 0.038, minSpacing: 0.17),
            /* tier 5 */ Settings(holeCount: 18, blockers: 3, clearance: 0.034, minSpacing: 0.16),
            /* tier 6 */ Settings(holeCount: 20, blockers: 4, clearance: 0.031, minSpacing: 0.15)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    // MARK: - Fire (hardcore and Infinite)

    /// Seconds after play starts before the fire begins to rise.
    static let fireDelay = 2.0
    /// Where the fire's flame tips start: just below the bottom edge, so it creeps into view.
    static let fireStart = -0.04

    /// How fast the fire rises (units/s), per tier. It catches a ball sinking the lowest possible lit
    /// hole no sooner than the round's reward in seconds (tests check it), so it hurries the player
    /// rather than racing them. A careful scripted player wins with the fire ~2 s behind at worst.
    ///
    /// ┌──────┬────────┬────────────────────────────┐
    /// │ Tier │ rise/s │ catches a ball at the hole │
    /// ├──────┼────────┼────────────────────────────┤
    /// │  1   │ 0.072  │ 16.8 s                     │
    /// │  2   │ 0.076  │ 16.1 s                     │
    /// │  3   │ 0.080  │ 15.4 s                     │
    /// │  4   │ 0.084  │ 14.7 s                     │
    /// │  5   │ 0.088  │ 14.1 s                     │
    /// │  6   │ 0.092  │ 13.6 s                     │
    /// └──────┴────────┴────────────────────────────┘
    static func fireRate(for tier: Tier) -> Double {
        tier.pick(0.072, 0.076, 0.080, 0.084, 0.088, 0.092)
    }

    /// Seconds from the start of a board until the fire's tips reach `height`, at a steady `tier`.
    static func fireTime(toReach height: Double, tier: Tier) -> Double {
        fireDelay + max(0, height - fireStart) / fireRate(for: tier)
    }

    /// Infinite: the fire doesn't follow the tiers. It starts at `climbFireStart` and keeps speeding up
    /// by `climbFireGrowth` every second it's been rising, with no limit, so every climb ends:
    ///
    /// ┌───────────┬────────┐
    /// │ Played    │ rise/s │
    /// ├───────────┼────────┤
    /// │  0 s      │ 0.12   │
    /// │  30 s     │ 0.176  │
    /// │  60 s     │ 0.236  │
    /// │  90 s     │ 0.296  │
    /// │  120 s    │ 0.356  │
    /// └───────────┴────────┘
    static let climbFireStart = 0.12
    static let climbFireGrowth = 0.002

    /// Infinite: the fire's steady rise after `time` seconds of play, before any catch-up.
    static func climbFireRate(time: TimeInterval) -> Double {
        climbFireStart + climbFireGrowth * max(0, time - fireDelay)
    }

    /// Infinite: once the fire's tips are more than `catchUpGap` (under half a view) below the ball, the
    /// fire rises faster by `catchUpGain` per unit of the extra gap, so nobody gets far ahead of it.
    /// A ball raised flat out (0.5 units/s) settles well under a view above the fire.
    static let catchUpGap = 0.55
    static let catchUpGain = 1.2

    /// Infinite: hole settings for a climb level. Levels 1...6 are the tiers; past 6 the board keeps
    /// filling in, two more holes a board each level, with tighter spacing and clearance, until
    /// spacing and clearance reach floors that still leave room to weave between holes (the corridor
    /// keeps every band passable whatever the density).
    static func climbSettings(level: Int) -> Settings {
        if let tier = Tier(rawValue: max(1, level)), level <= Tier.six.rawValue { return settings(for: tier) }
        let six = settings(for: .six)
        let past = Double(level - Tier.six.rawValue)
        return Settings(
            holeCount: six.holeCount + 2 * Int(past),
            blockers: min(six.blockers + Int(past) / 2, 7),
            clearance: max(six.clearance - 0.0015 * past, 0.022),
            minSpacing: max(six.minSpacing - 0.006 * past, 0.11)
        )
    }

    /// Infinite: the extra rise (units/s) when the fire's tips are `gap` below the ball's bottom.
    static func catchUp(gap: Double) -> Double {
        max(0, gap - catchUpGap) * catchUpGain
    }

    /// The board for one round. With `withBonus` false (no bonuses in this mode) there's no bonus hole,
    /// and the other holes don't leave room for one.
    static func make(difficulty: Double, rng: inout SeededRNG, withBonus: Bool = true) -> IceColdBeerPuzzle {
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
            let bonus = withBonus ? bonusSpot(target: target, startX: startX, rng: &rng) : nil
            let holes = placeHoles(
                count: count, spacing: spacing, target: target, bonus: bonus, startX: startX, blockers: blockerCount,
                rng: &rng
            )
            guard holes.count == count else { continue }
            var puzzle = IceColdBeerPuzzle(
                holes: holes, target: target, startX: startX, gravity: gravity, clearance: clearance
            )
            if fallback == nil { fallback = puzzle }
            guard path(for: puzzle) != nil else { continue }
            guard let bonus else { return puzzle }
            // The bonus must be reachable from the start, and the target from it; otherwise try the
            // next board. It never blocks the way, since rolling into it doesn't end the round.
            if path(for: puzzle, from: puzzle.start, to: bonus) != nil, path(for: puzzle, from: bonus, to: target) != nil {
                puzzle.bonus = bonus
                return puzzle
            }
        }
        // Practically unreachable (tests check thousands of seeds); return something playable-looking.
        return fallback ?? IceColdBeerPuzzle(holes: [], target: .init(x: 0.5, y: 1.15), startX: 0.5, gravity: gravity, clearance: clearance)
    }

    /// A spot for the bonus hole about halfway up, off to one side of the straight line from the start
    /// to the target, so going for it is a detour through the holes.
    private static func bonusSpot(target: IceColdBeerPuzzle.Point, startX: Double, rng: inout SeededRNG) -> IceColdBeerPuzzle.Point {
        let band = IceColdBeerPuzzle.bonusBand
        var spot = IceColdBeerPuzzle.Point(x: 0.5, y: (band.lowerBound + band.upperBound) / 2)
        for _ in 0..<40 {
            spot = IceColdBeerPuzzle.Point(
                x: Double.lerp(0.12, IceColdBeerPuzzle.width - 0.12, rng.unit()),
                y: Double.lerp(band.lowerBound, band.upperBound, rng.unit())
            )
            let f = (spot.y - IceColdBeerPuzzle.barMin) / (target.y - IceColdBeerPuzzle.barMin)
            if abs(spot.x - Double.lerp(startX, target.x, f)) >= 0.2 { break }
        }
        return spot
    }

    /// Dart-throwing Poisson-disc sampling, seeded with a few "blocker" holes on the direct line.
    /// Holes keep their spacing from the target and the bonus hole too.
    private static func placeHoles(
        count: Int, spacing: Double, target: IceColdBeerPuzzle.Point, bonus: IceColdBeerPuzzle.Point?, startX: Double,
        blockers: Int, rng: inout SeededRNG
    ) -> [IceColdBeerPuzzle.Point] {
        let xRange = 0.06...(IceColdBeerPuzzle.width - 0.06)
        let yRange = IceColdBeerPuzzle.holeFloor...(IceColdBeerPuzzle.height - 0.06)
        var placed: [IceColdBeerPuzzle.Point] = [target] + (bonus.map { [$0] } ?? [])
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
        path(for: puzzle, from: puzzle.start, to: puzzle.target)
    }

    /// The same search between any two points on the board (used for the bonus hole's detour).
    static func path(
        for puzzle: IceColdBeerPuzzle, from origin: IceColdBeerPuzzle.Point, to goal: IceColdBeerPuzzle.Point
    ) -> [IceColdBeerPuzzle.Point]? {
        let keepOut = IceColdBeerPuzzle.captureRadius + puzzle.clearance
        return gridPath(
            x: sideMargin...(IceColdBeerPuzzle.width - sideMargin),
            y: IceColdBeerPuzzle.barMin...(IceColdBeerPuzzle.barMax - topMargin),
            from: origin, to: goal
        ) { p in puzzle.holes.allSatisfy { $0.distance(to: p) >= keepOut } }
    }

    /// A 4-connected BFS over a grid of ball-centre positions spaced `cell` apart, covering `x` and `y`,
    /// where `isFree` says whether the ball's centre may be at a point. Returns the cell centres from
    /// `origin` to `goal` (starting and ending exactly at them), or nil when `goal` is unreachable.
    static func gridPath(
        x: ClosedRange<Double>, y: ClosedRange<Double>,
        from origin: IceColdBeerPuzzle.Point, to goal: IceColdBeerPuzzle.Point,
        isFree: (IceColdBeerPuzzle.Point) -> Bool
    ) -> [IceColdBeerPuzzle.Point]? {
        let x0 = x.lowerBound
        let y0 = y.lowerBound
        let columns = Int((x.upperBound - x0) / cell) + 1
        let rows = Int((y.upperBound - y0) / cell) + 1

        func point(_ c: Int, _ r: Int) -> IceColdBeerPuzzle.Point {
            .init(x: x0 + Double(c) * cell, y: y0 + Double(r) * cell)
        }
        var free = [Bool](repeating: false, count: columns * rows)
        for r in 0..<rows {
            for c in 0..<columns {
                free[r * columns + c] = isFree(point(c, r))
            }
        }
        func nearest(_ p: IceColdBeerPuzzle.Point) -> (Int, Int) {
            let c = min(max(Int(((p.x - x0) / cell).rounded()), 0), columns - 1)
            let r = min(max(Int(((p.y - y0) / cell).rounded()), 0), rows - 1)
            return (c, r)
        }
        let (sc, sr) = nearest(origin)
        let (gc, gr) = nearest(goal)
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
        result[0] = origin
        result.append(goal)
        return result
    }
}
