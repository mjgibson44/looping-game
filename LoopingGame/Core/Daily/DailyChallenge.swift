import Foundation

/// The four challenges set each day. Each climbs through the tiers the way the solo run of its
/// difficulty does.
enum DailyKind: String, CaseIterable, Identifiable, Codable {
    /// A Lives run with 5 lives from tier 1, on every game.
    case classic
    /// A Lives run with 3 lives from tier 4 with Lives Expert's rules, on every game.
    case expert
    /// Puzzle Precision: only the puzzle games, from tier 1, with one life. (Its raw value is from
    /// when it was Puzzle Marathon; saved scores and the Game Center board are keyed by it.)
    case precision = "marathon"
    /// Brain-Thumb-Connection: only the skill games, from tier 1, with one life. (Raw value from when it was
    /// Gauntlet.)
    case btc = "gauntlet"

    var id: String { rawValue }

    /// The solo difficulty it plays like.
    var difficulty: RunDifficulty {
        switch self {
        case .classic, .precision, .btc: .classic
        case .expert: .expert
        }
    }

    /// "Classic", "Expert", "Puzzle Precision", "Brain-Thumb-Connection".
    var title: String {
        switch self {
        case .classic, .expert: difficulty.title
        case .precision: "Puzzle Precision"
        case .btc: "Brain-Thumb-Connection"
        }
    }

    /// For the home screen's small cards: "Precision", and "BTC" for Brain-Thumb-Connection.
    var shortTitle: String {
        switch self {
        case .classic, .expert: title
        case .precision: "Precision"
        case .btc: "BTC"
        }
    }

    var symbol: String {
        switch self {
        case .classic: "calendar"
        case .expert: "bolt.fill"
        case .precision: "puzzlepiece.fill"
        case .btc: "hare.fill"
        }
    }

    /// The games it draws from.
    var games: [MiniGameID] {
        switch self {
        case .classic, .expert: MiniGameID.allCases
        case .precision: MiniGameID.allCases.filter { $0.challengeGroup == .puzzle }
        case .btc: MiniGameID.allCases.filter { $0.challengeGroup == .skill }
        }
    }

    /// Puzzle Precision and Brain-Thumb-Connection have one life: the first loss ends the run.
    var isOneLife: Bool { self == .precision || self == .btc }

    /// Every daily is a Lives run, with no clock.
    var mode: RunMode { RunMode(style: .lives, difficulty: difficulty) }

    /// Lives at the start, which is also the most the run can win back to.
    var lives: Int {
        switch self {
        case .classic: 5
        case .expert: 3
        case .precision, .btc: 1
        }
    }

    var startTier: Tier { difficulty.startTier }

    /// Wins at which a one-life daily reaches tiers 2 to 6: about three times as fast as a solo run's
    /// 8, 18, 30, 44 and 60, since one life ends most runs early.
    static let oneLifeThresholds = [3, 7, 11, 16, 21]
    /// Brain-Thumb-Connection keeps climbing past tier 6: a level every this many wins (level 7 at 26 wins), up
    /// to `RunLevel.top`. Each runs every game 8% faster on tier 6's settings. Puzzle Precision stops at
    /// tier 6, since speed doesn't make a puzzle harder.
    static let btcWinsPerLevelPastSix = 5

    /// The level a run with this many wins is on. Classic and Expert climb like the solo run (tier 2
    /// after 8 wins from tier 1, and so on), counted from the starting tier, to tier 6; the one-life
    /// dailies climb faster (`oneLifeThresholds`), and Brain-Thumb-Connection goes on past tier 6.
    func level(score: Int) -> RunLevel {
        let score = max(0, score)
        if isOneLife {
            let tier = 1 + Self.oneLifeThresholds.filter { score >= $0 }.count
            guard self == .btc, let six = Self.oneLifeThresholds.last, score >= six else { return RunLevel(tier) }
            return RunLevel(6 + (score - six) / Self.btcWinsPerLevelPastSix)
        }
        return RunLevel(Tier.forScore(score + (Tier.thresholds[startTier] ?? 0)))
    }

    /// Each plays by its Lives mode's rules (no bonuses). Puzzle Precision also lets the player study a
    /// memorize game for as long as they like.
    var rules: MiniGameRules {
        var rules = mode.rules
        rules.untimedStudy = self == .precision
        return rules
    }
}

/// Which one-life daily a game belongs to.
enum ChallengeGroup {
    /// Puzzle Precision: something to work out or memorize at your own pace.
    case puzzle
    /// Brain-Thumb-Connection: skill and reflexes.
    case skill
}

extension MiniGameID {
    /// Puzzle Precision's and Brain-Thumb-Connection's games. Nil for the games that are only in the Classic and
    /// Expert dailies: ones that are easy to fail on a single beat of timing or memory (Piano, Echo,
    /// Block Fit, Flash Count, Flurry, Inner Clock, Keep Count) and Oh Deer. Every new game must be placed here.
    var challengeGroup: ChallengeGroup? {
        switch self {
        case .cubeCount, .memorySequence, .gridMath, .pictureSelect, .spotDifference, .numberOrder,
             .sandwich, .pathfinder, .gridMemory, .unscramble:
            .puzzle
        case .ledges, .baseball, .targetPractice, .spaceshipDefense, .ski, .beatTap, .bricks, .jumper,
             .iceColdBeer, .islandGolf, .roadCrossing, .flutter, .stacker:
            .skill
        case .deer, .piano, .echo, .tetrisPlacement, .flashCount, .flurry, .innerClock, .keepCount:
            nil
        }
    }
}

