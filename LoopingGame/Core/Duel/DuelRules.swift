import Foundation

/// A player in a duel, named by role. The host (the player whose Game Center ID sorts first)
/// decides every result, so both screens always agree; the guest shows what the host sends.
enum DuelSide: String, Codable, Equatable {
    case host, guest

    var other: DuelSide { self == .host ? .guest : .host }
}

// MARK: - Showdown

/// How far one player got in a Showdown round.
struct ShowdownEntry: Codable, Equatable {
    let score: Int
    /// Play time lasted, in hundredths of a second. Whole numbers so both players compare exactly.
    let centiseconds: Int

    init(score: Int, seconds: TimeInterval) {
        self.score = score
        centiseconds = Int((seconds * 100).rounded())
    }
}

/// One finished Showdown round.
struct ShowdownRound: Codable, Equatable, Identifiable {
    let index: Int
    /// A round that ends in an exact tie is played again with a new game: attempt 1, 2...
    let attempt: Int
    let game: MiniGameID
    let host: ShowdownEntry
    let guest: ShowdownEntry
    /// Nil for a tie, which is replayed.
    let winner: DuelSide?

    var id: String { "\(index).\(attempt)" }

    func entry(_ side: DuelSide) -> ShowdownEntry { side == .host ? host : guest }
}

enum ShowdownRules {
    /// Best of 5.
    static let rounds = 5
    static var roundsToWin: Int { rounds / 2 + 1 }

    /// Both players are out: the higher score wins, then the longer time lasted. An exact tie is nil.
    static func winner(host: ShowdownEntry, guest: ShowdownEntry) -> DuelSide? {
        if host.score != guest.score { return host.score > guest.score ? .host : .guest }
        if host.centiseconds != guest.centiseconds { return host.centiseconds > guest.centiseconds ? .host : .guest }
        return nil
    }

    /// One player is out and the other is still playing: the round is theirs as soon as they beat the
    /// score, so nobody waits around for a game that's already decided.
    static func survivorHasWon(out: ShowdownEntry, survivorScore: Int) -> Bool {
        survivorScore > out.score
    }

    /// Rounds each side has won.
    static func wins(_ rounds: [ShowdownRound], for side: DuelSide) -> Int {
        rounds.filter { $0.winner == side }.count
    }

    /// The side that has won the match, if either has.
    static func matchWinner(_ rounds: [ShowdownRound]) -> DuelSide? {
        if wins(rounds, for: .host) >= roundsToWin { return .host }
        if wins(rounds, for: .guest) >= roundsToWin { return .guest }
        return nil
    }
}

// MARK: - Tug of War

/// A change to the shared bank: `by` gained `seconds` from the other side (a win), or gave them
/// away (a loss, negative).
struct TugEvent: Codable, Equatable {
    let by: DuelSide
    let seconds: Double
    let game: MiniGameID
    let won: Bool
}

/// The bank between two players. It starts split evenly; it always adds up to `total`.
struct TugRope: Codable, Equatable {
    /// Seconds on each side at the start.
    static let sideSeconds = 40.0
    static var total: Double { sideSeconds * 2 }

    private(set) var hostSide = sideSeconds

    func side(_ side: DuelSide) -> Double { side == .host ? hostSide : Self.total - hostSide }

    /// Applies the event and returns the winner once a side is empty.
    @discardableResult
    mutating func apply(_ event: TugEvent) -> DuelSide? {
        let gain = event.by == .host ? event.seconds : -event.seconds
        hostSide = min(max(hostSide + gain, 0), Self.total)
        return winner
    }

    var winner: DuelSide? {
        if hostSide <= 0 { return .guest }
        if hostSide >= Self.total { return .host }
        return nil
    }
}

enum TugRules {
    /// The tier climbs one step every this many seconds of a player's play, from the difficulty's
    /// start tier, so a close duel still ends.
    static let tierStepSeconds: TimeInterval = 40
    /// A game that runs this long counts as a loss, so a stuck puzzle can't stall the duel.
    static let gameTimeLimit: TimeInterval = 40

    static func tier(start: Tier, elapsed: TimeInterval) -> Tier {
        Tier(rawValue: min(start.rawValue + Int(max(0, elapsed) / tierStepSeconds), Tier.six.rawValue)) ?? .six
    }

    /// A win takes the game's reward at that tier off the other side; a loss gives away the tier's penalty.
    static func seconds(for result: MiniGameResult, game: MiniGameDescriptor, tier: Tier) -> Double {
        result == .success ? tier.reward(game.reward) : -tier.failurePenalty
    }
}

// MARK: - Messages

/// Everything the two players send each other.
enum DuelMessage: Codable, Equatable {
    /// Sent (and resent) on connecting until the match starts.
    case hello(version: Int, settings: DuelSettings)
    /// Host: a match starts with this seed (also after a rematch).
    case start(match: Int, seed: UInt64)
    /// Either: the game being played, for the other player's HUD.
    case nowPlaying(MiniGameID)

    /// Host: a Showdown round starts.
    case showdownRound(index: Int, attempt: Int, game: MiniGameID, seed: UInt64)
    /// Either: the live score in the current round, with the play time so far.
    case showdownScore(index: Int, attempt: Int, entry: ShowdownEntry)
    /// Either: out of the current round.
    case showdownOut(index: Int, attempt: Int, entry: ShowdownEntry)
    /// Host: the round's result.
    case showdownResult(ShowdownRound)

    /// Guest: a game finished; the host applies it to the bank.
    case tugPush(TugEvent)
    /// Host: the bank after an event, and the winner once a side is empty.
    case tugState(rope: TugRope, event: TugEvent, winner: DuelSide?)

    /// Either: wants to play again with the same opponent.
    case rematch
    /// Either: left for the home screen.
    case leave
}
