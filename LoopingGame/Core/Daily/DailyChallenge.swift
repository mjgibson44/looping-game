import Foundation

/// The two challenges set each day. Each climbs through the tiers the way the solo run of the same
/// name does.
enum DailyKind: String, CaseIterable, Identifiable, Codable {
    /// Starts at tier 1, like a Classic run.
    case classic
    /// Starts at tier 4 with Expert's rules, like an Expert run.
    case expert

    var id: String { rawValue }

    /// The solo difficulty it plays like.
    var difficulty: RunDifficulty {
        switch self {
        case .classic: .classic
        case .expert: .expert
        }
    }

    /// "Classic", "Expert".
    var title: String { difficulty.title }

    var symbol: String {
        switch self {
        case .classic: "calendar"
        case .expert: "bolt.fill"
        }
    }

    var startTier: Tier { difficulty.startTier }

    /// The level a run with this many wins is on: the solo run's climb (tier 2 after 8 wins from
    /// tier 1, and so on), counted from the starting tier, up to tier 6.
    func level(score: Int) -> RunLevel {
        RunLevel(Tier.forScore(max(0, score) + (Tier.thresholds[startTier] ?? 0)))
    }

    var rules: MiniGameRules { MiniGameRules(expert: difficulty == .expert) }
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
/// everyone, and a few tries at it.
struct DailyChallenge: Hashable {
    static let triesPerDay = 3

    let kind: DailyKind
    let day: DailyDay

    init(kind: DailyKind, day: DailyDay = .today) {
        self.kind = kind
        self.day = day
    }

    /// "Daily Classic #7", "Daily Expert #7".
    var title: String { "Daily \(kind.title) #\(day.number)" }

    /// What the run's games and their layouts are drawn from: the day and the kind, hashed (FNV-1a)
    /// so every phone works out the same number.
    var seed: UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in "\(day.key).\(kind.rawValue)".utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    /// The first games of the day, in order.
    func games(_ count: Int) -> [MiniGameID] {
        var rng = SeededRNG(seed: seed)
        var selector = GameSelector(pool: MiniGameID.allCases)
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
    /// Tries started.
    var tries = 0
    /// The best score of the tries so far.
    var best = 0
}

/// Saves the tries used and the best score for today's challenges, and the best ever for each kind.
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

    /// Saves a try's score. Returns true when it is the best of the day so far.
    @discardableResult
    static func record(_ score: Int, for challenge: DailyChallenge, in defaults: UserDefaults = .standard) -> Bool {
        if score > allTimeBest(challenge.kind, in: defaults) { defaults.set(score, forKey: bestKey(challenge.kind)) }
        var entry = record(for: challenge, in: defaults)
        guard score > entry.best else { return false }
        entry.best = score
        save(entry, kind: challenge.kind, in: defaults)
        return true
    }

    static func allTimeBest(_ kind: DailyKind, in defaults: UserDefaults = .standard) -> Int {
        defaults.integer(forKey: bestKey(kind))
    }
}
