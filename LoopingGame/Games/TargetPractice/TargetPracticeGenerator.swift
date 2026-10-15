import Foundation

/// World units are metres-ish: the field is `fieldWidth` × `fieldHeight`, ground at y = 0,
/// y up. The bow sits at bottom-left and the target somewhere on the right.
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

    static let shots = 3
    /// Extra hit radius beyond the drawn target (arrow tip thickness).
    static let hitForgiveness = 0.06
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
    let targetX: Double
    let targetY: Double
    let targetRadius: Double
    /// Seconds for the aim line to sweep 5° → 80° → 5°.
    let aimPeriod: Double
    /// Seconds for the power meter to go 0 → 1 → 0.
    let powerPeriod: Double
    var barrier: TargetPracticeBarrier? = nil
}

enum TargetPracticeGenerator {
    struct Params: Equatable {
        var targetRadius: Double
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
    }

    static func params(difficulty d: Double) -> Params {
        Params(
            targetRadius: .lerp(0.6, 0.32, d),
            targetX: Double.lerp(5.5, 6.5, d)...Double.lerp(8.0, 9.2, d),
            targetY: 1.0...Double.lerp(3.8, 5.6, d),
            aimPeriod: .lerp(2.6, 1.7, d),
            powerPeriod: .lerp(2.2, 1.4, d),
            minAngleSpan: 12,
            barrierClearance: Double.lerp(0.9, 1.6, d)...Double.lerp(1.3, 2.1, d),
            minClearSpan: 6
        )
    }

    static let barrierWidth = 0.3
    static let barrierBottom = 0.55
    /// The arrow must pass at least this far above the barrier for a layout to count as clearable.
    static let barrierMargin = 0.15

    static func generate(difficulty: Double, rng: inout SeededRNG) -> TargetPracticePuzzle {
        let p = params(difficulty: difficulty)
        for _ in 0..<200 {
            let x = Double.lerp(p.targetX.lowerBound, p.targetX.upperBound, rng.unit())
            let y = Double.lerp(p.targetY.lowerBound, p.targetY.upperBound, rng.unit())
            guard feasibleAngleSpan(targetX: x, targetY: y) >= p.minAngleSpan else { continue }
            let barrier = makeBarrier(
                targetX: x, targetY: y,
                along: .lerp(0.4, 0.6, rng.unit()),
                clearance: .lerp(p.barrierClearance.lowerBound, p.barrierClearance.upperBound, rng.unit())
            )
            guard let barrier, clearAngleSpan(targetX: x, targetY: y, barrier: barrier) >= p.minClearSpan else { continue }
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
            targetRadius: p.targetRadius,
            aimPeriod: p.aimPeriod,
            powerPeriod: p.powerPeriod,
            barrier: barrier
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
