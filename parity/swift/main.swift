// Prints what the iOS app's own rules and generators produce, for the Android tests to match.
// Built and run by parity/generate.sh; see docs/PARITY.md.
import Foundation

// MARK: - Fingerprints

/// Everything a puzzle holds, whatever its fields are called: its numbers, and its words (enum cases,
/// strings, booleans). Android walks its own classes the same way (ParityTest.kt).
struct Fingerprint {
    var numbers: [Double] = []
    var words: [String] = []

    init(_ value: Any) { walk(value) }

    private mutating func walk(_ value: Any) {
        switch value {
        case let v as Bool: words.append(v ? "true" : "false")
        case let v as Int: numbers.append(Double(v))
        case let v as UInt64: words.append(String(v, radix: 16))
        case let v as Double: numbers.append(v)
        case let v as CGFloat: numbers.append(Double(v))
        case let v as String: words.append(Self.word(v))
        case let v as Character: words.append(Self.word(String(v)))
        default:
            let mirror = Mirror(reflecting: value)
            if mirror.displayStyle == .enum {
                if let payload = mirror.children.first {
                    words.append(Self.word(payload.label ?? ""))
                    walk(payload.value)
                } else {
                    words.append(Self.word(String(describing: value)))
                }
                return
            }
            for child in mirror.children { walk(child.value) }
        }
    }

    /// `.leadIn`, `LEAD_IN` and `LeadIn` are the same word.
    static func word(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "_", with: "")
    }

    /// FNV-1a over the sorted words, so the order fields are declared in doesn't matter.
    var wordHash: UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in words.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }.joined(separator: "|").utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    var line: String {
        // Sorted, so a Set's order doesn't show, and rounded, so another machine's sin() doesn't either.
        let sorted = numbers.sorted()
        let sum = sorted.reduce(0, +)
        let squares = sorted.reduce(0) { $0 + $1 * $1 }
        return "\(numbers.count) \(String(format: "%.8g %.8g", sum, squares)) \(words.count) \(String(wordHash, radix: 16))"
    }
}

// MARK: - Generators

typealias Generate = (Double, inout SeededRNG) -> Any

