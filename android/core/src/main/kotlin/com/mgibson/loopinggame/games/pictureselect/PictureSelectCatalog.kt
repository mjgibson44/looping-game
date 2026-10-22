package com.mgibson.loopinggame.games.pictureselect

import com.mgibson.loopinggame.games.pictureselect.PictureSelectColor.*
import com.mgibson.loopinggame.games.pictureselect.PictureSelectTag.*

enum class PictureSelectTag {
    // Kinds
    ANIMAL, INSECT, BIRD, FISH, MAMMAL, REPTILE,
    PLANT, FRUIT, VEGETABLE, FOOD,
    VEHICLE, SPACE, TOOL, INSTRUMENT, BALL, CLOTHING, BUILDING,
    // Properties
    ALIVE, CAN_FLY, LIVES_IN_WATER, HAS_WHEELS,
}

enum class PictureSelectColor { RED, YELLOW, GREEN, ORANGE, PURPLE, BROWN, BLUE }

/**
 * One picture the game can show. Every attribute is curated to be uncontroversial:
 * - A tag in `unsure` is debatable for this item (is a tomato a fruit? can a chicken fly?), so rules
 *   about that tag never use the item, as a match or as a distractor.
 * - A null number or colour means "debatable or varies too much", and order/colour rules skip the item.
 *
 * The picture is the item's emoji, as on iOS.
 */
data class PictureSelectItem(
    val name: String,
    val emoji: String,
    val tags: Set<PictureSelectTag>,
    val unsure: Set<PictureSelectTag>,
    val legs: Int?,
    /** Typical overall size (largest dimension) in metres. */
    val size: Double?,
    /** Typical weight in kilograms. */
    val weight: Double?,
    /** Typical top speed in km/h. */
    val speed: Double?,
    val color: PictureSelectColor?,
) {
    /** null when the tag is debatable for this item. */
    fun has(tag: PictureSelectTag): Boolean? = if (tag in unsure) null else tag in tags

    /** Swift's `item.is(tag)`: the tag clearly applies. */
    fun isA(tag: PictureSelectTag): Boolean = has(tag) == true
}

object PictureSelectCatalog {
    // Builders

    private fun animal(
        name: String, emoji: String, extra: Set<PictureSelectTag> = emptySet(), unsure: Set<PictureSelectTag> = emptySet(),
        legs: Int?, size: Double? = null, weight: Double? = null, speed: Double? = null, color: PictureSelectColor? = null,
    ) = PictureSelectItem(name, emoji, extra + setOf(ANIMAL, ALIVE), unsure, legs, size, weight, speed, color)

    private fun plant(name: String, emoji: String, size: Double? = null, color: PictureSelectColor? = null) =
        PictureSelectItem(name, emoji, setOf(PLANT, ALIVE), emptySet(), null, size, null, null, color)

    /** Foods are never used for "alive" or "plant" rules: whether an apple is alive or a plant is debatable. */
    private fun food(
        name: String, emoji: String, extra: Set<PictureSelectTag> = emptySet(), unsure: Set<PictureSelectTag> = emptySet(),
        size: Double? = null, weight: Double? = null, color: PictureSelectColor? = null,
    ) = PictureSelectItem(name, emoji, extra + FOOD, unsure + setOf(ALIVE, PLANT), null, size, weight, null, color)

    /** Non-living things. */
    private fun thing(
        name: String, emoji: String, tags: Set<PictureSelectTag> = emptySet(), unsure: Set<PictureSelectTag> = emptySet(),
        size: Double? = null, weight: Double? = null, speed: Double? = null, color: PictureSelectColor? = null,
    ) = PictureSelectItem(name, emoji, tags, unsure, null, size, weight, speed, color)

    // Items

