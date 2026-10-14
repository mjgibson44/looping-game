import Foundation

enum PictureSelectTag: Hashable, CaseIterable {
    // Kinds
    case animal, insect, bird, fish, mammal, reptile
    case plant, fruit, vegetable, food
    case vehicle, space, tool, instrument, ball, clothing, building
    // Properties
    case alive, canFly, livesInWater, hasWheels
}

enum PictureSelectColor: Hashable {
    case red, yellow, green, orange, purple, brown, blue
}

/// One picture the game can show. Every attribute is curated to be uncontroversial:
/// - A tag in `unsure` is debatable for this item (is a tomato a fruit? can a chicken fly?), so rules about that
///   tag never use the item, as a match or as a distractor.
/// - A `nil` number or colour means "debatable or varies too much", and order/colour rules skip the item.
struct PictureSelectItem: Hashable, Identifiable {
    let name: String
    let emoji: String
    let tags: Set<PictureSelectTag>
    let unsure: Set<PictureSelectTag>
    let legs: Int?
    /// Typical overall size (largest dimension) in metres.
    let size: Double?
    /// Typical weight in kilograms.
    let weight: Double?
    /// Typical top speed in km/h.
    let speed: Double?
    let color: PictureSelectColor?

    var id: String { name }

    /// `nil` when the tag is debatable for this item.
    func has(_ tag: PictureSelectTag) -> Bool? {
        unsure.contains(tag) ? nil : tags.contains(tag)
    }

    func `is`(_ tag: PictureSelectTag) -> Bool { has(tag) == true }
}

enum PictureSelectCatalog {
    typealias Item = PictureSelectItem
    typealias Tag = PictureSelectTag

    // MARK: Builders

    private static func animal(
        _ name: String, _ emoji: String, _ extra: Set<Tag> = [], unsure: Set<Tag> = [],
        legs: Int?, size: Double? = nil, weight: Double? = nil, speed: Double? = nil,
        color: PictureSelectColor? = nil
    ) -> Item {
        Item(name: name, emoji: emoji, tags: extra.union([.animal, .alive]), unsure: unsure,
             legs: legs, size: size, weight: weight, speed: speed, color: color)
    }

    private static func plant(
        _ name: String, _ emoji: String, size: Double? = nil, color: PictureSelectColor? = nil
    ) -> Item {
        Item(name: name, emoji: emoji, tags: [.plant, .alive], unsure: [],
             legs: nil, size: size, weight: nil, speed: nil, color: color)
    }

    /// Foods are never used for "alive" or "plant" rules: whether an apple is alive or a plant is debatable.
    private static func food(
        _ name: String, _ emoji: String, _ extra: Set<Tag> = [], unsure: Set<Tag> = [],
        size: Double? = nil, weight: Double? = nil, color: PictureSelectColor? = nil
    ) -> Item {
        Item(name: name, emoji: emoji, tags: extra.union([.food]), unsure: unsure.union([.alive, .plant]),
             legs: nil, size: size, weight: weight, speed: nil, color: color)
    }

    /// Non-living things.
    private static func thing(
        _ name: String, _ emoji: String, _ tags: Set<Tag> = [], unsure: Set<Tag> = [],
        size: Double? = nil, weight: Double? = nil, speed: Double? = nil, color: PictureSelectColor? = nil
    ) -> Item {
        Item(name: name, emoji: emoji, tags: tags, unsure: unsure,
             legs: nil, size: size, weight: weight, speed: speed, color: color)
    }

    // MARK: Items

    static let all: [Item] = minibeasts + mammals + birds + waterAnimals + reptiles + plants
        + fruits + vegetables + otherFoods + vehicles + sky + music + tools + balls + clothes + places + objects

