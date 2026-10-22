package com.mgibson.loopinggame.games.unscramble

/**
 * The words Unscramble can ask for: common, family-friendly English, 4 to 7 letters, lowercase a–z.
 *
 * Curated to leave out words with a common anagram (stop/pots, heart/earth, lemon/melon, steam/teams),
 * so each scramble has one answer. Any anagram that is in this list is accepted too, just in case.
 * Each length has a `CORE` band (words every child knows) and an `EXTRA` band (still everyday, a bit
 * less common); the tier table picks the length and which bands to draw from.
 */
object UnscrambleWords {
    enum class Band { CORE, EXTRA }

    val lengths = 4..7

    /** The words of one length and band. */
    fun words(length: Int, band: Band): List<String> {
        val text = when (length to band) {
            4 to Band.CORE -> CORE4
            4 to Band.EXTRA -> EXTRA4
            5 to Band.CORE -> CORE5
            5 to Band.EXTRA -> EXTRA5
            6 to Band.CORE -> CORE6
            6 to Band.EXTRA -> EXTRA6
            7 to Band.CORE -> CORE7
            7 to Band.EXTRA -> EXTRA7
            else -> return emptyList()
        }
        return text.split(Regex("\\s+")).filter { it.isNotEmpty() }
    }

    /** Every word, all lengths and bands. */
    val all: List<String> by lazy { lengths.flatMap { words(it, Band.CORE) + words(it, Band.EXTRA) } }

    /** Every listed word made of exactly the letters of `word`, including `word` itself. */
    fun anagrams(word: String): Set<String> = (anagramIndex[signature(word)] ?: emptySet()) + word

    /** The word's letters in sorted order: two words are anagrams when their signatures match. */
    fun signature(word: String): String = String(word.toCharArray().sortedArray())

    private val anagramIndex: Map<String, Set<String>> by lazy { all.groupBy { signature(it) }.mapValues { it.value.toSet() } }

    // Lists

    private val CORE4 = """
    baby back ball band bank bath bell bike bird boat bone book boot cake camp card cave city clap
    coat cook corn cube dark desk dish doll duck farm fish flag food fork frog gift girl goal gold
    hand hill home hook horn jump kick king kite lock milk park pink pond rain road roof sand sock
    swim tent toad tree wind yard zero bulb crab flip menu quiz yoga wave wing worm sofa taxi film
    hair harp mask mint neck oven path pump seed silk soap tube wall yell zoom jazz
    """

    private val EXTRA4 = """
    belt blob bump calf chop claw club comb crib crow cuff curl dove drip drum dusk fang fern foam
    fuzz gown hawk herb hive hoof hump husk jail kiwi lawn lens limb mild mitt moth mule myth navy
    noun numb oval pony puck rake shed sled soda spud tack tidy tofu tusk twig undo volt whip wick
    wink yolk zinc
    """

    private val CORE5 = """
    apple beach brick candy chair chalk clown crown dance drink eagle fairy flute fruit ghost glass
    globe grass happy house jelly juice knife laugh light lucky magic money mouse music paint panda
    party pizza plant pouch puppy queen quick radio river robot round salad scarf shark sheep shirt
    storm sugar sunny teeth tiger tooth train truck uncle video water whale wheel world zebra cabin
    bunny camel daisy
    """

    private val EXTRA5 = """
    badge blank blaze bloom blush boxer bunch cargo chess chick cliff coach cocoa comet couch crumb
    dough eight fancy fence flock fudge gecko giant gravy guide hatch honey husky igloo jolly kayak
    koala lunch medal moose mouth otter piano pilot plump polka quack quilt raven robin rocky scout
    skunk sound squid stamp teddy thumb tulip vowel windy witch yacht yummy
    """

    private val CORE6 = """
    animal banana basket bottle bridge bubble button camera candle carrot cheese cherry circle
    cookie dinner doctor dragon family farmer flower guitar hammer helmet island jacket jungle
    kitten ladder lizard mirror monkey number orange pencil pepper person pickle planet pillow
    pirate potato pretty puzzle rabbit rocket school shadow spring summer ticket tomato turkey
    turtle wallet window winter yellow zipper muffin donkey bucket
    """

    private val EXTRA6 = """
    anchor beetle bonnet branch breeze bronze burger cactus canyon carpet cereal cobweb copper
    cotton coyote crayon dollar falcon fossil fridge goblin gravel hiccup hockey honest jigsaw
    kettle magnet meadow mitten nickel noodle oyster paddle peanut pebble pigeon plenty puddle
    quartz rhythm saddle salmon sketch sleepy sponge squash sunset temple thirst tickle toffee
    tunnel unlock velvet violin walrus wizard teapot walnut waffle
    """

    private val CORE7 = """
    balloon biscuit blanket brother cabbage capital chicken compass cupcake curtain diamond dolphin
    example factory fishing freedom giraffe holiday ladybug lettuce library machine morning mustard
    octopus pancake panther penguin picture popcorn pyramid rainbow science seaweed snowman soldier
    sunrise thunder tractor trumpet unicorn vampire volcano weather popular package pumpkin
    """

    private val EXTRA7 = """
    acrobat bandage blossom brownie buffalo cartoon catfish ceiling chapter chimney cockpit costume
    cottage cricket crystal dentist dessert feather fireman fortune gazelle goggles harmony harvest
    hamster iceberg jogging justice lantern leopard luggage magnify mailbox mermaid minivan mixture
    necktie nostril oatmeal ostrich pajamas peacock pelican pilgrim plumber pretzel pudding raccoon
    reptile sailing scooter shampoo sparrow spinach sweater tornado trolley vanilla village wetsuit
    whistle
    """
}
