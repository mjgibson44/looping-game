import Foundation

struct PictureSelectRule: Identifiable {
    enum Kind {
        /// `matches` returns nil when the item can't be used for this rule (debatable or not applicable).
        /// `tempting` marks non-matching items that look like they might match (used more at higher difficulty).
        case filter(matches: (PictureSelectItem) -> Bool?, tempting: ((PictureSelectItem) -> Bool)?)
        /// Tap items in order of `value`, ascending or descending.
        case order(value: (PictureSelectItem) -> Double?, ascending: Bool)
    }

    let id: String
    let phrase: String
    let kind: Kind
    /// Combines two attributes ("animals that can fly").
    var isCombined = false
    /// A combined rule whose second half is negated ("animals that can't fly"). Only from tier 3.
    var isNegated = false
    /// For combined rules: one predicate per half. Tempting decoys are drawn alternately from each half,
    /// so a rare half (flying non-animals) still shows up next to a common one (non-flying animals).
    var decoyHalves: [(PictureSelectItem) -> Bool] = []

    var isOrder: Bool {
        if case .order = kind { true } else { false }
    }

    /// nil = item is not eligible. For order rules every item with a value is eligible and "matches".
    func matches(_ item: PictureSelectItem) -> Bool? {
        switch kind {
        case .filter(let matches, _): matches(item)
        case .order(let value, _): value(item) == nil ? nil : true
        }
    }

    func value(_ item: PictureSelectItem) -> Double? {
        if case .order(let value, _) = kind { return value(item) }
        return nil
    }
}

enum PictureSelectRules {
    typealias Item = PictureSelectItem

    private static func filter(
        _ id: String, _ phrase: String,
        tempting: ((Item) -> Bool)? = nil,
        _ matches: @escaping (Item) -> Bool?
    ) -> PictureSelectRule {
        PictureSelectRule(id: id, phrase: phrase, kind: .filter(matches: matches, tempting: tempting))
    }

    /// Rule on a single tag ("Select the insects").
    private static func tagRule(
        _ id: String, _ phrase: String, _ tag: PictureSelectTag, tempting: ((Item) -> Bool)? = nil
    ) -> PictureSelectRule {
        filter(id, phrase, tempting: tempting) { $0.has(tag) }
    }

    /// "Select the animals with N legs". Non-animals never match; animals with debatable legs are skipped.
    private static func legsRule(_ legs: Int, _ phrase: String, tempting: @escaping (Item) -> Bool) -> PictureSelectRule {
        filter("legs\(legs)", phrase, tempting: tempting) { item in
            guard item.is(.animal) else { return false }
            guard let count = item.legs else { return nil }
            return count == legs
        }
    }

    /// "Select the red foods". Non-foods never match; foods with no single clear colour are skipped.
    private static func colorFoodRule(_ color: PictureSelectColor, _ phrase: String) -> PictureSelectRule {
        filter("food-\(color)", phrase, tempting: { $0.color == color || $0.is(.food) }) { item in
            guard item.is(.food) else { return false }
            guard let itemColor = item.color else { return nil }
            return itemColor == color
        }
    }

    /// "Select the animals that can fly". Three-valued AND: an item is a clear non-match if either half
    /// is clearly false (the sun is not an animal, so whether it "flies" doesn't matter), a match only if
    /// both halves are clearly true, and otherwise debatable and skipped (a chicken). Tempting decoys
    /// satisfy one half but not the other (a plane, a dog).
    private static func combined(
        _ id: String, _ phrase: String,
        _ first: @escaping (Item) -> Bool?, _ second: @escaping (Item) -> Bool?,
        negated: Bool = false
    ) -> PictureSelectRule {
        PictureSelectRule(
            id: id, phrase: phrase,
            kind: .filter(
                matches: { item in
                    let a = first(item), b = second(item)
                    if a == false || b == false { return false }
                    if a == true && b == true { return true }
                    return nil
                },
                tempting: { first($0) == true || second($0) == true }
            ),
            isCombined: true,
            isNegated: negated,
            decoyHalves: [{ first($0) == true }, { second($0) == true }]
        )
    }

    private static func tag(_ tag: PictureSelectTag) -> (Item) -> Bool? { { $0.has(tag) } }
    private static func color(_ color: PictureSelectColor) -> (Item) -> Bool? { { $0.color.map { $0 == color } } }
    /// The opposite of a clear-cut attribute; still nil when it's debatable.
    private static func not(_ predicate: @escaping (Item) -> Bool?) -> (Item) -> Bool? { { predicate($0).map(!) } }