    private static let minibeasts: [Item] = [
        animal("ant", "🐜", [.insect], unsure: [.canFly], legs: 6, size: 0.005, weight: 3e-6, speed: 0.3),
        animal("bee", "🐝", [.insect, .canFly], legs: 6, size: 0.015, weight: 1e-4, speed: 25),
        animal("butterfly", "🦋", [.insect, .canFly], legs: 6, size: 0.06, weight: 5e-4),
        animal("ladybug", "🐞", [.insect, .canFly], legs: 6, size: 0.008, weight: 2e-5, color: .red),
        animal("beetle", "🪲", [.insect], unsure: [.canFly], legs: 6),
        animal("fly", "🪰", [.insect, .canFly], legs: 6, size: 0.007, weight: 1e-5, speed: 7),
        animal("mosquito", "🦟", [.insect, .canFly], legs: 6, size: 0.005, weight: 2.5e-6, speed: 2),
        animal("cricket", "🦗", [.insect], unsure: [.canFly], legs: 6),
        animal("spider", "🕷️", legs: 8),
        animal("scorpion", "🦂", legs: 8),
        animal("snail", "🐌", unsure: [.livesInWater], legs: 0, size: 0.03, weight: 0.01, speed: 0.05),
        animal("worm", "🪱", legs: 0, size: 0.15),
    ]

    private static let mammals: [Item] = [
        animal("mouse", "🐁", [.mammal], legs: 4, size: 0.08, weight: 0.02, speed: 13),
        animal("hedgehog", "🦔", [.mammal], legs: 4, size: 0.2, weight: 0.8),
        animal("squirrel", "🐿️", [.mammal], legs: 4, weight: 0.5),
        animal("rabbit", "🐇", [.mammal], legs: 4, size: 0.4, weight: 2),
        animal("cat", "🐈", [.mammal], legs: 4, size: 0.5, weight: 4, speed: 48),
        animal("dog", "🐕", [.mammal], legs: 4),
        animal("pig", "🐖", [.mammal], legs: 4, size: 1.5, weight: 100, speed: 17),
        animal("sheep", "🐑", [.mammal], legs: 4, size: 1.3, weight: 70),
        animal("goat", "🐐", [.mammal], legs: 4, size: 1.3, weight: 60),
        animal("horse", "🐎", [.mammal], legs: 4, size: 2.4, weight: 500, speed: 70),
        animal("cow", "🐄", [.mammal], legs: 4, size: 2.4, weight: 700),
        animal("lion", "🦁", [.mammal], legs: 4, size: 2.5, weight: 190, speed: 80),
        animal("tiger", "🐅", [.mammal], legs: 4, size: 2.8, weight: 220),
        animal("zebra", "🦓", [.mammal], legs: 4, size: 2.4, weight: 350),
        animal("giraffe", "🦒", [.mammal], legs: 4, size: 5, weight: 1200),
        animal("elephant", "🐘", [.mammal], legs: 4, size: 6, weight: 5000),
        animal("hippo", "🦛", [.mammal], unsure: [.livesInWater], legs: 4, size: 4, weight: 1500),
        animal("rhino", "🦏", [.mammal], legs: 4, size: 3.5, weight: 2300),
        animal("camel", "🐫", [.mammal], legs: 4, size: 3, weight: 500),
        animal("bear", "🐻", [.mammal], legs: 4, size: 2),
        animal("kangaroo", "🦘", [.mammal], legs: 2, size: 1.5, weight: 60),
        animal("gorilla", "🦍", [.mammal], legs: nil, size: 1.7, weight: 160),
        animal("monkey", "🐒", [.mammal], legs: nil),
        animal("sloth", "🦥", [.mammal], legs: 4, size: 0.6, weight: 5, speed: 0.27),
        animal("bat", "🦇", [.mammal, .canFly], legs: nil),
        animal("otter", "🦦", [.mammal], unsure: [.livesInWater], legs: 4),
        animal("beaver", "🦫", [.mammal], unsure: [.livesInWater], legs: 4),
        animal("seal", "🦭", [.mammal], unsure: [.livesInWater], legs: nil),
        animal("whale", "🐋", [.mammal, .livesInWater], legs: 0, size: 15, weight: 30000),
        animal("dolphin", "🐬", [.mammal, .livesInWater], legs: 0, size: 2.5, weight: 200),
    ]

