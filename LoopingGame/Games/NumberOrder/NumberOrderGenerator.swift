import Foundation

/// A number shown on a floating shape, stored exactly as a fraction so ordering never depends on
/// floating-point rounding.
struct NumberOrderValue: Hashable {
    enum Style: Hashable { case integer, fraction, decimal }

    let numerator: Int
    /// Always positive. 1 for integers, 10 for decimals, the reduced denominator for fractions.
    let denominator: Int
    let style: Style

    static func integer(_ n: Int) -> NumberOrderValue { .init(numerator: n, denominator: 1, style: .integer) }
    /// Tenths, shown as e.g. `−1.5`.
    static func tenths(_ n: Int) -> NumberOrderValue { .init(numerator: n, denominator: 10, style: .decimal) }
    /// A fraction in lowest terms.
    static func fraction(_ n: Int, _ d: Int) -> NumberOrderValue {
        let g = gcd(abs(n), d)
        return .init(numerator: n / g, denominator: d / g, style: .fraction)
    }

    var value: Double { Double(numerator) / Double(denominator) }
    var isNegative: Bool { numerator < 0 }

    /// Unicode minus reads better than a hyphen at large sizes.
    var sign: String { numerator < 0 ? "−" : "" }

    /// Single-line text. Fractions are drawn stacked by the view, using `sign`, `numerator` and
    /// `denominator` directly.
    var text: String {
        let n = abs(numerator)
        switch style {
        case .integer: return sign + "\(n)"
        case .fraction: return sign + "\(n)/\(denominator)"
        case .decimal: return sign + "\(n / denominator).\(n % denominator)"
        }
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int {
        b == 0 ? max(a, 1) : gcd(b, a % b)
    }
}

/// One round: the numbers, where their shapes start and how they drift.
///
/// The field is `width` × `height` abstract units (y down). Every shape collides as a circle of
/// `radius`.
struct NumberOrderPuzzle: Equatable {
    struct Item: Equatable {
        let value: NumberOrderValue
        let x: Double
        let y: Double
        let vx: Double
        let vy: Double
        /// Cosmetic: index into the view's shape list.
        let shape: Int
        /// Cosmetic: index into the view's colour list.
        let color: Int
    }

    let items: [Item]
    /// true: tap smallest to largest. false: largest to smallest.
    let ascending: Bool

    static let width = 1.0
    static let height = 1.2
    static let radius = 0.1
    static let shapeCount = 4
    static let colorCount = 6

    var count: Int { items.count }