/// A challenge day. Days change at midnight Pacific Standard Time (08:00 UTC) at the same moment for
/// everyone, so each day's Game Center board (which resets at a fixed moment) only holds scores from
/// the same games. The offset is fixed, so in summer the games change at 1 AM Pacific.
struct DailyDay: Hashable, Codable {
    /// The calendar days are counted in.
    nonisolated static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: -8 * 3600) ?? .gmt
        return calendar
    }()

    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    init(date: Date = .now, calendar: Calendar = DailyDay.calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 2026, month: parts.month ?? 12, day: parts.day ?? 1)
    }

    static var today: DailyDay { DailyDay() }

    /// When the next day's games arrive.
    static func nextStart(after date: Date = .now) -> Date {
        calendar.nextDate(after: date, matching: DateComponents(hour: 0, minute: 0, second: 0),
                          matchingPolicy: .nextTime) ?? date.addingTimeInterval(86_400)
    }

    /// "2026-12-07". Also what the day's games are drawn from, so it must never change.
    var key: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// Days are numbered from 1 on 1 December 2026.
    var number: Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let first = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1)) ?? .distantPast
        let this = calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? first
        return (calendar.dateComponents([.day], from: first, to: this).day ?? 0) + 1
    }
}

/// One day's challenge of one kind: the same games in the same order with the same layouts for
/// everyone, and one try at it.
struct DailyChallenge: Hashable {
    /// One try a day at every daily: a second go at the same games would be played from memory.
    static let triesPerDay = 1

    let kind: DailyKind
    let day: DailyDay

    init(kind: DailyKind, day: DailyDay = .today) {
        self.kind = kind
        self.day = day
    }

    /// "Daily Classic #7", "Daily Brain-Thumb-Connection #7".
    var title: String { "Daily \(kind.title) #\(day.number)" }

    /// What the run's games and their layouts are drawn from: the day and the kind, hashed (FNV-1a)
    /// so every phone works out the same number.
    var seed: UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in "\(day.key).\(kind.rawValue)\(rerollSalt)".utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    /// Debug builds only: when the `dailyReroll` default (or `-dailyReroll <day key>` at launch) names
    /// this challenge's day, as "2026-12-07", that day's games are a different set on this phone, so a
    /// tester can play a fresh day. Empty otherwise, and always in release builds.
    private var rerollSalt: String {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "dailyReroll") == day.key ? ".reroll" : ""
        #else
        return ""
        #endif
    }

    /// The first games of the day, in order.
    func games(_ count: Int) -> [MiniGameID] {
        var rng = SeededRNG(seed: seed)
        var selector = GameSelector(pool: kind.games)
        var games: [MiniGameID] = []
        for _ in 0..<count {
            games.append(selector.next(using: &rng))
            _ = rng.next()
        }
        return games
    }
}

/// What the player has done with a day's challenge.
struct DailyRecord: Codable, Equatable {
    var day: String
    /// Tries started (one a day).
    var tries = 0
    /// The day's score.
    var best = 0
}

/// Saves whether today's challenges have been tried and what they scored, and the best ever for each kind.
enum DailyStore {
    private static func key(_ kind: DailyKind) -> String { "daily.\(kind.rawValue)" }
    private static func bestKey(_ kind: DailyKind) -> String { "daily.best.\(kind.rawValue)" }

    /// The record for the challenge's day; a new day starts clean.
    static func record(for challenge: DailyChallenge, in defaults: UserDefaults = .standard) -> DailyRecord {
        if let data = defaults.data(forKey: key(challenge.kind)),
           let saved = try? JSONDecoder().decode(DailyRecord.self, from: data),
           saved.day == challenge.day.key {
            return saved
        }
        return DailyRecord(day: challenge.day.key)
    }

    private static func save(_ record: DailyRecord, kind: DailyKind, in defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(record) { defaults.set(data, forKey: key(kind)) }
    }

    /// Tries left today. A challenge from another day has none.
    static func triesLeft(_ challenge: DailyChallenge, today: DailyDay = .today,
                          in defaults: UserDefaults = .standard) -> Int {
        guard challenge.day == today else { return 0 }
        return max(0, DailyChallenge.triesPerDay - record(for: challenge, in: defaults).tries)
    }

    /// Uses one of today's tries. False when there are none left.
    @discardableResult
    static func beginTry(_ challenge: DailyChallenge, today: DailyDay = .today,
                         in defaults: UserDefaults = .standard) -> Bool {
        guard triesLeft(challenge, today: today, in: defaults) > 0 else { return false }
        var entry = record(for: challenge, in: defaults)
        entry.tries += 1
        save(entry, kind: challenge.kind, in: defaults)
        return true
    }

    /// Saves the day's score. Returns true when it beats every earlier day's at this kind.
    @discardableResult
    static func record(_ score: Int, for challenge: DailyChallenge, in defaults: UserDefaults = .standard) -> Bool {
        let isNewBest = score > allTimeBest(challenge.kind, in: defaults)
        if isNewBest { defaults.set(score, forKey: bestKey(challenge.kind)) }
        var entry = record(for: challenge, in: defaults)
        if score > entry.best {
            entry.best = score
            save(entry, kind: challenge.kind, in: defaults)
        }
        return isNewBest
    }

    static func allTimeBest(_ kind: DailyKind, in defaults: UserDefaults = .standard) -> Int {
        defaults.integer(forKey: bestKey(kind))
    }
}