    private static let birds: [Item] = [
        animal("eagle", "🦅", [.bird, .canFly], legs: 2, weight: 5),
        animal("owl", "🦉", [.bird, .canFly], legs: 2, size: 0.4, weight: 1.5),
        animal("parrot", "🦜", [.bird, .canFly], legs: 2),
        animal("duck", "🦆", [.bird, .canFly], unsure: [.livesInWater], legs: 2, size: 0.5, weight: 1.2),
        animal("swan", "🦢", [.bird, .canFly], unsure: [.livesInWater], legs: 2, size: 1.4, weight: 10),
        animal("flamingo", "🦩", [.bird, .canFly], unsure: [.livesInWater], legs: 2, size: 1.2, weight: 3),
        animal("dove", "🕊️", [.bird, .canFly], legs: 2, size: 0.3, weight: 0.3),
        animal("chicken", "🐔", [.bird], unsure: [.canFly], legs: 2, size: 0.4, weight: 2.5, speed: 14),
        animal("penguin", "🐧", [.bird], unsure: [.livesInWater], legs: 2),
        animal("peacock", "🦚", [.bird], unsure: [.canFly], legs: 2),
    ]

    private static let waterAnimals: [Item] = [
        animal("fish", "🐟", [.fish, .livesInWater], legs: 0),
        animal("tropical fish", "🐠", [.fish, .livesInWater], legs: 0),
        animal("blowfish", "🐡", [.fish, .livesInWater], legs: 0),
        animal("shark", "🦈", [.fish, .livesInWater], legs: 0),
        animal("octopus", "🐙", [.livesInWater], legs: nil),
        animal("squid", "🦑", [.livesInWater], legs: nil),
        animal("jellyfish", "🪼", [.livesInWater], legs: nil),
        animal("shrimp", "🦐", [.livesInWater], legs: nil),
        animal("crab", "🦀", unsure: [.livesInWater], legs: nil, color: .red),
    ]

    private static let reptiles: [Item] = [
        animal("snake", "🐍", [.reptile], legs: 0),
        animal("turtle", "🐢", [.reptile], unsure: [.livesInWater], legs: 4),
        animal("crocodile", "🐊", [.reptile], unsure: [.livesInWater], legs: 4, size: 4.5),
        animal("lizard", "🦎", [.reptile], legs: 4),
        animal("frog", "🐸", unsure: [.livesInWater], legs: 4, size: 0.08, color: .green),
    ]

    private static let plants: [Item] = [
        plant("tree", "🌳", size: 15, color: .green),
        plant("pine tree", "🌲", size: 20, color: .green),
        plant("palm tree", "🌴", size: 15),
        plant("cactus", "🌵", color: .green),
        plant("sunflower", "🌻", size: 2, color: .yellow),
        plant("tulip", "🌷", size: 0.4),
        plant("rose", "🌹", color: .red),
        plant("herb", "🌿", color: .green),
        plant("seedling", "🌱", size: 0.05, color: .green),
    ]

    private static let fruits: [Item] = [
        food("apple", "🍎", [.fruit], size: 0.08, weight: 0.2, color: .red),
        food("green apple", "🍏", [.fruit], size: 0.08, weight: 0.2, color: .green),
        food("banana", "🍌", [.fruit], size: 0.2, weight: 0.12, color: .yellow),
        food("lemon", "🍋", [.fruit], size: 0.08, weight: 0.1, color: .yellow),
        food("strawberry", "🍓", [.fruit], size: 0.03, weight: 0.015, color: .red),
        food("cherries", "🍒", [.fruit], color: .red),
        food("grapes", "🍇", [.fruit], color: .purple),
        food("orange", "🍊", [.fruit], size: 0.07, weight: 0.15, color: .orange),
        food("watermelon", "🍉", [.fruit], size: 0.3, weight: 5),
        food("pineapple", "🍍", [.fruit], size: 0.3, weight: 1.5),
        food("peach", "🍑", [.fruit], size: 0.07, weight: 0.15),
        food("pear", "🍐", [.fruit], size: 0.1, weight: 0.18),
        food("mango", "🥭", [.fruit], size: 0.12, weight: 0.3),
        food("kiwi", "🥝", [.fruit], size: 0.06, weight: 0.08),
        food("blueberries", "🫐", [.fruit], color: .blue),
    ]

