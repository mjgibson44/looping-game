import Foundation

/// What happened in one run, for the game over summary: every game played and the time bank over time.
/// Time is "play time": seconds the clock actually ran, so Ready beats, result cards and tier splashes
/// don't count.
struct RunHistory: Equatable {
    /// One game played in the run.
    struct Round: Identifiable, Equatable {
        /// The run's round number.
        let id: Int
        let game: MiniGameID
        let title: String
        /// The tier the game was played at.
        let tier: Tier
        /// The run's level then: the tier's number, or more past tier 6 (`RunLevel`).
        let level: Int
        let outcome: GameStats.Outcome
        /// Play time when the game started and ended.
        let startedAt: TimeInterval
        let endedAt: TimeInterval
        /// The time bank just after the result was applied.
        let bankAfter: TimeInterval

        var seconds: TimeInterval { endedAt - startedAt }
    }

    /// The time bank at a moment of play time. Between samples it drains at 1s per second, so a line
    /// through the samples is the exact bank. A jump (win, loss, penalty) is two samples at the same time.
    struct BankSample: Identifiable, Equatable {
        let id: Int
        let playTime: TimeInterval
        let bank: TimeInterval
    }

    private(set) var rounds: [Round] = []
    private(set) var bankSamples: [BankSample]
    private(set) var playTime: TimeInterval = 0
    /// Play time when the bank ran out mid-game and sudden death began; nil if it never did.
    private(set) var suddenDeathStart: TimeInterval?

    init(startingBank: TimeInterval) {
        bankSamples = [BankSample(id: 0, playTime: 0, bank: startingBank)]
    }

    mutating func advance(by dt: TimeInterval) {
        playTime += dt
    }

    /// The bank changed instantly from `before` to `after`.
    mutating func recordJump(from before: TimeInterval, to after: TimeInterval) {
        addSample(bank: before)
        addSample(bank: after)
    }

    mutating func recordRound(
        round: Int, game: MiniGameDescriptor, tier: Tier, level: Int? = nil, outcome: GameStats.Outcome,
        startedAt: TimeInterval, bankAfter: TimeInterval
    ) {
        rounds.append(Round(
            id: round, game: game.id, title: game.title, tier: tier, level: level ?? tier.rawValue, outcome: outcome,
            startedAt: startedAt, endedAt: playTime, bankAfter: bankAfter
        ))
    }

    /// The bank ran out mid-game. It stays at zero from here.
    mutating func startSuddenDeath() {
        guard suddenDeathStart == nil else { return }
        suddenDeathStart = playTime
        if let last = bankSamples.last, last.playTime == playTime, last.bank == 0 { return }
        addSample(bank: 0)
    }

    /// Games won after sudden death began.
    var suddenDeathWins: Int {
        guard let suddenDeathStart else { return 0 }
        return rounds.filter { $0.outcome == .win && $0.endedAt >= suddenDeathStart }.count
    }

    /// The run ended.
    mutating func end() {
        if let last = bankSamples.last, last.playTime == playTime, last.bank == 0 { return }
        addSample(bank: 0)
    }

    /// Tiers in the order they were reached.
    var tiersPlayed: [Tier] {
        Tier.allCases.filter { tier in rounds.contains { $0.tier == tier } }
    }

    /// Levels in the order they were reached.
    var levelsPlayed: [Int] {
        Set(rounds.map(\.level)).sorted()
    }

    struct LevelStart: Identifiable, Equatable {
        let level: Int
        let playTime: TimeInterval
        var id: Int { level }
    }

    /// Play time at which each level after the first began.
    var levelStarts: [LevelStart] {
        var starts: [LevelStart] = []
        var previous = rounds.first?.level ?? 1
        for round in rounds where round.level != previous {
            starts.append(LevelStart(level: round.level, playTime: round.startedAt))
            previous = round.level
        }
        return starts
    }

    struct TierStart: Identifiable, Equatable {
        let tier: Tier
        let playTime: TimeInterval
        var id: Tier { tier }
    }

    /// Play time at which each tier after the first began.
    var tierStarts: [TierStart] {
        var starts: [TierStart] = []
        var previous = rounds.first?.tier ?? .one
        for round in rounds where round.tier != previous {
            starts.append(TierStart(tier: round.tier, playTime: round.startedAt))
            previous = round.tier
        }
        return starts
    }

    /// A score reached during the run and the play time it was reached at.
    struct ScoreMark: Identifiable, Equatable {
        let score: Int
        let playTime: TimeInterval
        var id: Int { score }
    }

    /// Play time of every win, labelled with the score it brought the run to, starting with 0 at the start.
    var scoreMarks: [ScoreMark] {
        var marks = [ScoreMark(score: 0, playTime: 0)]
        for round in rounds where round.outcome == .win {
            marks.append(ScoreMark(score: marks.count, playTime: round.endedAt))
        }
        return marks
    }

    private mutating func addSample(bank: TimeInterval) {
        bankSamples.append(BankSample(id: bankSamples.count, playTime: playTime, bank: bank))
    }
}