    private val minibeasts: List<PictureSelectItem> = listOf(
        animal("ant", "🐜", setOf(INSECT), unsure = setOf(CAN_FLY), legs = 6, size = 0.005, weight = 3e-6, speed = 0.3),
        animal("bee", "🐝", setOf(INSECT, CAN_FLY), legs = 6, size = 0.015, weight = 1e-4, speed = 25.0),
        animal("butterfly", "🦋", setOf(INSECT, CAN_FLY), legs = 6, size = 0.06, weight = 5e-4),
        animal("ladybug", "🐞", setOf(INSECT, CAN_FLY), legs = 6, size = 0.008, weight = 2e-5, color = RED),
        animal("beetle", "🪲", setOf(INSECT), unsure = setOf(CAN_FLY), legs = 6),
        animal("fly", "🪰", setOf(INSECT, CAN_FLY), legs = 6, size = 0.007, weight = 1e-5, speed = 7.0),
        animal("mosquito", "🦟", setOf(INSECT, CAN_FLY), legs = 6, size = 0.005, weight = 2.5e-6, speed = 2.0),
        animal("cricket", "🦗", setOf(INSECT), unsure = setOf(CAN_FLY), legs = 6),
        animal("spider", "🕷️", legs = 8),
        animal("scorpion", "🦂", legs = 8),
        animal("snail", "🐌", unsure = setOf(LIVES_IN_WATER), legs = 0, size = 0.03, weight = 0.01, speed = 0.05),
        animal("worm", "🪱", legs = 0, size = 0.15),
    )

    private val mammals: List<PictureSelectItem> = listOf(
        animal("mouse", "🐁", setOf(MAMMAL), legs = 4, size = 0.08, weight = 0.02, speed = 13.0),
        animal("hedgehog", "🦔", setOf(MAMMAL), legs = 4, size = 0.2, weight = 0.8),
        animal("squirrel", "🐿️", setOf(MAMMAL), legs = 4, weight = 0.5),
        animal("rabbit", "🐇", setOf(MAMMAL), legs = 4, size = 0.4, weight = 2.0),
        animal("cat", "🐈", setOf(MAMMAL), legs = 4, size = 0.5, weight = 4.0, speed = 48.0),
        animal("dog", "🐕", setOf(MAMMAL), legs = 4),
        animal("pig", "🐖", setOf(MAMMAL), legs = 4, size = 1.5, weight = 100.0, speed = 17.0),
        animal("sheep", "🐑", setOf(MAMMAL), legs = 4, size = 1.3, weight = 70.0),
        animal("goat", "🐐", setOf(MAMMAL), legs = 4, size = 1.3, weight = 60.0),
        animal("horse", "🐎", setOf(MAMMAL), legs = 4, size = 2.4, weight = 500.0, speed = 70.0),
        animal("cow", "🐄", setOf(MAMMAL), legs = 4, size = 2.4, weight = 700.0),
        animal("lion", "🦁", setOf(MAMMAL), legs = 4, size = 2.5, weight = 190.0, speed = 80.0),
        animal("tiger", "🐅", setOf(MAMMAL), legs = 4, size = 2.8, weight = 220.0),
        animal("zebra", "🦓", setOf(MAMMAL), legs = 4, size = 2.4, weight = 350.0),
        animal("giraffe", "🦒", setOf(MAMMAL), legs = 4, size = 5.0, weight = 1200.0),
        animal("elephant", "🐘", setOf(MAMMAL), legs = 4, size = 6.0, weight = 5000.0),
        animal("hippo", "🦛", setOf(MAMMAL), unsure = setOf(LIVES_IN_WATER), legs = 4, size = 4.0, weight = 1500.0),
        animal("rhino", "🦏", setOf(MAMMAL), legs = 4, size = 3.5, weight = 2300.0),
        animal("camel", "🐫", setOf(MAMMAL), legs = 4, size = 3.0, weight = 500.0),
        animal("bear", "🐻", setOf(MAMMAL), legs = 4, size = 2.0),
        animal("kangaroo", "🦘", setOf(MAMMAL), legs = 2, size = 1.5, weight = 60.0),
        animal("gorilla", "🦍", setOf(MAMMAL), legs = null, size = 1.7, weight = 160.0),
        animal("monkey", "🐒", setOf(MAMMAL), legs = null),
        animal("sloth", "🦥", setOf(MAMMAL), legs = 4, size = 0.6, weight = 5.0, speed = 0.27),
        animal("bat", "🦇", setOf(MAMMAL, CAN_FLY), legs = null),
        animal("otter", "🦦", setOf(MAMMAL), unsure = setOf(LIVES_IN_WATER), legs = 4),
        animal("beaver", "🦫", setOf(MAMMAL), unsure = setOf(LIVES_IN_WATER), legs = 4),
        animal("seal", "🦭", setOf(MAMMAL), unsure = setOf(LIVES_IN_WATER), legs = null),
        animal("whale", "🐋", setOf(MAMMAL, LIVES_IN_WATER), legs = 0, size = 15.0, weight = 30000.0),
        animal("dolphin", "🐬", setOf(MAMMAL, LIVES_IN_WATER), legs = 0, size = 2.5, weight = 200.0),
    )

