import Foundation

/// The shapes that can flash. Each is drawn inside its item's bounding circle.
enum FlashCountKind: Int, CaseIterable, Hashable {
    case star, circle, square, triangle, heart, diamond

    /// Plural name for the headline ("Count the stars").
    var plural: String {
        switch self {
        case .star: "stars"
        case .circle: "circles"
        case .square: "squares"
        case .triangle: "triangles"
        case .heart: "hearts"
        case .diamond: "diamonds"
        }
    }
}

/// One shape on the field.
struct FlashCountItem: Equatable {
    let kind: FlashCountKind
    /// Index into the view's palette (`0..<FlashCountPuzzle.colorCount`).
    let color: Int
    /// Centre in field units (`0...width` × `0...height`, y down).
    let x: Double
    let y: Double
    /// Bounding radius in field units: the shape is drawn entirely inside this circle.
    let radius: Double
    /// Slight tilt in radians. Always 0 for circles.
    let rotation: Double
}

/// One round: the shapes, which kind to count, and how long they stay on screen.
struct FlashCountPuzzle: Equatable {
    let items: [FlashCountItem]
    let targetKind: FlashCountKind
    /// The colour every target shares, or nil when targets come in mixed colours.
    let targetColor: Int?
    /// Seconds the shapes are on screen.
    let flashDuration: Double

    /// Field size in abstract units. The view scales it uniformly to fit.
    static let width = 1.0
    static let height = 0.8
    static let colorCount = 7
    /// Clear space between any two shapes' bounding circles.
    static let minGap = 0.02
    /// Clear space between a shape's bounding circle and the field edge.
    static let edgeMargin = 0.012

    /// The answer: how many items are of the target kind.
    var count: Int { items.filter { $0.kind == targetKind }.count }
    var hasDistractors: Bool { items.contains { $0.kind != targetKind } }
}

enum FlashCountGenerator {
    /// How distractor colours relate to the targets' colour.
    enum ColorRule: Equatable {
        /// No distractors: every shape gets any colour.
        case mixed
        /// Targets share one colour and no distractor uses it.
        case targetColorReserved
        /// Targets share one colour and distractors often use it too, so only the shape tells them apart.
        case targetColorShared
    }

    struct Parameters: Equatable {
        let targets: ClosedRange<Int>
        let distractors: ClosedRange<Int>
        /// How many other kinds the distractors are drawn from.
        let distractorKinds: Int
        let flashDuration: Double
        /// Bounding radius range in field units (the field is 1 wide).
        let radius: ClosedRange<Double>
        let colorRule: ColorRule
    }

    /// Chance a distractor takes the targets' colour under `.targetColorShared`.
    static let sharedColorChance = 0.5
    /// Largest tilt either way, in radians (about 17°).
    static let maxRotation = 0.3

    // MARK: - Tier table (tune here)
    //
    // | Tier | Targets | Distractors      | Flash | Radius      | Colours                     |
    // |------|---------|------------------|-------|-------------|-----------------------------|
    // | 1    | 4–8     | none             | 1.3s  | 0.075–0.105 | mixed                       |
    // | 2    | 6–10    | none             | 1.0s  | 0.065–0.095 | mixed                       |
    // | 3    | 6–10    | 3–5 of 2 kinds   | 0.9s  | 0.055–0.085 | targets one colour, reserved |
    // | 4    | 7–11    | 4–6 of 3 kinds   | 0.8s  | 0.050–0.075 | targets one colour, shared   |
    // | 5    | 7–11    | 5–7 of 3 kinds   | 0.75s | 0.050–0.070 | targets one colour, shared   |
    // | 6    | 7–11    | 6–8 of 4 kinds   | 0.7s  | 0.050–0.065 | targets one colour, shared   |
    //
    // Tiers 5 and 6 keep tier 4's target count (more than 11 can't be counted in a flash) and get
    // harder through more distractors, smaller shapes and a shorter flash.
    static func parameters(difficulty: Double) -> Parameters {
        let tier = Tier(difficulty: difficulty)
        return Parameters(
            targets: tier.pick(4...8, 6...10, 6...10, 7...11, 7...11, 7...11),
            distractors: tier.pick(0...0, 0...0, 3...5, 4...6, 5...7, 6...8),
            distractorKinds: tier.pick(0, 0, 2, 3, 3, 4),
            flashDuration: tier.pick(1.3, 1.0, 0.9, 0.8, 0.75, 0.7),
            radius: tier.pick(0.075...0.105, 0.065...0.095, 0.055...0.085, 0.05...0.075, 0.05...0.07, 0.05...0.065),
            colorRule: tier.pick(.mixed, .mixed, .targetColorReserved, .targetColorShared, .targetColorShared, .targetColorShared)
        )
    }