    private static let vegetables: [Item] = [
        food("carrot", "🥕", [.vegetable], size: 0.2, weight: 0.07, color: .orange),
        food("broccoli", "🥦", [.vegetable], size: 0.15, weight: 0.3, color: .green),
        food("lettuce", "🥬", [.vegetable], size: 0.25, weight: 0.5, color: .green),
        food("potato", "🥔", [.vegetable], size: 0.1, weight: 0.2, color: .brown),
        food("onion", "🧅", [.vegetable], size: 0.08, weight: 0.15),
        food("garlic", "🧄", [.vegetable], size: 0.05, weight: 0.05),
        // Fruit or vegetable? Debatable, so never used for either rule.
        food("tomato", "🍅", unsure: [.fruit, .vegetable], size: 0.07, weight: 0.1, color: .red),
        food("corn", "🌽", unsure: [.fruit, .vegetable], size: 0.2, weight: 0.3, color: .yellow),
        food("cucumber", "🥒", unsure: [.fruit, .vegetable], size: 0.2, weight: 0.3, color: .green),
        food("green pepper", "🫑", unsure: [.fruit, .vegetable], color: .green),
        food("chili", "🌶️", unsure: [.fruit, .vegetable], color: .red),
        food("eggplant", "🍆", unsure: [.fruit, .vegetable], size: 0.2, weight: 0.3, color: .purple),
        food("avocado", "🥑", unsure: [.fruit, .vegetable], size: 0.1, weight: 0.2),
        food("coconut", "🥥", unsure: [.fruit, .vegetable], size: 0.2, weight: 1.4),
    ]

    private static let otherFoods: [Item] = [
        food("cheese", "🧀", color: .yellow),
        food("bread", "🍞"),
        food("pizza", "🍕"),
        food("egg", "🥚"),
        food("cookie", "🍪"),
    ]

    private static let vehicles: [Item] = [
        thing("car", "🚗", [.vehicle, .hasWheels], size: 4.5, weight: 1500, speed: 180),
        thing("taxi", "🚕", [.vehicle, .hasWheels], size: 4.5, weight: 1500, speed: 180, color: .yellow),
        thing("bus", "🚌", [.vehicle, .hasWheels], size: 12, weight: 12000, speed: 100),
        thing("fire engine", "🚒", [.vehicle, .hasWheels], size: 10, weight: 15000, color: .red),
        thing("truck", "🚚", [.vehicle, .hasWheels], size: 7, weight: 8000),
        thing("tractor", "🚜", [.vehicle, .hasWheels], size: 4, weight: 5000, speed: 40),
        thing("bicycle", "🚲", [.vehicle, .hasWheels], size: 1.8, weight: 12, speed: 25),
        thing("motorbike", "🏍️", [.vehicle, .hasWheels], size: 2.1, weight: 200, speed: 200),
        thing("fast train", "🚄", [.vehicle, .hasWheels], size: 200, speed: 300),
        thing("plane", "✈️", [.vehicle, .canFly], unsure: [.hasWheels], size: 70, weight: 70000, speed: 900),
        thing("helicopter", "🚁", [.vehicle, .canFly], unsure: [.hasWheels], size: 15, weight: 3000, speed: 250),
        thing("ship", "🚢", [.vehicle], unsure: [.livesInWater], size: 300, weight: 1e8, speed: 40),
        thing("sailboat", "⛵", [.vehicle], unsure: [.livesInWater], size: 10),
        thing("rocket", "🚀", [.vehicle], unsure: [.canFly, .hasWheels, .space], size: 70, speed: 28000),
        thing("scooter", "🛴", [.hasWheels], unsure: [.vehicle], size: 1, weight: 5),
        thing("skateboard", "🛹", [.hasWheels], unsure: [.vehicle], size: 0.8, weight: 3),
        thing("shopping cart", "🛒", [.hasWheels], unsure: [.vehicle], size: 1),
    ]