/// Every game's generator, as its view calls it. `.plain` is the same game with bonuses off (Lives and
/// the dailies), for the games whose layout changes with them.
let generators: [(String, Generate)] = [
    ("cubeCount", { CubeCountGenerator.generate(difficulty: $0, rng: &$1) }),
    ("memorySequence", { MemorySequenceGenerator.generate(difficulty: $0, rng: &$1) }),
    ("gridMath", { GridMathGenerator.generate(difficulty: $0, rng: &$1) }),
    ("pictureSelect", { PictureSelectGenerator.make(difficulty: $0, rng: &$1) }),
    ("stacker", { StackerGenerator.make(difficulty: $0, rng: &$1) }),
    ("tetrisPlacement", { TetrisPlacementGenerator.make(difficulty: $0, rng: &$1) }),
    ("jumper", { JumperGenerator.generate(difficulty: $0, rng: &$1) }),
    ("targetPractice", { TargetPracticeGenerator.generate(difficulty: $0, rng: &$1) }),
    ("targetPractice.plain", { TargetPracticeGenerator.generate(difficulty: $0, rng: &$1, bonuses: false) }),
    ("spotDifference", { SpotDifferenceGenerator.make(difficulty: $0, rng: &$1) }),
    ("spaceshipDefense", { SpaceshipDefenseGenerator.make(difficulty: $0, rng: &$1) }),
    ("spaceshipDefense.plain", { SpaceshipDefenseGenerator.make(difficulty: $0, rng: &$1, bonuses: false) }),
    ("iceColdBeer", { IceColdBeerGenerator.make(difficulty: $0, rng: &$1) }),
    ("iceColdBeer.plain", { IceColdBeerGenerator.make(difficulty: $0, rng: &$1, withBonus: false) }),
    ("roadCrossing", { RoadCrossingGenerator.generate(difficulty: $0, rng: &$1) }),
    ("roadCrossing.plain", { RoadCrossingGenerator.generate(difficulty: $0, rng: &$1, bonuses: false) }),
    ("numberOrder", { NumberOrderGenerator.make(difficulty: $0, rng: &$1) }),
    ("baseball", { BaseballGenerator.make(difficulty: $0, rng: &$1) }),
    ("islandGolf", { IslandGolfGenerator.make(difficulty: $0, rng: &$1) }),
    ("sandwich", { SandwichGenerator.make(difficulty: $0, rng: &$1) }),
    ("pathfinder", { PathfinderGenerator.make(difficulty: $0, rng: &$1) }),
    ("piano", { PianoGenerator.make(difficulty: $0, rng: &$1) }),
    ("flashCount", { FlashCountGenerator.generate(difficulty: $0, rng: &$1) }),
    ("gridMemory", { GridMemoryGenerator.make(difficulty: $0, rng: &$1) }),
    ("ski", { SkiGenerator.generate(difficulty: $0, rng: &$1) }),
    ("ski.plain", { SkiGenerator.generate(difficulty: $0, bonuses: false, rng: &$1) }),
    ("bricks", { BricksGenerator.generate(difficulty: $0, rng: &$1) }),
    ("bricks.plain", { BricksGenerator.generate(difficulty: $0, rng: &$1, bonuses: false) }),
    ("unscramble", { UnscrambleGenerator.make(difficulty: $0, rng: &$1) }),
    ("flutter", { FlutterGenerator.generate(difficulty: $0, rng: &$1) }),
    ("flutter.plain", { FlutterGenerator.generate(difficulty: $0, rng: &$1, bonuses: false) }),
    ("echo", { EchoGenerator.make(difficulty: $0, rng: &$1) }),
    ("beatTap", { BeatTapGenerator.make(difficulty: $0, rng: &$1) }),
    ("ledges", { LedgesGenerator.make(difficulty: $0, rng: &$1) }),
    ("deer", { DeerGenerator.make(difficulty: $0, rng: &$1) }),
    ("innerClock", { InnerClockGenerator.make(difficulty: $0, rng: &$1) }),
    ("flurry", { FlurryGenerator.generate(difficulty: $0, rng: &$1) }),
    ("keepCount", { KeepCountGenerator.make(difficulty: $0, rng: &$1) }),
]

// `parity-dump puzzle <game> <tier> <seed>` prints one puzzle in full, to track down a mismatch.
let arguments = CommandLine.arguments
if arguments.count == 5, arguments[1] == "puzzle", let make = generators.first(where: { $0.0 == arguments[2] })?.1,
   let tier = Int(arguments[3]).flatMap(Tier.init(rawValue:)), let seed = UInt64(arguments[4]) {
    var rng = SeededRNG(seed: seed)
    dump(make(tier.difficulty, &rng))
    exit(0)
}

let covered = Set(generators.map { $0.0.split(separator: ".")[0] }.map(String.init))
let missing = MiniGameID.allCases.map(\.rawValue).filter { !covered.contains($0) }
guard missing.isEmpty else {
    FileHandle.standardError.write(Data("parity/swift/main.swift has no generator for: \(missing)\n".utf8))
    exit(1)
}

print("# What the iOS app's rules and generators produce. Generated by parity/generate.sh; don't edit.")

// MARK: - Rules

for game in MiniGameRegistry.all {
    print("game \(game.id.rawValue) | \(game.title) | \(game.reward) | \(game.hidesClock) | \(game.id.challengeGroup.map { "\($0)" } ?? "none")")
}
for number in 1...RunLevel.top {
    let level = RunLevel(number)
    print("level \(number) \(level.tier.difficulty) \(level.speed) \(level.rewardScale) \(level.failurePenalty) \(level.reward(11))")
}
for mode in RunMode.all {
    let r = mode.rules
    let starts = (0...70).map { "\(Tier.forScore($0 + Tier.thresholds[mode.difficulty.startTier]!).rawValue)" }.joined()
    print("mode \(mode.key) | \(mode.title) | \(r.bonuses) \(r.hardcore) \(r.expert) \(r.scored) \(r.untimedStudy) | \(starts)")
}
let config = RunConfig()
print("config \(config.startingTime) \(config.maxBank) \(config.interstitialDuration) \(config.readyDuration) \(config.tierUpDuration) \(config.streakBonusEvery) \(config.streakBonusSeconds) \(config.startingLives) \(config.lifeBackEvery)")
for kind in DailyKind.allCases {
    let r = kind.rules
    let levels = (0...60).map { "\(kind.level(score: $0).number)" }.joined(separator: ",")
    print("daily \(kind.rawValue) | \(kind.title) | \(kind.shortTitle) | \(kind.lives) \(kind.isOneLife) | \(r.bonuses) \(r.hardcore) \(r.expert) \(r.untimedStudy) | \(levels)")
    for day in [DailyDay(year: 2026, month: 12, day: 7), DailyDay(year: 2027, month: 2, day: 28)] {
        let challenge = DailyChallenge(kind: kind, day: day)
        print("dailyGames \(kind.rawValue) \(day.key) | \(challenge.title) | \(String(challenge.seed, radix: 16)) | \(challenge.games(40).map(\.rawValue).joined(separator: ","))")
    }
}