    private val birds: List<PictureSelectItem> = listOf(
        animal("eagle", "🦅", setOf(BIRD, CAN_FLY), legs = 2, weight = 5.0),
        animal("owl", "🦉", setOf(BIRD, CAN_FLY), legs = 2, size = 0.4, weight = 1.5),
        animal("parrot", "🦜", setOf(BIRD, CAN_FLY), legs = 2),
        animal("duck", "🦆", setOf(BIRD, CAN_FLY), unsure = setOf(LIVES_IN_WATER), legs = 2, size = 0.5, weight = 1.2),
        animal("swan", "🦢", setOf(BIRD, CAN_FLY), unsure = setOf(LIVES_IN_WATER), legs = 2, size = 1.4, weight = 10.0),
        animal("flamingo", "🦩", setOf(BIRD, CAN_FLY), unsure = setOf(LIVES_IN_WATER), legs = 2, size = 1.2, weight = 3.0),
        animal("dove", "🕊️", setOf(BIRD, CAN_FLY), legs = 2, size = 0.3, weight = 0.3),
        animal("chicken", "🐔", setOf(BIRD), unsure = setOf(CAN_FLY), legs = 2, size = 0.4, weight = 2.5, speed = 14.0),
        animal("penguin", "🐧", setOf(BIRD), unsure = setOf(LIVES_IN_WATER), legs = 2),
        animal("peacock", "🦚", setOf(BIRD), unsure = setOf(CAN_FLY), legs = 2),
    )

    private val waterAnimals: List<PictureSelectItem> = listOf(
        animal("fish", "🐟", setOf(FISH, LIVES_IN_WATER), legs = 0),
        animal("tropical fish", "🐠", setOf(FISH, LIVES_IN_WATER), legs = 0),
        animal("blowfish", "🐡", setOf(FISH, LIVES_IN_WATER), legs = 0),
        animal("shark", "🦈", setOf(FISH, LIVES_IN_WATER), legs = 0),
        animal("octopus", "🐙", setOf(LIVES_IN_WATER), legs = null),
        animal("squid", "🦑", setOf(LIVES_IN_WATER), legs = null),
        animal("jellyfish", "🪼", setOf(LIVES_IN_WATER), legs = null),
        animal("shrimp", "🦐", setOf(LIVES_IN_WATER), legs = null),
        animal("crab", "🦀", unsure = setOf(LIVES_IN_WATER), legs = null, color = RED),
    )

    private val reptiles: List<PictureSelectItem> = listOf(
        animal("snake", "🐍", setOf(REPTILE), legs = 0),
        animal("turtle", "🐢", setOf(REPTILE), unsure = setOf(LIVES_IN_WATER), legs = 4),
        animal("crocodile", "🐊", setOf(REPTILE), unsure = setOf(LIVES_IN_WATER), legs = 4, size = 4.5),
        animal("lizard", "🦎", setOf(REPTILE), legs = 4),
        animal("frog", "🐸", unsure = setOf(LIVES_IN_WATER), legs = 4, size = 0.08, color = GREEN),
    )

