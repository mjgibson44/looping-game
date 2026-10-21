import Foundation

/// World units are metres-ish: the field is `fieldWidth` × `fieldHeight`, ground at y = 0,
/// y up. The bow sits at bottom-left and the target, a tall board with a bullseye strip across
/// its middle, somewhere on the right.
enum TargetPracticeTuning {
    static let fieldWidth = 10.0
    static let fieldHeight = 7.0
    static let bowX = 0.8
    static let bowY = 1.0
    static let gravity = 9.8

    static let minAngle = 5.0
    static let maxAngle = 80.0
    static let minSpeed = 2.0
    static let maxSpeed = 11.5

    /// Half the target board's width. Its height is per tier (`TargetPracticePuzzle.targetHalfHeight`).
    static let targetHalfWidth = 0.17
    /// Extra hit margin beyond the drawn target (arrow tip thickness).
    static let hitForgiveness = 0.06
    /// Extra margin either side of the drawn bullseye strip.
    static let stripForgiveness = 0.03
    /// Seconds for hitting the bullseye strip.
    static let bullseyeBonus: TimeInterval = 2
    /// Pause after a miss before aiming again, and after the last shot before the outcome.
    static let settleTime = 0.45
    /// Safety cap on flight time.
    static let maxFlightTime = 6.0

    static func speed(forPower power: Double) -> Double {
        .lerp(minSpeed, maxSpeed, power)
    }

    static func power(forSpeed speed: Double) -> Double {
        (speed - minSpeed) / (maxSpeed - minSpeed)
    }
}

/// A floating block between the bow and the target. It rises well above the straight line
/// to the target, so the arrow has to arc over it.
struct TargetPracticeBarrier: Equatable {
    /// Left edge.
    let x: Double
    let width: Double
    let bottom: Double
    let top: Double

    /// Whether a point is inside the block, grown by `pad` on every side.
    func contains(_ point: TargetPracticePoint, pad: Double = 0) -> Bool {
        point.x >= x - pad && point.x <= x + width + pad && point.y >= bottom - pad && point.y <= top + pad
    }
}

struct TargetPracticePuzzle: Equatable {
    /// Centre of the target board.
    let targetX: Double
    let targetY: Double
    /// Half the board's height.
    let targetHalfHeight: Double
    /// Half the height of the bullseye strip across the board's middle.
    let stripHalfHeight: Double
    /// Seconds for the aim line to sweep 5° → 80° → 5°.
    let aimPeriod: Double
    /// Seconds for the power meter to go 0 → 1 → 0.
    let powerPeriod: Double
    var barrier: TargetPracticeBarrier? = nil
    /// Arrows the player gets.
    var shots = 3
    /// The target slides up and down its post by this much either side of `targetY` (0 = still).
    var targetAmplitude: Double = 0
    /// Seconds for one full up-and-down cycle of a moving target.
    var targetPeriod: Double = 3
    /// The bullseye strip is drawn and pays a bonus. Off where bonuses are (no time bank to pay into).
    var bullseye = true

    /// Target centre height at `time` seconds into the round.
    func targetY(at time: Double) -> Double {
        guard targetAmplitude > 0 else { return targetY }
        return targetY + targetAmplitude * sin(2 * .pi * time / targetPeriod)
    }
}

enum TargetPracticeGenerator {
    struct Params: Equatable {
        var targetHalfHeight: Double
        var stripHalfHeight: Double
        var targetX: ClosedRange<Double>
        var targetY: ClosedRange<Double>
        var aimPeriod: Double
        var powerPeriod: Double
        /// Minimum span of launch angles (degrees) that can hit the target centre.
        var minAngleSpan: Double
        /// How far the barrier's top sits above the straight line from bow to target.
        var barrierClearance: ClosedRange<Double>
        /// Minimum span of launch angles (degrees) that clear the barrier and still hit the centre.
        var minClearSpan: Double
        /// Arrows the player gets.
        var shots: Int
        /// Where the barrier sits, as a fraction of the way from the bow to the target.
        var barrierAlong: ClosedRange<Double>
        /// Moving target: up/down travel either side of centre (0 = still), and cycle time.
        var targetAmplitude: Double
        var targetPeriod: Double
    }