// MARK: - Whole runs

/// Plays a run with a scripted player (wins, losses, thinking time and mid-game bonuses all from one
/// RNG) and prints how it went.
func scriptedRun(_ name: String, _ config: RunConfig, seed: UInt64, winChance: Double) {
    let session = RunSession(config: config, seed: seed)
    var player = SeededRNG(seed: seed ^ 0xA5A5)
    var trace: [String] = []
    while session.phase != .over, trace.count < 80 {
        session.advance(by: session.config.readyDuration + 0.01)
        let round = session.round
        session.advance(by: 1 + 9 * player.unit())
        if player.chance(0.2) { session.bonus(round: round, seconds: 2) }
        if player.chance(0.1) { session.penalize(round: round, seconds: 3) }
        session.finish(round: round, result: player.chance(winChance) ? .success : .failure)
        trace.append("\(session.current.id.rawValue):\(session.score):\(session.level.number):\(String(format: "%.3f", session.timeRemaining)):\(session.lives):\(session.isSuddenDeath ? 1 : 0)")
        if session.phase == .over { break }
        session.advance(by: session.config.interstitialDuration + 0.01)
        if case .tierUp = session.phase { session.advance(by: session.config.tierUpDuration + 0.01) }
    }
    print("run \(name) \(seed) \(winChance) | \(trace.joined(separator: " "))")
}
for (seed, chance) in [(1, 0.8), (2, 0.95), (3, 0.6)] as [(UInt64, Double)] {
    for mode in RunMode.all {
        scriptedRun(mode.key, RunConfig(mode: mode, recordsStats: false), seed: seed, winChance: chance)
    }
    for kind in DailyKind.allCases {
        var config = RunConfig(recordsStats: false)
        config.play(DailyChallenge(kind: kind, day: DailyDay(year: 2026, month: 12, day: 7)))
        scriptedRun("daily.\(kind.rawValue)", config, seed: seed, winChance: chance)
    }
    var high = RunConfig.highScore(.stacker)
    high.recordsStats = false
    scriptedRun("highScore.stacker", high, seed: seed, winChance: chance)
}

// MARK: - The RNG and the puzzles

var rng = SeededRNG(seed: 42)
print("rng \((0..<4).map { _ in String(rng.next(), radix: 16) }.joined(separator: " "))"
    + " | \((0..<8).map { _ in "\(Int.random(in: -3...17, using: &rng))" }.joined(separator: " "))"
    + " | \((0..<8).map { _ in "\((0..<13).randomElement(using: &rng)!)" }.joined(separator: " "))"
    + " | \((0..<20).shuffled(using: &rng).map(String.init).joined(separator: " "))")

// puzzle <game> <tier> <seed> <the RNG's next value afterwards> <numbers> <sum> <sum of squares> <words> <hash>
for (name, make) in generators {
    for tier in Tier.allCases {
        for seed in [1, 2, 3, 0xDEAD_BEEF_CAFE] as [UInt64] {
            var rng = SeededRNG(seed: seed)
            let puzzle = make(tier.difficulty, &rng)
            print("puzzle \(name) \(tier.rawValue) \(seed) \(String(rng.next(), radix: 16)) \(Fingerprint(puzzle).line)")
        }
    }
}