    static func generate(difficulty: Double, rng: inout SeededRNG) -> FlashCountPuzzle {
        let params = parameters(difficulty: difficulty)
        let targetKind = FlashCountKind.allCases.randomElement(using: &rng)!
        let targetCount = Int.random(in: params.targets, using: &rng)
        let distractorCount = Int.random(in: params.distractors, using: &rng)
        let otherKinds = Array(
            FlashCountKind.allCases.filter { $0 != targetKind }.shuffled(using: &rng).prefix(max(1, params.distractorKinds))
        )
        let targetColor = Int.random(in: 0..<FlashCountPuzzle.colorCount, using: &rng)

        var looks: [(kind: FlashCountKind, color: Int)] = []
        for _ in 0..<targetCount {
            let color = params.colorRule == .mixed ? Int.random(in: 0..<FlashCountPuzzle.colorCount, using: &rng) : targetColor
            looks.append((kind: targetKind, color: color))
        }
        for index in 0..<distractorCount {
            // Cycle through the distractor kinds so each one shows up.
            let kind = otherKinds[index % otherKinds.count]
            let color: Int
            switch params.colorRule {
            case .mixed:
                color = Int.random(in: 0..<FlashCountPuzzle.colorCount, using: &rng)
            case .targetColorReserved:
                color = otherColor(than: targetColor, rng: &rng)
            case .targetColorShared:
                color = rng.chance(sharedColorChance) ? targetColor : otherColor(than: targetColor, rng: &rng)
            }
            looks.append((kind: kind, color: color))
        }
        looks.shuffle(using: &rng)

        let spots = layout(count: looks.count, radius: params.radius, rng: &rng)
        var items: [FlashCountItem] = []
        for (look, spot) in zip(looks, spots) {
            let rotation = look.kind == .circle ? 0 : Double.lerp(-maxRotation, maxRotation, rng.unit())
            items.append(FlashCountItem(
                kind: look.kind, color: look.color, x: spot.x, y: spot.y, radius: spot.radius, rotation: rotation
            ))
        }
        return FlashCountPuzzle(
            items: items,
            targetKind: targetKind,
            targetColor: params.colorRule == .mixed ? nil : targetColor,
            flashDuration: params.flashDuration
        )
    }

    private static func otherColor(than color: Int, rng: inout SeededRNG) -> Int {
        (color + Int.random(in: 1..<FlashCountPuzzle.colorCount, using: &rng)) % FlashCountPuzzle.colorCount
    }

    // MARK: - Layout

    /// A placed bounding circle in field units.
    struct Spot: Equatable {
        let x: Double
        let y: Double
        let radius: Double
    }

    static let layoutAttempts = 60
    static let triesPerItem = 120

    /// Bounding circles that never overlap (with `minGap` between them) and sit inside the field.
    /// Random sizes and positions; falls back to a plain grid at the smallest size if the random
    /// scatter keeps failing (practically never: tests check many seeds).
    static func layout(count: Int, radius: ClosedRange<Double>, rng: inout SeededRNG) -> [Spot] {
        for _ in 0..<layoutAttempts {
            var radii: [Double] = []
            for _ in 0..<count {
                radii.append(Double.lerp(radius.lowerBound, radius.upperBound, rng.unit()))
            }
            // Biggest first: they're the hardest to fit.
            radii.sort(by: >)
            if let spots = scatter(radii: radii, rng: &rng) { return spots }
        }
        return gridLayout(count: count, radius: radius.lowerBound, rng: &rng)
    }

    private static func scatter(radii: [Double], rng: inout SeededRNG) -> [Spot]? {
        let margin = FlashCountPuzzle.edgeMargin
        var placed: [Spot] = []
        for r in radii {
            var found: Spot?
            for _ in 0..<triesPerItem {
                let spot = Spot(
                    x: Double.lerp(r + margin, FlashCountPuzzle.width - r - margin, rng.unit()),
                    y: Double.lerp(r + margin, FlashCountPuzzle.height - r - margin, rng.unit()),
                    radius: r
                )
                if placed.allSatisfy({ isClear($0, spot) }) {
                    found = spot
                    break
                }
            }
            guard let found else { return nil }
            placed.append(found)
        }
        return placed
    }

    /// Cell centres of a grid with enough cells, all at one radius. Always valid for every tier's
    /// largest count at its smallest radius.
    static func gridLayout(count: Int, radius: Double, rng: inout SeededRNG) -> [Spot] {
        guard count > 0 else { return [] }
        let w = FlashCountPuzzle.width, h = FlashCountPuzzle.height
        let cols = max(1, Int((Double(count) * w / h).squareRoot().rounded(.up)))
        let rows = Int((Double(count) / Double(cols)).rounded(.up))
        let cellWidth = w / Double(cols), cellHeight = h / Double(rows)
        let cells = Array(0..<(cols * rows)).shuffled(using: &rng).prefix(count)
        return cells.map { cell in
            Spot(
                x: (Double(cell % cols) + 0.5) * cellWidth,
                y: (Double(cell / cols) + 0.5) * cellHeight,
                radius: radius
            )
        }
    }

    static func isClear(_ a: Spot, _ b: Spot) -> Bool {
        hypot(a.x - b.x, a.y - b.y) >= a.radius + b.radius + FlashCountPuzzle.minGap
    }
}