    private static let sky: [Item] = [
        thing("sun", "☀️", [.space], unsure: [.canFly], size: 1.39e9, weight: 2e30, color: .yellow),
        thing("moon", "🌙", [.space], unsure: [.canFly], size: 3.47e6, weight: 7.3e22),
        thing("earth", "🌍", [.space], unsure: [.canFly], size: 1.27e7, weight: 6e24),
        thing("saturn", "🪐", [.space], unsure: [.canFly], size: 1.2e8, weight: 5.7e26),
        thing("star", "⭐", [.space], unsure: [.canFly]),
        thing("comet", "☄️", [.space], unsure: [.canFly]),
        thing("satellite", "🛰️", [.space], unsure: [.canFly]),
        thing("cloud", "☁️"),
        thing("rainbow", "🌈"),
    ]

    private static let music: [Item] = [
        thing("guitar", "🎸", [.instrument], size: 1, weight: 3),
        thing("piano", "🎹", [.instrument]),
        thing("drum", "🥁", [.instrument]),
        thing("trumpet", "🎺", [.instrument], size: 0.5, weight: 1.1),
        thing("violin", "🎻", [.instrument], size: 0.6, weight: 0.45),
        thing("saxophone", "🎷", [.instrument], size: 0.7, weight: 2.5),
        thing("banjo", "🪕", [.instrument]),
        thing("accordion", "🪗", [.instrument]),
        thing("microphone", "🎤", size: 0.2, weight: 0.3),
        thing("headphones", "🎧", size: 0.2, weight: 0.25),
        thing("radio", "📻", size: 0.3, weight: 2),
    ]

    private static let tools: [Item] = [
        thing("hammer", "🔨", [.tool], size: 0.3, weight: 0.6),
        thing("wrench", "🔧", [.tool], size: 0.2, weight: 0.3),
        thing("screwdriver", "🪛", [.tool], size: 0.2, weight: 0.15),
        thing("saw", "🪚", [.tool], size: 0.6, weight: 0.6),
        thing("axe", "🪓", [.tool], size: 0.7, weight: 1.5),
        thing("scissors", "✂️", unsure: [.tool], size: 0.2),
    ]

    private static let balls: [Item] = [
        thing("soccer ball", "⚽", [.ball], size: 0.22, weight: 0.43),
        thing("basketball", "🏀", [.ball], size: 0.24, weight: 0.62),
        thing("football", "🏈", [.ball], size: 0.28, weight: 0.42),
        thing("baseball", "⚾", [.ball], size: 0.074, weight: 0.145),
        thing("tennis ball", "🎾", [.ball], size: 0.067, weight: 0.058),
        thing("volleyball", "🏐", [.ball], size: 0.21, weight: 0.27),
        thing("pool ball", "🎱", [.ball], size: 0.057, weight: 0.17),
    ]

    private static let clothes: [Item] = [
        thing("t-shirt", "👕", [.clothing]),
        thing("jeans", "👖", [.clothing]),
        thing("dress", "👗", [.clothing]),
        thing("socks", "🧦", [.clothing]),
        thing("coat", "🧥", [.clothing]),
        thing("scarf", "🧣", [.clothing]),
        thing("gloves", "🧤", [.clothing]),
    ]

    private static let places: [Item] = [
        thing("house", "🏠", [.building], size: 10, weight: 1e5),
        thing("castle", "🏰", [.building]),
        thing("tower", "🗼", [.building], size: 333, weight: 4e6),
        thing("statue", "🗽", unsure: [.building], size: 93, weight: 2.25e5),
        thing("mountain", "🏔️", size: 4000),
    ]

    private static let objects: [Item] = [
        thing("umbrella", "☂️"),
        thing("light bulb", "💡", size: 0.1, weight: 0.05),
        thing("alarm clock", "⏰"),
        thing("book", "📕"),
        thing("pencil", "✏️", unsure: [.tool], size: 0.18, weight: 0.006),
        thing("key", "🔑", unsure: [.tool], size: 0.06, weight: 0.01),
    ]
}