    private val plants: List<PictureSelectItem> = listOf(
        plant("tree", "🌳", size = 15.0, color = GREEN),
        plant("pine tree", "🌲", size = 20.0, color = GREEN),
        plant("palm tree", "🌴", size = 15.0),
        plant("cactus", "🌵", color = GREEN),
        plant("sunflower", "🌻", size = 2.0, color = YELLOW),
        plant("tulip", "🌷", size = 0.4),
        plant("rose", "🌹", color = RED),
        plant("herb", "🌿", color = GREEN),
        plant("seedling", "🌱", size = 0.05, color = GREEN),
    )

    private val fruits: List<PictureSelectItem> = listOf(
        food("apple", "🍎", setOf(FRUIT), size = 0.08, weight = 0.2, color = RED),
        food("green apple", "🍏", setOf(FRUIT), size = 0.08, weight = 0.2, color = GREEN),
        food("banana", "🍌", setOf(FRUIT), size = 0.2, weight = 0.12, color = YELLOW),
        food("lemon", "🍋", setOf(FRUIT), size = 0.08, weight = 0.1, color = YELLOW),
        food("strawberry", "🍓", setOf(FRUIT), size = 0.03, weight = 0.015, color = RED),
        food("cherries", "🍒", setOf(FRUIT), color = RED),
        food("grapes", "🍇", setOf(FRUIT), color = PURPLE),
        food("orange", "🍊", setOf(FRUIT), size = 0.07, weight = 0.15, color = ORANGE),
        food("watermelon", "🍉", setOf(FRUIT), size = 0.3, weight = 5.0),
        food("pineapple", "🍍", setOf(FRUIT), size = 0.3, weight = 1.5),
        food("peach", "🍑", setOf(FRUIT), size = 0.07, weight = 0.15),
        food("pear", "🍐", setOf(FRUIT), size = 0.1, weight = 0.18),
        food("mango", "🥭", setOf(FRUIT), size = 0.12, weight = 0.3),
        food("kiwi", "🥝", setOf(FRUIT), size = 0.06, weight = 0.08),
        food("blueberries", "🫐", setOf(FRUIT), color = BLUE),
    )

    private val vegetables: List<PictureSelectItem> = listOf(
        food("carrot", "🥕", setOf(VEGETABLE), size = 0.2, weight = 0.07, color = ORANGE),
        food("broccoli", "🥦", setOf(VEGETABLE), size = 0.15, weight = 0.3, color = GREEN),
        food("lettuce", "🥬", setOf(VEGETABLE), size = 0.25, weight = 0.5, color = GREEN),
        food("potato", "🥔", setOf(VEGETABLE), size = 0.1, weight = 0.2, color = BROWN),
        food("onion", "🧅", setOf(VEGETABLE), size = 0.08, weight = 0.15),
        food("garlic", "🧄", setOf(VEGETABLE), size = 0.05, weight = 0.05),
        // Fruit or vegetable? Debatable, so never used for either rule.
        food("tomato", "🍅", unsure = setOf(FRUIT, VEGETABLE), size = 0.07, weight = 0.1, color = RED),
        food("corn", "🌽", unsure = setOf(FRUIT, VEGETABLE), size = 0.2, weight = 0.3, color = YELLOW),
        food("cucumber", "🥒", unsure = setOf(FRUIT, VEGETABLE), size = 0.2, weight = 0.3, color = GREEN),
        food("green pepper", "🫑", unsure = setOf(FRUIT, VEGETABLE), color = GREEN),
        food("chili", "🌶️", unsure = setOf(FRUIT, VEGETABLE), color = RED),
        food("eggplant", "🍆", unsure = setOf(FRUIT, VEGETABLE), size = 0.2, weight = 0.3, color = PURPLE),
        food("avocado", "🥑", unsure = setOf(FRUIT, VEGETABLE), size = 0.1, weight = 0.2),
        food("coconut", "🥥", unsure = setOf(FRUIT, VEGETABLE), size = 0.2, weight = 1.4),
    )

