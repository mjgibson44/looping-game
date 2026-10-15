import Foundation

/// Difficulty tiers. The run moves up a tier as the streak grows; every game reads its
/// settings from the current tier.
enum Tier: Int, CaseIterable, Comparable, Identifiable {
    case one = 1, two, three, four

    var id: Int { rawValue }

    /// Streak (wins in this run) needed to reach each tier.
    static let thresholds: [Tier: Int] = [.one: 0, .two: 8, .three: 16, .four: 32]

    static func forScore(_ score: Int) -> Tier {
        allCases.last { score >= thresholds[$0]! } ?? .one
    }

    /// Representative 0...1 difficulty for this tier, passed to games as `ctx.difficulty`.
    var difficulty: Double {
        switch self {
        case .one: 0.35
        case .two: 0.55
        case .three: 0.75
        case .four: 1.0
        }
    }

    /// The tier a 0...1 difficulty falls in (inverse of `difficulty`).
    init(difficulty: Double) {
        switch difficulty {
        case ..<0.45: self = .one
        case ..<0.65: self = .two
        case ..<0.85: self = .three
        default: self = .four
        }
    }

    /// Picks the value for this tier: `tier.pick(t1, t2, t3, t4)`.
    func pick<T>(_ one: T, _ two: T, _ three: T, _ four: T) -> T {
        switch self {
        case .one: one
        case .two: two
        case .three: three
        case .four: four
        }
    }

    static func < (a: Tier, b: Tier) -> Bool { a.rawValue < b.rawValue }
}

/// Maps progress in a run to a 0...1 difficulty via the tier.
enum DifficultyCurve {
    /// Tier 1's difficulty.
    static let baseline: Double = Tier.one.difficulty

    static func difficulty(forScore score: Int) -> Double {
        Tier.forScore(score).difficulty
    }
}
