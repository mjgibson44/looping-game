import Foundation

/// One shape crossing the field. Shapes move along lanes: every shape in a lane goes the same way at
/// the same speed, spaced so none ever overlaps another, and lanes never overlap each other.
struct FlurryItem: Equatable {
    /// The same shapes as Flash Count.
    let kind: FlashCountKind
    let lane: Int
    /// Centre height in field units (`0...height`, y down).
    let y: Double
    /// Bounding radius in field units: the shape is drawn inside this circle.
    let radius: Double
    /// Fixed tilt in radians. Always 0 for circles.
    let rotation: Double
    /// Seconds after the flurry starts that the shape begins to come in from the edge.
    let spawn: Double
    /// Field units a second. Negative moves right to left.
    let speed: Double

    /// Where the centre starts: just off the edge it comes in from.
    var startX: Double { speed < 0 ? FlurryPuzzle.width + radius : -radius }

    /// Centre x at `t` seconds into the flurry.
    func x(at t: Double) -> Double { startX + speed * (t - spawn) }

    /// When the shape has fully left the far edge.
    var exitTime: Double { spawn + (FlurryPuzzle.width + 2 * radius) / abs(speed) }

    /// True while any part of the shape is on the field.
    func isVisible(at t: Double) -> Bool { t > spawn && t < exitTime }
}

struct FlurryPuzzle: Equatable {
    let items: [FlurryItem]
    let targetKind: FlashCountKind
    let lanes: Int

    /// Field size in abstract units. The view scales it uniformly to fit.
    static let width = 1.0
    static let height = 0.8
    /// Clear space between two shapes in a lane.
    static let minGap = 0.04
    /// Clear space between shapes in neighbouring lanes (half of it at each lane edge).
    static let laneGap = 0.02

    /// The answer: how many items are of the target kind.
    var count: Int { items.filter { $0.kind == targetKind }.count }
    /// Seconds from the flurry's start until the last shape has gone.
    var duration: Double { items.map(\.exitTime).max() ?? 0 }

    static func laneHeight(lanes: Int) -> Double { height / Double(lanes) }
}

enum FlurryGenerator {
    struct Parameters: Equatable {
        let targets: ClosedRange<Int>
        let distractors: ClosedRange<Int>
        /// How many other kinds the distractors are drawn from.
        let distractorKinds: Int
        let lanes: Int
        /// Shapes start coming in over this many seconds.
        let window: Double
        /// Seconds a shape takes to cross the field, picked per lane.
        let crossTime: ClosedRange<Double>
        /// Some lanes run left to right.
        let mixedDirections: Bool
        let radius: ClosedRange<Double>
        /// Square and diamond can share a round (a tilted square looks a lot like a diamond in motion).
        let allowsLookalikes: Bool
    }

    /// Largest tilt either way, in radians (about 14°).
    static let maxRotation = 0.25

    // MARK: - Tier table (tune here)
    //
    // | Tier | Targets | Distractors      | Lanes | Window | Cross     | Directions | Radius      |
    // |------|---------|------------------|-------|--------|-----------|------------|-------------|
    // | 1    | 5–7     | 5–7 of 2 kinds   | 4     | 2.4s   | 1.35–1.6s | one way    | 0.065–0.080 |
    // | 2    | 6–8     | 7–9 of 2 kinds   | 4     | 2.6s   | 1.3–1.55s | one way    | 0.065–0.080 |
    // | 3    | 7–9     | 8–11 of 3 kinds  | 5     | 2.8s   | 1.25–1.5s | one way    | 0.055–0.065 |
    // | 4    | 7–10    | 9–12 of 3 kinds  | 5     | 3.0s   | 1.2–1.5s  | both ways  | 0.055–0.065 |
    // | 5    | 8–11    | 11–14 of 3 kinds | 5     | 3.2s   | 1.15–1.4s | both ways  | 0.055–0.065 |
    // | 6    | 9–12    | 12–16 of 4 kinds | 6     | 3.4s   | 1.1–1.35s | both ways  | 0.050–0.055 |
    //
    // Matt (2026-12-08): the early tiers were far too slow, so every tier crosses in under 2s.
    // Matt (2026-12-09): tiers 1 to 3 quite a bit harder again (more shapes, more kinds, more lanes, faster).
    // The shapes to count are drawn in the accent orange (Matt's call), the rest in ink. Square and diamond only
    // meet from tier 5. The longest round (lead-in + window + slowest crossing + win beat) stays within reward - 3.
    static func parameters(difficulty: Double) -> Parameters {
        let tier = Tier(difficulty: difficulty)
        return Parameters(
            targets: tier.pick(5...7, 6...8, 7...9, 7...10, 8...11, 9...12),
            distractors: tier.pick(5...7, 7...9, 8...11, 9...12, 11...14, 12...16),
            distractorKinds: tier.pick(2, 2, 3, 3, 3, 4),
            lanes: tier.pick(4, 4, 5, 5, 5, 6),
            window: tier.pick(2.4, 2.6, 2.8, 3.0, 3.2, 3.4),
            crossTime: tier.pick(1.35...1.6, 1.3...1.55, 1.25...1.5, 1.2...1.5, 1.15...1.4, 1.1...1.35),
            mixedDirections: tier >= .four,
            radius: tier.pick(0.065...0.08, 0.065...0.08, 0.055...0.065, 0.055...0.065, 0.055...0.065, 0.05...0.055),
            allowsLookalikes: tier >= .five
        )
    }