    /// Item indices in the order they must be tapped.
    var order: [Int] {
        let sorted = items.indices.sorted { items[$0].value.value < items[$1].value.value }
        return ascending ? sorted : Array(sorted.reversed())
    }
}

enum NumberOrderGenerator {
    struct Settings: Equatable {
        /// Shapes on the field.
        let count: Int
        /// Range for whole numbers.
        let integers: ClosedRange<Int>
        /// How many of the numbers are fractions (e.g. ¾, −5/4).
        let fractions: Int
        /// How many are decimals in tenths (e.g. 0.5, −2.3).
        let decimals: Int
        /// At least this many numbers are negative.
        let minNegatives: Int
        /// Denominators fractions are drawn from (before reducing).
        let denominators: [Int]
        /// Any two numbers differ by at least this much, so no comparison is a coin flip.
        let minGap: Double
        /// Drift speed in units per second.
        let speed: Double
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    static func settings(for tier: Tier) -> Settings {
        tier.pick(
            /* tier 1 */ Settings(count: 5, integers: 1...20, fractions: 0, decimals: 0, minNegatives: 0,
                                  denominators: [], minGap: 1, speed: 0.1),
            /* tier 2 */ Settings(count: 6, integers: -12...15, fractions: 0, decimals: 0, minNegatives: 2,
                                  denominators: [], minGap: 1, speed: 0.13),
            /* tier 3 */ Settings(count: 6, integers: -9...9, fractions: 2, decimals: 0, minNegatives: 2,
                                  denominators: [2, 3, 4], minGap: 0.25, speed: 0.15),
            /* tier 4 */ Settings(count: 7, integers: -9...9, fractions: 2, decimals: 2, minNegatives: 2,
                                  denominators: [2, 3, 4, 5, 8], minGap: 0.15, speed: 0.18),
            /* tier 5 */ Settings(count: 7, integers: -5...5, fractions: 3, decimals: 2, minNegatives: 3,
                                  denominators: [2, 3, 4, 5, 6, 8], minGap: 0.12, speed: 0.2),
            /* tier 6 */ Settings(count: 8, integers: -3...3, fractions: 3, decimals: 3, minNegatives: 3,
                                  denominators: [2, 3, 4, 5, 6, 8], minGap: 0.1, speed: 0.22)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> NumberOrderPuzzle {
        let settings = settings(difficulty: difficulty)
        let values = makeValues(settings, rng: &rng)
        let positions = placeItems(count: values.count, rng: &rng)
        let shapes = (0..<values.count).map { _ in Int.random(in: 0..<NumberOrderPuzzle.shapeCount, using: &rng) }
        let colorStart = Int.random(in: 0..<NumberOrderPuzzle.colorCount, using: &rng)

        var items: [NumberOrderPuzzle.Item] = []
        for (index, value) in values.enumerated() {
            let angle = rng.unit() * 2 * Double.pi
            let speed = settings.speed * Double.lerp(0.8, 1.2, rng.unit())
            items.append(.init(
                value: value,
                x: positions[index].x,
                y: positions[index].y,
                vx: cos(angle) * speed,
                vy: sin(angle) * speed,
                shape: shapes[index],
                color: (colorStart + index) % NumberOrderPuzzle.colorCount
            ))
        }
        return NumberOrderPuzzle(items: items, ascending: rng.chance(0.5))
    }

    // MARK: - Numbers

    /// Distinct numbers, at least `minGap` apart, with enough negatives. Shuffled so the kinds
    /// aren't grouped.
    static func makeValues(_ settings: Settings, rng: inout SeededRNG) -> [NumberOrderValue] {
        let integerCount = settings.count - settings.fractions - settings.decimals
        var kinds = [NumberOrderValue.Style](repeating: .integer, count: integerCount)
        kinds += [NumberOrderValue.Style](repeating: .fraction, count: settings.fractions)
        kinds += [NumberOrderValue.Style](repeating: .decimal, count: settings.decimals)

        var fallback: [NumberOrderValue] = []
        for _ in 0..<200 {
            kinds.shuffle(using: &rng)
            var values: [NumberOrderValue] = []
            for kind in kinds {
                for _ in 0..<60 {
                    let candidate = randomValue(kind, settings: settings, rng: &rng)
                    if values.allSatisfy({ abs($0.value - candidate.value) >= settings.minGap - 1e-9 }) {
                        values.append(candidate)
                        break
                    }
                }
            }
            guard values.count == settings.count else { continue }
            if fallback.isEmpty { fallback = values }
            if values.filter(\.isNegative).count >= settings.minNegatives { return values }
        }
        // Practically unreachable (tests check many seeds); still a valid, playable round.
        return fallback.isEmpty ? (1...settings.count).map { NumberOrderValue.integer($0) } : fallback
    }

    private static func randomValue(
        _ style: NumberOrderValue.Style, settings: Settings, rng: inout SeededRNG
    ) -> NumberOrderValue {
        switch style {
        case .integer:
            return .integer(Int.random(in: settings.integers, using: &rng))
        case .fraction:
            // Proper or improper, between −2 and 2, never a whole number.
            let d = settings.denominators.randomElement(using: &rng) ?? 2
            var n = 0
            repeat {
                n = Int.random(in: -(2 * d - 1)...(2 * d - 1), using: &rng)
            } while n % d == 0
            return .fraction(n, d)
        case .decimal:
            // Tenths between −2.9 and 2.9, never a whole number.
            var n = 0
            repeat {
                n = Int.random(in: -29...29, using: &rng)
            } while n % 10 == 0
            return .tenths(n)
        }
    }

    // MARK: - Layout

    /// Start positions that don't overlap (with a small gap) and stay inside the field.
    static func placeItems(count: Int, rng: inout SeededRNG) -> [(x: Double, y: Double)] {
        let r = NumberOrderPuzzle.radius
        let minDistance = 2 * r + 0.03
        var placed: [(x: Double, y: Double)] = []
        var attempts = 0
        while placed.count < count {
            attempts += 1
            let p = (
                x: Double.lerp(r, NumberOrderPuzzle.width - r, rng.unit()),
                y: Double.lerp(r, NumberOrderPuzzle.height - r, rng.unit())
            )
            // After many misses accept anything; the model separates overlaps on the first step.
            if attempts > 2000 || placed.allSatisfy({ hypot($0.x - p.x, $0.y - p.y) >= minDistance }) {
                placed.append(p)
            }
        }
        return placed
    }
}
