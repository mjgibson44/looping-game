import Foundation

/// Difficulty tiers. The run moves up a tier as the streak grows; every game reads its
/// settings from the current tier.
enum Tier: Int, CaseIterable, Comparable, Identifiable {
    case one = 1, two, three, four, five, six

    var id: Int { rawValue }

    /// Wins in this run needed to reach each tier. The gaps start at 8 and grow by 2 a tier
    /// (8, 10, 12, 14, 16).
    static let thresholds: [Tier: Int] = [.one: 0, .two: 8, .three: 18, .four: 30, .five: 44, .six: 60]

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

    /// Seconds a loss costs. It grows with the tier so a run at the top tiers ends sooner.
    var failurePenalty: TimeInterval { pick(8, 9, 10, 11, 12, 13) }

    /// Share of a game's reward a win pays at this tier. It never drops below 0.8, so a fixed-length
    /// game (at most `reward - 3` seconds long) still adds more time than it took.
    var rewardScale: Double { pick(1, 0.96, 0.92, 0.88, 0.84, 0.8) }

    /// What a win of a game with this base reward adds at this tier, in whole seconds.
    func reward(_ base: TimeInterval) -> TimeInterval { (base * rewardScale).rounded() }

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

    static func < (a: Tier, b: Tier) -> Bool { a.rawValue < b.rawValue }
}

/// How hard a run is right now. Levels 1...6 are the tiers, and no run goes past 6 at the moment
/// (the Psycho daily did, before the dailies became Classic and Expert). Past 6 there are no
/// harder settings to read, so every game keeps its tier 6 settings and the whole game runs faster,
/// while a win pays less and a loss costs more. It is shown to the player as "Tier 7", "Tier 8"...
struct RunLevel: Hashable, Comparable {
    /// The highest level: tier 6 at about one and a half times the speed.
    static let top = 12

    let number: Int

    init(_ number: Int) {
        self.number = min(max(number, 1), Self.top)
    }

    init(_ tier: Tier) {
        number = tier.rawValue
    }

    /// The tier the games read their settings from.
    var tier: Tier { Tier(rawValue: min(number, Tier.six.rawValue)) ?? .six }

    /// Steps past tier 6.
    var over: Int { max(0, number - Tier.six.rawValue) }

    /// How fast every game's clock runs: 8% faster for each step past tier 6.
    var speed: Double { 1 + 0.08 * Double(over) }

    /// Share of a game's reward a win pays. Past tier 6 it keeps dropping 4% a step, to 60% at the
    /// least. A fixed-length game is at most `reward - 3` seconds long and runs `speed` times faster,
    /// so a win still adds more time than it took.
    var rewardScale: Double { max(0.6, tier.rewardScale - 0.04 * Double(over)) }

    func reward(_ base: TimeInterval) -> TimeInterval { (base * rewardScale).rounded() }

    /// Seconds a loss costs: a second more for each step past tier 6.
    var failurePenalty: TimeInterval { tier.failurePenalty + TimeInterval(over) }

    static func < (a: RunLevel, b: RunLevel) -> Bool { a.number < b.number }
}

/// Maps progress in a run to a 0...1 difficulty via the tier.
enum DifficultyCurve {
    /// Tier 1's difficulty.
    static let baseline: Double = Tier.one.difficulty

    static func difficulty(forScore score: Int) -> Double {
        Tier.forScore(score).difficulty
    }
}