    private val otherFoods: List<PictureSelectItem> = listOf(
        food("cheese", "🧀", color = YELLOW),
        food("bread", "🍞"),
        food("pizza", "🍕"),
        food("egg", "🥚"),
        food("cookie", "🍪"),
    )

    private val vehicles: List<PictureSelectItem> = listOf(
        thing("car", "🚗", setOf(VEHICLE, HAS_WHEELS), size = 4.5, weight = 1500.0, speed = 180.0),
        thing("taxi", "🚕", setOf(VEHICLE, HAS_WHEELS), size = 4.5, weight = 1500.0, speed = 180.0, color = YELLOW),
        thing("bus", "🚌", setOf(VEHICLE, HAS_WHEELS), size = 12.0, weight = 12000.0, speed = 100.0),
        thing("fire engine", "🚒", setOf(VEHICLE, HAS_WHEELS), size = 10.0, weight = 15000.0, color = RED),
        thing("truck", "🚚", setOf(VEHICLE, HAS_WHEELS), size = 7.0, weight = 8000.0),
        thing("tractor", "🚜", setOf(VEHICLE, HAS_WHEELS), size = 4.0, weight = 5000.0, speed = 40.0),
        thing("bicycle", "🚲", setOf(VEHICLE, HAS_WHEELS), size = 1.8, weight = 12.0, speed = 25.0),
        thing("motorbike", "🏍️", setOf(VEHICLE, HAS_WHEELS), size = 2.1, weight = 200.0, speed = 200.0),
        thing("fast train", "🚄", setOf(VEHICLE, HAS_WHEELS), size = 200.0, speed = 300.0),
        thing("plane", "✈️", setOf(VEHICLE, CAN_FLY), unsure = setOf(HAS_WHEELS), size = 70.0, weight = 70000.0, speed = 900.0),
        thing("helicopter", "🚁", setOf(VEHICLE, CAN_FLY), unsure = setOf(HAS_WHEELS), size = 15.0, weight = 3000.0, speed = 250.0),
        thing("ship", "🚢", setOf(VEHICLE), unsure = setOf(LIVES_IN_WATER), size = 300.0, weight = 1e8, speed = 40.0),
        thing("sailboat", "⛵", setOf(VEHICLE), unsure = setOf(LIVES_IN_WATER), size = 10.0),
        thing("rocket", "🚀", setOf(VEHICLE), unsure = setOf(CAN_FLY, HAS_WHEELS, SPACE), size = 70.0, speed = 28000.0),
        thing("scooter", "🛴", setOf(HAS_WHEELS), unsure = setOf(VEHICLE), size = 1.0, weight = 5.0),
        thing("skateboard", "🛹", setOf(HAS_WHEELS), unsure = setOf(VEHICLE), size = 0.8, weight = 3.0),
        thing("shopping cart", "🛒", setOf(HAS_WHEELS), unsure = setOf(VEHICLE), size = 1.0),
    )

    private val sky: List<PictureSelectItem> = listOf(
        thing("sun", "☀️", setOf(SPACE), unsure = setOf(CAN_FLY), size = 1.39e9, weight = 2e30, color = YELLOW),
        thing("moon", "🌙", setOf(SPACE), unsure = setOf(CAN_FLY), size = 3.47e6, weight = 7.3e22),
        thing("earth", "🌍", setOf(SPACE), unsure = setOf(CAN_FLY), size = 1.27e7, weight = 6e24),
        thing("saturn", "🪐", setOf(SPACE), unsure = setOf(CAN_FLY), size = 1.2e8, weight = 5.7e26),
        thing("star", "⭐", setOf(SPACE), unsure = setOf(CAN_FLY)),
        thing("comet", "☄️", setOf(SPACE), unsure = setOf(CAN_FLY)),
        thing("satellite", "🛰️", setOf(SPACE), unsure = setOf(CAN_FLY)),
        thing("cloud", "☁️"),
        thing("rainbow", "🌈"),
    )

