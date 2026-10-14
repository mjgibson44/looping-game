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
    static let minSpeed = 5.5
    static let maxSpeed = 13.5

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

struct TargetPracticePuzzle: Equatable {
    let targetX: Double
    let targetY: Double
    let targetRadius: Double
    /// Seconds for the aim line to sweep 5° → 80° → 5°.
    let aimPeriod: Double
    /// Seconds for the power meter to go 0 → 1 → 0.
    let powerPeriod: Double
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
    }

    static func params(difficulty d: Double) -> Params {
        Params(
            targetRadius: .lerp(0.6, 0.32, d),
            targetX: Double.lerp(5.5, 6.5, d)...Double.lerp(8.0, 9.2, d),
            targetY: 1.0...Double.lerp(3.8, 5.6, d),
            aimPeriod: .lerp(2.6, 1.7, d),
            powerPeriod: .lerp(2.2, 1.4, d),
            minAngleSpan: 12
        )
    }

    static func generate(difficulty: Double, rng: inout SeededRNG) -> TargetPracticePuzzle {
        let p = params(difficulty: difficulty)
        var x = 7.0
        var y = 2.5
        for _ in 0..<64 {
            x = .lerp(p.targetX.lowerBound, p.targetX.upperBound, rng.unit())
            y = .lerp(p.targetY.lowerBound, p.targetY.upperBound, rng.unit())
            if feasibleAngleSpan(targetX: x, targetY: y) >= p.minAngleSpan { break }
        }
        // Practically never needed: fall back to a known-comfortable spot.
        if feasibleAngleSpan(targetX: x, targetY: y) < p.minAngleSpan {
            x = 7.0
            y = 2.5
        }
        return TargetPracticePuzzle(
            targetX: x,
            targetY: y,
            targetRadius: p.targetRadius,
            aimPeriod: p.aimPeriod,
            powerPeriod: p.powerPeriod
        )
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