    /// Per-tier tuning. Edit these to tune the game.
    /// The aim and power sweeps stay the same on every tier; harder tiers make the target
    /// placement harder instead (shorter board, thinner strip, further, higher, taller barrier nearer
    /// the target), and from tier 4 the target slides up and down its post.
    ///
    /// | Tier | Half height | Strip ± | Target x | Target y | Barrier top above line | Barrier along | Moves     | Shots |
    /// |------|-------------|---------|----------|----------|------------------------|---------------|-----------|-------|
    /// |  1   |  0.60       | 0.12    | 5.5–8.0  | 1.0–3.8  | 0.9–1.3                | 0.40–0.60     | no        |   3   |
    /// |  2   |  0.50       | 0.11    | 6.2–8.6  | 1.8–4.6  | 1.2–1.6                | 0.50–0.65     | no        |   3   |
    /// |  3   |  0.42       | 0.10    | 6.8–9.0  | 2.5–5.2  | 1.4–1.9                | 0.55–0.70     | no        |   3   |
    /// |  4   |  0.42       | 0.09    | 6.5–9.0  | 2.2–4.4  | 1.4–1.8                | 0.50–0.65     | ±0.9, 3s  |   3   |
    /// |  5   |  0.38       | 0.085   | 6.8–9.0  | 2.3–4.3  | 1.4–1.9                | 0.55–0.70     | ±1.0, 2.8s |  3   |
    /// |  6   |  0.34       | 0.08    | 7.0–9.2  | 2.4–4.2  | 1.5–1.9                | 0.55–0.70     | ±1.0, 2.5s |  3   |
    ///
    /// Aim sweep 2.6s and power sweep 2.2s on every tier. Every tier keeps `minAngleSpan` 12° and
    /// `minClearSpan` 6° (reachable over the barrier); a moving target must be reachable at its
    /// centre and both ends of its travel.
    static func params(for tier: Tier) -> Params {
        tier.pick(
            Params(targetHalfHeight: 0.60, stripHalfHeight: 0.12, targetX: 5.5...8.0, targetY: 1.0...3.8,
                   aimPeriod: 2.6, powerPeriod: 2.2, minAngleSpan: 12,
                   barrierClearance: 0.9...1.3, minClearSpan: 6, shots: 3,
                   barrierAlong: 0.40...0.60, targetAmplitude: 0, targetPeriod: 3),
            Params(targetHalfHeight: 0.50, stripHalfHeight: 0.11, targetX: 6.2...8.6, targetY: 1.8...4.6,
                   aimPeriod: 2.6, powerPeriod: 2.2, minAngleSpan: 12,
                   barrierClearance: 1.2...1.6, minClearSpan: 6, shots: 3,
                   barrierAlong: 0.50...0.65, targetAmplitude: 0, targetPeriod: 3),
            Params(targetHalfHeight: 0.42, stripHalfHeight: 0.10, targetX: 6.8...9.0, targetY: 2.5...5.2,
                   aimPeriod: 2.6, powerPeriod: 2.2, minAngleSpan: 12,
                   barrierClearance: 1.4...1.9, minClearSpan: 6, shots: 3,
                   barrierAlong: 0.55...0.70, targetAmplitude: 0, targetPeriod: 3),
            Params(targetHalfHeight: 0.42, stripHalfHeight: 0.09, targetX: 6.5...9.0, targetY: 2.2...4.4,
                   aimPeriod: 2.6, powerPeriod: 2.2, minAngleSpan: 12,
                   barrierClearance: 1.4...1.8, minClearSpan: 6, shots: 3,
                   barrierAlong: 0.50...0.65, targetAmplitude: 0.9, targetPeriod: 3),
            Params(targetHalfHeight: 0.38, stripHalfHeight: 0.085, targetX: 6.8...9.0, targetY: 2.3...4.3,
                   aimPeriod: 2.6, powerPeriod: 2.2, minAngleSpan: 12,
                   barrierClearance: 1.4...1.9, minClearSpan: 6, shots: 3,
                   barrierAlong: 0.55...0.70, targetAmplitude: 1.0, targetPeriod: 2.8),
            Params(targetHalfHeight: 0.34, stripHalfHeight: 0.08, targetX: 7.0...9.2, targetY: 2.4...4.2,
                   aimPeriod: 2.6, powerPeriod: 2.2, minAngleSpan: 12,
                   barrierClearance: 1.5...1.9, minClearSpan: 6, shots: 3,
                   barrierAlong: 0.55...0.70, targetAmplitude: 1.0, targetPeriod: 2.5)
        )
    }