    private val music: List<PictureSelectItem> = listOf(
        thing("guitar", "🎸", setOf(INSTRUMENT), size = 1.0, weight = 3.0),
        thing("piano", "🎹", setOf(INSTRUMENT)),
        thing("drum", "🥁", setOf(INSTRUMENT)),
        thing("trumpet", "🎺", setOf(INSTRUMENT), size = 0.5, weight = 1.1),
        thing("violin", "🎻", setOf(INSTRUMENT), size = 0.6, weight = 0.45),
        thing("saxophone", "🎷", setOf(INSTRUMENT), size = 0.7, weight = 2.5),
        thing("banjo", "🪕", setOf(INSTRUMENT)),
        thing("accordion", "🪗", setOf(INSTRUMENT)),
        thing("microphone", "🎤", size = 0.2, weight = 0.3),
        thing("headphones", "🎧", size = 0.2, weight = 0.25),
        thing("radio", "📻", size = 0.3, weight = 2.0),
    )

    private val tools: List<PictureSelectItem> = listOf(
        thing("hammer", "🔨", setOf(TOOL), size = 0.3, weight = 0.6),
        thing("wrench", "🔧", setOf(TOOL), size = 0.2, weight = 0.3),
        thing("screwdriver", "🪛", setOf(TOOL), size = 0.2, weight = 0.15),
        thing("saw", "🪚", setOf(TOOL), size = 0.6, weight = 0.6),
        thing("axe", "🪓", setOf(TOOL), size = 0.7, weight = 1.5),
        thing("scissors", "✂️", unsure = setOf(TOOL), size = 0.2),
    )

    private val balls: List<PictureSelectItem> = listOf(
        thing("soccer ball", "⚽", setOf(BALL), size = 0.22, weight = 0.43),
        thing("basketball", "🏀", setOf(BALL), size = 0.24, weight = 0.62),
        thing("football", "🏈", setOf(BALL), size = 0.28, weight = 0.42),
        thing("baseball", "⚾", setOf(BALL), size = 0.074, weight = 0.145),
        thing("tennis ball", "🎾", setOf(BALL), size = 0.067, weight = 0.058),
        thing("volleyball", "🏐", setOf(BALL), size = 0.21, weight = 0.27),
        thing("pool ball", "🎱", setOf(BALL), size = 0.057, weight = 0.17),
    )

    private val clothes: List<PictureSelectItem> = listOf(
        thing("t-shirt", "👕", setOf(CLOTHING)),
        thing("jeans", "👖", setOf(CLOTHING)),
        thing("dress", "👗", setOf(CLOTHING)),
        thing("socks", "🧦", setOf(CLOTHING)),
        thing("coat", "🧥", setOf(CLOTHING)),
        thing("scarf", "🧣", setOf(CLOTHING)),
        thing("gloves", "🧤", setOf(CLOTHING)),
    )

    private val places: List<PictureSelectItem> = listOf(
        thing("house", "🏠", setOf(BUILDING), size = 10.0, weight = 1e5),
        thing("castle", "🏰", setOf(BUILDING)),
        thing("tower", "🗼", setOf(BUILDING), size = 333.0, weight = 4e6),
        thing("statue", "🗽", unsure = setOf(BUILDING), size = 93.0, weight = 2.25e5),
        thing("mountain", "🏔️", size = 4000.0),
    )

    private val objects: List<PictureSelectItem> = listOf(
        thing("umbrella", "☂️"),
        thing("light bulb", "💡", size = 0.1, weight = 0.05),
        thing("alarm clock", "⏰"),
        thing("book", "📕"),
        thing("pencil", "✏️", unsure = setOf(TOOL), size = 0.18, weight = 0.006),
        thing("key", "🔑", unsure = setOf(TOOL), size = 0.06, weight = 0.01),
    )

    val all: List<PictureSelectItem> = minibeasts + mammals + birds + waterAnimals + reptiles + plants +
        fruits + vegetables + otherFoods + vehicles + sky + music + tools + balls + clothes + places + objects
}
