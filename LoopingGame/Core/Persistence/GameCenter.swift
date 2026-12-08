import GameKit
import UIKit

/// Game Center sign-in, score submission and the leaderboard sheet. Everything is a no-op until
/// the player is signed in, so the game works the same without Game Center.
///
/// Each of the four run modes has its own leaderboard, which must exist in App Store Connect (app →
/// Services → Game Center → Leaderboards) with the ID from `leaderboardID(for:)`, as a "Classic"
/// leaderboard, "High score first", integer format, named after the mode ("Expert Lives"). Game Center
/// scores can't be wiped from the app, so a rules change that resets stats (`StatsMigration`) moves
/// to new leaderboard IDs.
///
/// Each daily challenge has a board too (`leaderboardID(for:)` with a `DailyKind`), set up as a
/// "Recurring" leaderboard that starts at 08:00 UTC (midnight Pacific Standard Time, when
/// `DailyDay` changes) and resets every day, "High score first", integer format, named "Daily
/// Classic", "Daily Expert", "Daily Puzzle Precision" and "Daily Brain-Thumb-Connection". Each score carries the day's number as its context.
@Observable
final class GameCenter {
    static let shared = GameCenter()

    /// The standard mode keeps the board it had before there were modes. v3 goes with
    /// `StatsMigration.current` 3 (the plain `...streak` board holds the old, longer runs).
    static func leaderboardID(for mode: RunMode) -> String {
        mode == .standard ? "com.mgibson.loopinggame.streak.v3" : "com.mgibson.loopinggame.\(mode.key)"
    }

    /// Today's board for a daily challenge.
    static func leaderboardID(for kind: DailyKind) -> String {
        "com.mgibson.loopinggame.daily.\(kind.rawValue)"
    }

    /// One of the boards: a run mode's best streaks, or today's scores in a daily challenge.
    enum Leaderboard: Hashable, Identifiable {
        case run(RunMode)
        case daily(DailyKind)

        static var runs: [Leaderboard] { RunMode.all.map { .run($0) } }
        static var dailies: [Leaderboard] { DailyKind.allCases.map { .daily($0) } }

        var id: String {
            switch self {
            case .run(let mode): GameCenter.leaderboardID(for: mode)
            case .daily(let kind): GameCenter.leaderboardID(for: kind)
            }
        }

        /// "Expert Lives", "Daily Classic #7".
        var title: String {
            switch self {
            case .run(let mode): mode.title
            case .daily(let kind): DailyChallenge(kind: kind).title
            }
        }
    }

    private(set) var isAuthenticated = false
    private var didStart = false
    /// Each board's latest submission while it's on its way, so a board opened right after a run
    /// waits for it instead of loading without the new score.
    @ObservationIgnored private var pendingSubmits: [String: Task<Void, Never>] = [:]
    /// The highest score submitted to each board since launch.
    @ObservationIgnored private var submitted: [String: Int] = [:]

    private init() {}

    /// Signs the player in, presenting Game Center's own sign-in sheet if it asks for one.
    /// Call once at launch.
    func authenticate() {
        guard !didStart else { return }
        didStart = true
        GKLocalPlayer.local.authenticateHandler = { @Sendable viewController, _ in
            Task { @MainActor in
                if let viewController {
                    GameCenter.topViewController()?.present(viewController, animated: true)
                }
                GameCenter.shared.isAuthenticated = GKLocalPlayer.local.isAuthenticated
                // Re-post the saved bests, so a score from a run that finished offline still shows up.
                if GKLocalPlayer.local.isAuthenticated {
                    for mode in RunMode.all { GameCenter.shared.submit(score: HighScoreStore.best(for: mode), mode: mode) }
                    for kind in DailyKind.allCases {
                        let daily = DailyChallenge(kind: kind)
                        GameCenter.shared.submit(score: DailyStore.record(for: daily).best, daily: daily)
                    }
                }
                #if DEBUG
                if GKLocalPlayer.local.isAuthenticated { PartyLab.runIfAsked() }
                #endif
                // Keep the floating Game Center badge out of the way of the games.
                GKAccessPoint.shared.isActive = false
            }
        }
    }

    /// Reports a finished run's streak to its mode's board.
    func submit(score: Int, mode: RunMode) {
        submit(score: score, context: 0, to: Self.leaderboardID(for: mode))
    }

    /// Reports a daily try's score to today's board. A try at a day that has since ended isn't sent,
    /// since the board has moved on to the next day's games.
    func submit(score: Int, daily: DailyChallenge) {
        guard daily.day == .today else { return }
        submit(score: score, context: daily.day.number, to: Self.leaderboardID(for: daily.kind))
    }

    private func submit(score: Int, context: Int, to id: String) {
        guard isAuthenticated, score > 0 else { return }
        submitted[id] = max(submitted[id] ?? 0, score)
        let previous = pendingSubmits[id]
        pendingSubmits[id] = Task {
            await previous?.value
            try? await GKLeaderboard.submitScore(score, context: context, player: GKLocalPlayer.local, leaderboardIDs: [id])
        }
    }

    /// Asks Game Center to sign in again, which brings up its sign-in sheet if it allows it.
    func retrySignIn() {
        guard !isAuthenticated else { return }
        didStart = false
        authenticate()
    }

    /// One leaderboard row.
    struct Entry: Identifiable, Equatable {
        let rank: Int
        let name: String
        let score: Int
        let isLocalPlayer: Bool
        var id: Int { rank }
    }

    struct Board: Equatable {
        let entries: [Entry]
        let localPlayer: Entry?
        let totalPlayers: Int
    }

    /// The top 50 on a board (all-time for a mode, today's for a daily), plus the player's own entry.
    /// Waits for a score just submitted to this board first. Game Center can take a moment to show
    /// a new score even after accepting it, so while the player's own entry is below what was
    /// submitted it loads again a few times.
    func loadBoard(_ leaderboard: Leaderboard, friendsOnly: Bool) async throws -> Board {
        let id = leaderboard.id
        await pendingSubmits[id]?.value
        var board = try await fetchBoard(id: id, friendsOnly: friendsOnly)
        for _ in 0..<3 {
            guard let expected = submitted[id], (board.localPlayer?.score ?? 0) < expected else { break }
            try await Task.sleep(for: .seconds(1))
            board = try await fetchBoard(id: id, friendsOnly: friendsOnly)
        }
        return board
    }

    /// A recurring (daily) board loads its current day; the time scope only applies to the others.
    private func fetchBoard(id: String, friendsOnly: Bool) async throws -> Board {
        let boards = try await GKLeaderboard.loadLeaderboards(IDs: [id])
        guard let board = boards.first else {
            throw NSError(domain: "Looping", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "The leaderboard \(id) isn't set up in App Store Connect yet.",
            ])
        }
        let (local, entries, total) = try await board.loadEntries(
            for: friendsOnly ? .friendsOnly : .global, timeScope: .allTime, range: NSRange(location: 1, length: 50)
        )
        let me = GKLocalPlayer.local.gamePlayerID
        func entry(_ e: GKLeaderboard.Entry) -> Entry {
            Entry(rank: e.rank, name: e.player.displayName, score: e.score, isLocalPlayer: e.player.gamePlayerID == me)
        }
        return Board(entries: entries.map(entry), localPlayer: local.map(entry), totalPlayers: total)
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
