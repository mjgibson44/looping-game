import Foundation

/// The free plays a player has before the unlock: `starting` to begin with, then each new day
/// (midnight Pacific Standard Time, the same day as the dailies) tops them back up to
/// `dailyRefill`. Spare plays carry over, so a day's top-up never takes any away.
///
/// A Solo or High score run (and each Play again), a Duel and joining a party each cost one play.
/// The dailies and one-game Practice are free, and the unlock makes everything free.
struct PlayAllowance: Codable, Equatable {
    /// Plays a new player starts with.
    static let starting = 20
    /// Each new day tops the plays up to this many.
    static let dailyRefill = 3

    /// Plays left.
    private(set) var plays: Int
    /// The day (`DailyDay.key`) the plays were last topped up for.
    private(set) var day: String

    init(plays: Int = PlayAllowance.starting, day: String) {
        self.plays = max(0, plays)
        self.day = day
    }

    /// Moves to `today`, topping the plays up if it's a later day. Day keys are "yyyy-MM-dd", so
    /// they sort as dates; turning the clock back never tops up again.
    mutating func roll(to today: String) {
        guard today > day else { return }
        day = today
        plays = max(plays, Self.dailyRefill)
    }

    /// Takes one play for `today`. False, and nothing taken, when there are none left.
    mutating func spend(today: String) -> Bool {
        roll(to: today)
        guard plays > 0 else { return false }
        plays -= 1
        return true
    }

    /// Debug: set the plays left.
    mutating func set(plays: Int) {
        self.plays = max(0, plays)
    }
}