    /// Two-attribute rules. Matches must be clear-cut on both attributes.
    static let combinedRules: [PictureSelectRule] = [
        combined("animals-fly", "Select the animals that can fly", tag(.animal), tag(.canFly)),
        combined("vehicles-fly", "Select the vehicles that can fly", tag(.vehicle), tag(.canFly)),
        combined("vehicles-wheels", "Select the vehicles with wheels", tag(.vehicle), tag(.hasWheels)),
        combined("mammals-water", "Select the mammals that live in water", tag(.mammal), tag(.livesInWater)),
        combined("fruits-red", "Select the red fruits", tag(.fruit), color(.red)),
        combined("fruits-yellow", "Select the yellow fruits", tag(.fruit), color(.yellow)),
        combined("vegetables-green", "Select the green vegetables", tag(.vegetable), color(.green)),
        // "Not" rules, from tier 3. The tempting decoys are the ones that have the attribute
        // (a flying animal for "animals that can't fly").
        combined("animals-noFly", "Select the animals that can't fly", tag(.animal), not(tag(.canFly)), negated: true),
        combined("vehicles-noWheels", "Select the vehicles without wheels", tag(.vehicle), not(tag(.hasWheels)), negated: true),
        combined("vehicles-noFly", "Select the vehicles that can't fly", tag(.vehicle), not(tag(.canFly)), negated: true),
        combined("animals-land", "Select the animals that don't live in water", tag(.animal), not(tag(.livesInWater)), negated: true),
        combined("fruits-notRed", "Select the fruits that aren't red", tag(.fruit), not(color(.red)), negated: true),
    ]

    static let all: [PictureSelectRule] = singleRules + combinedRules

    private static let singleRules: [PictureSelectRule] = [
        legsRule(6, "Select the animals with 6 legs") { item in
            item.legs == 8 || (item.is(.animal) && (item.size ?? 1) <= 0.15)
        },
        legsRule(4, "Select the animals with 4 legs") { $0.is(.animal) },
        legsRule(2, "Select the animals with 2 legs") { $0.is(.animal) },
        legsRule(0, "Select the animals with no legs") { $0.is(.animal) || $0.is(.livesInWater) },

        tagRule("fly", "Select the things that can fly", .canFly,
                tempting: { $0.is(.bird) || $0.is(.insect) || $0.is(.vehicle) || $0.is(.space) }),
        filter("water", "Select the animals that live in water",
               tempting: { $0.is(.animal) || $0.is(.vehicle) }) { item in
            guard let lives = item.has(.livesInWater) else { return nil }
            return item.is(.animal) && lives
        },
        filter("notAlive", "Select the things that aren't alive",
               tempting: { $0.is(.plant) }) { item in
            item.has(.alive).map { !$0 }
        },
        tagRule("alive", "Select the living things", .alive,
                tempting: { $0.is(.vehicle) || $0.is(.space) }),

        tagRule("birds", "Select the birds", .bird,
                tempting: { $0.is(.canFly) || $0.is(.animal) }),
        tagRule("insects", "Select the insects", .insect,
                tempting: { $0.legs == 8 || ($0.is(.animal) && ($0.size ?? 1) <= 0.15) }),
        tagRule("fish", "Select the fish", .fish,
                tempting: { $0.is(.livesInWater) || $0.has(.livesInWater) == nil && $0.is(.animal) }),
        tagRule("mammals", "Select the mammals", .mammal,
                tempting: { $0.is(.animal) }),
        tagRule("reptiles", "Select the reptiles", .reptile,
                tempting: { $0.is(.animal) && $0.legs != nil }),
        tagRule("plants", "Select the plants", .plant,
                tempting: { $0.is(.alive) }),

        tagRule("fruits", "Select the fruits", .fruit, tempting: { $0.is(.food) }),
        tagRule("vegetables", "Select the vegetables", .vegetable, tempting: { $0.is(.food) }),
        colorFoodRule(.red, "Select the red foods"),
        colorFoodRule(.yellow, "Select the yellow foods"),
        colorFoodRule(.green, "Select the green foods"),

        tagRule("vehicles", "Select the vehicles", .vehicle,
                tempting: { $0.is(.hasWheels) || $0.is(.canFly) }),
        tagRule("wheels", "Select the things with wheels", .hasWheels,
                tempting: { $0.is(.vehicle) }),
        tagRule("space", "Select the things found in space", .space,
                tempting: { $0.is(.canFly) || $0.name == "cloud" || $0.name == "rainbow" }),
        tagRule("instruments", "Select the musical instruments", .instrument,
                tempting: { ["microphone", "headphones", "radio"].contains($0.name) || !$0.is(.alive) }),
        tagRule("tools", "Select the tools", .tool,
                tempting: { !$0.is(.alive) && !$0.is(.food) }),
        tagRule("balls", "Select the balls", .ball,
                tempting: { $0.is(.fruit) || $0.is(.space) }),
        tagRule("clothes", "Select the clothes", .clothing,
                tempting: { !$0.is(.alive) && !$0.is(.food) }),

        PictureSelectRule(id: "size-up", phrase: "Tap smallest to largest", kind: .order(value: \.size, ascending: true)),
        PictureSelectRule(id: "size-down", phrase: "Tap largest to smallest", kind: .order(value: \.size, ascending: false)),
        PictureSelectRule(id: "weight-up", phrase: "Tap lightest to heaviest", kind: .order(value: \.weight, ascending: true)),
        PictureSelectRule(id: "weight-down", phrase: "Tap heaviest to lightest", kind: .order(value: \.weight, ascending: false)),
        PictureSelectRule(id: "speed-up", phrase: "Tap slowest to fastest", kind: .order(value: \.speed, ascending: true)),
        PictureSelectRule(id: "speed-down", phrase: "Tap fastest to slowest", kind: .order(value: \.speed, ascending: false)),
    ]
}