    static func lookalike(of kind: FlashCountKind) -> FlashCountKind? {
        switch kind {
        case .square: .diamond
        case .diamond: .square
        default: nil
        }
    }

    static func generate(difficulty: Double, rng: inout SeededRNG) -> FlurryPuzzle {
        let params = parameters(difficulty: difficulty)
        let targetKind = FlashCountKind.allCases.randomElement(using: &rng)!
        let targetCount = Int.random(in: params.targets, using: &rng)
        let distractorCount = Int.random(in: params.distractors, using: &rng)
        let banned = params.allowsLookalikes ? nil : lookalike(of: targetKind)
        let otherKinds = Array(
            FlashCountKind.allCases
                .filter { $0 != targetKind && $0 != banned }
                .shuffled(using: &rng)
                .prefix(params.distractorKinds)
        )
        var kinds = Array(repeating: targetKind, count: targetCount)
        for index in 0..<distractorCount {
            // Cycle through the distractor kinds so each one shows up.
            kinds.append(otherKinds[index % otherKinds.count])
        }
        kinds.shuffle(using: &rng)

        // Deal the shapes round the lanes (from a shuffled start) so lane sizes differ by at most one.
        let laneCount = params.lanes
        let firstLane = Int.random(in: 0..<laneCount, using: &rng)
        var laneKinds = Array(repeating: [FlashCountKind](), count: laneCount)
        for (index, kind) in kinds.enumerated() {
            laneKinds[(firstLane + index) % laneCount].append(kind)
        }

        let laneHeight = FlurryPuzzle.laneHeight(lanes: laneCount)
        let maxRadius = params.radius.upperBound
        var items: [FlurryItem] = []
        let firstDirection = rng.chance(0.5)
        for lane in 0..<laneCount {
            let crossTime = Double.lerp(params.crossTime.lowerBound, params.crossTime.upperBound, rng.unit())
            // Every shape in the lane moves at the speed that takes the largest one across in `crossTime`.
            let magnitude = (FlurryPuzzle.width + 2 * maxRadius) / crossTime
            let leftToRight = params.mixedDirections && (lane.isMultiple(of: 2) == firstDirection)
            let speed = leftToRight ? magnitude : -magnitude
            let spawns = spawnTimes(count: laneKinds[lane].count, window: params.window,
                                    spacing: (2 * maxRadius + FlurryPuzzle.minGap) / magnitude, rng: &rng)
            let top = Double(lane) * laneHeight
            for (kind, spawn) in zip(laneKinds[lane], spawns) {
                let radius = Double.lerp(params.radius.lowerBound, params.radius.upperBound, rng.unit())
                let inset = radius + FlurryPuzzle.laneGap / 2
                let y = Double.lerp(top + inset, top + laneHeight - inset, rng.unit())
                let rotation = kind == .circle ? 0 : Double.lerp(-maxRotation, maxRotation, rng.unit())
                items.append(FlurryItem(kind: kind, lane: lane, y: y, radius: radius, rotation: rotation,
                                        spawn: spawn, speed: speed))
            }
        }
        items.sort { $0.spawn < $1.spawn }
        return FlurryPuzzle(items: items, targetKind: targetKind, lanes: laneCount)
    }

    /// `count` start times in `0...window`, in order, at least `spacing` apart. If they can't all fit,
    /// they're squeezed to an even spacing across the window (no tier gets near that).
    static func spawnTimes(count: Int, window: Double, spacing: Double, rng: inout SeededRNG) -> [Double] {
        guard count > 0 else { return [] }
        let slack = window - Double(count - 1) * spacing
        guard slack >= 0 else {
            let step = count > 1 ? window / Double(count - 1) : 0
            return (0..<count).map { Double($0) * step }
        }
        var offsets = (0..<count).map { _ in rng.unit() * slack }
        offsets.sort()
        return offsets.enumerated().map { $0.element + Double($0.offset) * spacing }
    }
}