    static func params(difficulty: Double) -> Params {
        params(for: Tier(difficulty: difficulty))
    }

    static let barrierWidth = 0.3
    static let barrierBottom = 0.55
    /// The arrow must pass at least this far above the barrier for a layout to count as clearable.
    static let barrierMargin = 0.15

    /// With `bonuses` off the board has no bullseye strip; the layout is the same.
    static func generate(difficulty: Double, rng: inout SeededRNG, bonuses: Bool = true) -> TargetPracticePuzzle {
        var puzzle = layout(difficulty: difficulty, rng: &rng)
        puzzle.bullseye = bonuses
        return puzzle
    }

    /// Infinite: one arrow per setup, at the tier's layout. Setup `index` of a run gets its own
    /// generator, derived from the run's seed, so each setup can be rebuilt on its own.
    static func endlessSetup(seed: UInt64, index: Int, tier: Tier, bonuses: Bool) -> TargetPracticePuzzle {
        var rng = SeededRNG(seed: seed &+ UInt64(index) &* 0xD1B5_4A32_D192_ED03)
        var puzzle = generate(difficulty: tier.difficulty, rng: &rng, bonuses: bonuses)
        puzzle.shots = 1
        return puzzle
    }

    private static func layout(difficulty: Double, rng: inout SeededRNG) -> TargetPracticePuzzle {
        let p = params(difficulty: difficulty)
        for _ in 0..<200 {
            let x = Double.lerp(p.targetX.lowerBound, p.targetX.upperBound, rng.unit())
            let y = Double.lerp(p.targetY.lowerBound, p.targetY.upperBound, rng.unit())
            // A moving target must be fair at the centre and both ends of its travel.
            let heights = p.targetAmplitude > 0 ? [y - p.targetAmplitude, y, y + p.targetAmplitude] : [y]
            guard heights.allSatisfy({ $0 - p.targetHalfHeight > 0.3 && $0 + p.targetHalfHeight < TargetPracticeTuning.fieldHeight }),
                  heights.allSatisfy({ feasibleAngleSpan(targetX: x, targetY: $0) >= p.minAngleSpan }) else { continue }
            let barrier = makeBarrier(
                targetX: x, targetY: y,
                along: .lerp(p.barrierAlong.lowerBound, p.barrierAlong.upperBound, rng.unit()),
                clearance: .lerp(p.barrierClearance.lowerBound, p.barrierClearance.upperBound, rng.unit())
            )
            guard let barrier,
                  heights.allSatisfy({ clearAngleSpan(targetX: x, targetY: $0, barrier: barrier) >= p.minClearSpan })
            else { continue }
            return puzzle(x: x, y: y, barrier: barrier, params: p)
        }
        // Practically never needed: a known-comfortable layout.
        let barrier = makeBarrier(targetX: 7, targetY: 2.5, along: 0.5, clearance: 1.2)
        return puzzle(x: 7, y: 2.5, barrier: barrier, params: p)
    }

    private static func puzzle(x: Double, y: Double, barrier: TargetPracticeBarrier?, params p: Params) -> TargetPracticePuzzle {
        TargetPracticePuzzle(
            targetX: x,
            targetY: y,
            targetHalfHeight: p.targetHalfHeight,
            stripHalfHeight: p.stripHalfHeight,
            aimPeriod: p.aimPeriod,
            powerPeriod: p.powerPeriod,
            barrier: barrier,
            shots: p.shots,
            targetAmplitude: p.targetAmplitude,
            targetPeriod: p.targetPeriod
        )
    }

