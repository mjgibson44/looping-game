import Foundation

/// The words Unscramble can ask for: common, family-friendly English, 4 to 7 letters, lowercase a–z.
///
/// Curated to leave out words with a common anagram (stop/pots, heart/earth, lemon/melon, steam/teams),
/// so each scramble has one answer. Any anagram that is in this list is accepted too, just in case.
/// Each length has a `core` band (words every child knows) and an `extra` band (still everyday, a bit
/// less common); the tier table picks the length and which bands to draw from.
enum UnscrambleWords {
    enum Band: Equatable { case core, extra }

    static let lengths = 4...7

    /// The words of one length and band.
    static func words(length: Int, band: Band) -> [String] {
        let text: String
        switch (length, band) {
        case (4, .core): text = core4
        case (4, .extra): text = extra4
        case (5, .core): text = core5
        case (5, .extra): text = extra5
        case (6, .core): text = core6
        case (6, .extra): text = extra6
        case (7, .core): text = core7
        case (7, .extra): text = extra7
        default: return []
        }
        return text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Every word, all lengths and bands.
    static let all: [String] = lengths.flatMap { words(length: $0, band: .core) + words(length: $0, band: .extra) }

    /// Every listed word made of exactly the letters of `word`, including `word` itself.
    static func anagrams(of word: String) -> Set<String> {
        (anagramIndex[signature(word)] ?? []).union([word])
    }

    /// The word's letters in sorted order: two words are anagrams when their signatures match.
    static func signature(_ word: String) -> String {
        String(word.sorted())
    }

    private static let anagramIndex: [String: Set<String>] =
        Dictionary(grouping: all) { String($0.sorted()) }.mapValues { Set($0) }

    // MARK: - Lists

    private static let core4 = """
    baby back ball band bank bath bell bike bird boat bone book boot cake camp card cave city clap
    coat cook corn cube dark desk dish doll duck farm fish flag food fork frog gift girl goal gold
    hand hill home hook horn jump kick king kite lock milk park pink pond rain road roof sand sock
    swim tent toad tree wind yard zero bulb crab flip menu quiz yoga wave wing worm sofa taxi film
    hair harp mask mint neck oven path pump seed silk soap tube wall yell zoom jazz
    """
    private static let extra4 = """
    belt blob bump calf chop claw club comb crib crow cuff curl dove drip drum dusk fang fern foam
    fuzz gown hawk herb hive hoof hump husk jail kiwi lawn lens limb mild mitt moth mule myth navy
    noun numb oval pony puck rake shed sled soda spud tack tidy tofu tusk twig undo volt whip wick
    wink yolk zinc
    """
    private static let core5 = """
    apple beach brick candy chair chalk clown crown dance drink eagle fairy flute fruit ghost glass
    globe grass happy house jelly juice knife laugh light lucky magic money mouse music paint panda
    party pizza plant pouch puppy queen quick radio river robot round salad scarf shark sheep shirt
    storm sugar sunny teeth tiger tooth train truck uncle video water whale wheel world zebra cabin
    bunny camel daisy
    """
    private static let extra5 = """
    badge blank blaze bloom blush boxer bunch cargo chess chick cliff coach cocoa comet couch crumb
    dough eight fancy fence flock fudge gecko giant gravy guide hatch honey husky igloo jolly kayak
    koala lunch medal moose mouth otter piano pilot plump polka quack quilt raven robin rocky scout
    skunk sound squid stamp teddy thumb tulip vowel windy witch yacht yummy
    """
    private static let core6 = """
    animal banana basket bottle bridge bubble button camera candle carrot cheese cherry circle
    cookie dinner doctor dragon family farmer flower guitar hammer helmet island jacket jungle
    kitten ladder lizard mirror monkey number orange pencil pepper person pickle planet pillow
    pirate potato pretty puzzle rabbit rocket school shadow spring summer ticket tomato turkey
    turtle wallet window winter yellow zipper muffin donkey bucket
    """
    private static let extra6 = """
    anchor beetle bonnet branch breeze bronze burger cactus canyon carpet cereal cobweb copper
    cotton coyote crayon dollar falcon fossil fridge goblin gravel hiccup hockey honest jigsaw
    kettle magnet meadow mitten nickel noodle oyster paddle peanut pebble pigeon plenty puddle
    quartz rhythm saddle salmon sketch sleepy sponge squash sunset temple thirst tickle toffee
    tunnel unlock velvet violin walrus wizard teapot walnut waffle
    """
    private static let core7 = """
    balloon biscuit blanket brother cabbage capital chicken compass cupcake curtain diamond dolphin
    example factory fishing freedom giraffe holiday ladybug lettuce library machine morning mustard
    octopus pancake panther penguin picture popcorn pyramid rainbow science seaweed snowman soldier
    sunrise thunder tractor trumpet unicorn vampire volcano weather popular package pumpkin
    """
    private static let extra7 = """
    acrobat bandage blossom brownie buffalo cartoon catfish ceiling chapter chimney cockpit costume
    cottage cricket crystal dentist dessert feather fireman fortune gazelle goggles harmony harvest
    hamster iceberg jogging justice lantern leopard luggage magnify mailbox mermaid minivan mixture
    necktie nostril oatmeal ostrich pajamas peacock pelican pilgrim plumber pretzel pudding raccoon
    reptile sailing scooter shampoo sparrow spinach sweater tornado trolley vanilla village wetsuit
    whistle
    """
}
