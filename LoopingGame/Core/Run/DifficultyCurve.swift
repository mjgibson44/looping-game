import Foundation

/// Difficulty tiers. The run moves up a tier as the streak grows; every game reads its
/// settings from the current tier.
enum Tier: Int, CaseIterable, Comparable, Identifiable {
    case one = 1, two, three, four, five, six

    var id: Int { rawValue }

    /// Streak (wins in this run) needed to reach each tier.
    static let thresholds: [Tier: Int] = [.one: 0, .two: 10, .three: 20, .four: 40, .five: 80, .six: 160]

    static func forScore(_ score: Int) -> Tier {
        allCases.last { score >= thresholds[$0]! } ?? .one
    }

    /// Representative 0...1 difficulty for this tier, passed to games as `ctx.difficulty`.
    var difficulty: Double {
        switch self {
        case .one: 0.2
        case .two: 0.36
        case .three: 0.52
        case .four: 0.68
        case .five: 0.84
        case .six: 1.0
        }
    }

    /// The tier a 0...1 difficulty falls in (inverse of `difficulty`).
    init(difficulty: Double) {
        switch difficulty {
        case ..<0.28: self = .one
        case ..<0.44: self = .two
        case ..<0.60: self = .three
        case ..<0.76: self = .four
        case ..<0.92: self = .five
        default: self = .six
        }
    }

    /// Picks the value for this tier: `tier.pick(t1, t2, t3, t4, t5, t6)`.
    func pick<T>(_ one: T, _ two: T, _ three: T, _ four: T, _ five: T, _ six: T) -> T {
        switch self {
        case .one: one
        case .two: two
        case .three: three
        case .four: four
        case .five: five
        case .six: six
        }
    }

    /// Old four-tier tables: tiers 5 and 6 reuse tier 4. Every game should move to the six-value `pick`.
    @available(*, deprecated, message: "Give every tier its own value with pick(_:_:_:_:_:_:)")
    func pick<T>(_ one: T, _ two: T, _ three: T, _ four: T) -> T {
        pick(one, two, three, four, four, four)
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