    /// A barrier `along` (0...1) of the way from the bow to the target, its top `clearance` above
    /// the straight line between them. Nil if it wouldn't fit under the top of the field.
    static func makeBarrier(targetX: Double, targetY: Double, along: Double, clearance: Double) -> TargetPracticeBarrier? {
        let t = TargetPracticeTuning.self
        let centre = t.bowX + (targetX - t.bowX) * along
        let lineY = t.bowY + (targetY - t.bowY) * (centre - t.bowX) / (targetX - t.bowX)
        let top = lineY + clearance
        guard top < t.fieldHeight - 1.2 else { return nil }
        return TargetPracticeBarrier(x: centre - barrierWidth / 2, width: barrierWidth, bottom: barrierBottom, top: top)
    }

    /// Height of the arc at horizontal position `x`.
    static func arcHeight(angleDegrees: Double, speed: Double, atX x: Double) -> Double {
        let t = TargetPracticeTuning.self
        let theta = angleDegrees * .pi / 180
        let dx = x - t.bowX
        return t.bowY + tan(theta) * dx - t.gravity * dx * dx / (2 * speed * speed * cos(theta) * cos(theta))
    }

    /// Whether this arc passes comfortably over the barrier.
    static func clears(_ barrier: TargetPracticeBarrier, angleDegrees: Double, speed: Double) -> Bool {
        stride(from: barrier.x - 0.05, through: barrier.x + barrier.width + 0.05, by: 0.05).allSatisfy {
            arcHeight(angleDegrees: angleDegrees, speed: speed, atX: $0) > barrier.top + barrierMargin
        }
    }

    /// Degrees of the allowed angle range (1° resolution) that hit the centre and clear the barrier.
    static func clearAngleSpan(targetX: Double, targetY: Double, barrier: TargetPracticeBarrier) -> Double {
        Double(clearAngles(targetX: targetX, targetY: targetY, barrier: barrier).count)
    }

    /// Whole-degree launch angles that hit the target centre and clear the barrier (if any).
    static func clearAngles(targetX: Double, targetY: Double, barrier: TargetPracticeBarrier?) -> [Double] {
        let t = TargetPracticeTuning.self
        return stride(from: t.minAngle, through: t.maxAngle, by: 1).filter { angle in
            guard exactPower(angleDegrees: angle, targetX: targetX, targetY: targetY) != nil,
                  let speed = exactSpeed(angleDegrees: angle, targetX: targetX, targetY: targetY) else { return false }
            return barrier.map { clears($0, angleDegrees: angle, speed: speed) } ?? true
        }
    }

    /// Launch speed for which the arc from the bow at `angle` passes exactly through (x, y),
    /// or nil if no such arc exists.
    static func exactSpeed(angleDegrees: Double, targetX: Double, targetY: Double) -> Double? {
        let t = TargetPracticeTuning.self
        let theta = angleDegrees * .pi / 180
        let dx = targetX - t.bowX
        let dy = targetY - t.bowY
        let denom = 2 * cos(theta) * cos(theta) * (dx * tan(theta) - dy)
        guard dx > 0, denom > 0 else { return nil }
        return sqrt(t.gravity * dx * dx / denom)
    }

    /// Exact launch power that hits the target centre at this angle, if it is in 0...1.
    static func exactPower(angleDegrees: Double, targetX: Double, targetY: Double) -> Double? {
        guard let v = exactSpeed(angleDegrees: angleDegrees, targetX: targetX, targetY: targetY) else { return nil }
        let power = TargetPracticeTuning.power(forSpeed: v)
        return (0...1).contains(power) ? power : nil
    }

    /// Degrees of the allowed angle range (1° resolution) from which the centre is reachable.
    static func feasibleAngleSpan(targetX: Double, targetY: Double) -> Double {
        let t = TargetPracticeTuning.self
        var count = 0
        var angle = t.minAngle
        while angle <= t.maxAngle {
            if exactPower(angleDegrees: angle, targetX: targetX, targetY: targetY) != nil { count += 1 }
            angle += 1
        }
        return Double(count)
    }
}
