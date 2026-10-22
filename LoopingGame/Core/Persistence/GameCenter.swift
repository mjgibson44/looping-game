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
@Observable
final class GameCenter {
    static let shared = GameCenter()

    /// The standard mode keeps the board it had before there were modes. v3 goes with
    /// `StatsMigration.current` 3 (the plain `...streak` board holds the old, longer runs).
    static func leaderboardID(for mode: RunMode) -> String {
        mode == .standard ? "com.mgibson.loopinggame.streak.v3" : "com.mgibson.loopinggame.\(mode.key)"
    }

    private(set) var isAuthenticated = false
    private var didStart = false
    /// Each mode's latest submission while it's on its way, so a board opened right after a run
    /// waits for it instead of loading without the new score.
    @ObservationIgnored private var pendingSubmits: [RunMode: Task<Void, Never>] = [:]
    /// The highest score submitted to each mode's board since launch.
    @ObservationIgnored private var submitted: [RunMode: Int] = [:]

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
                }
                // Keep the floating Game Center badge out of the way of the games.
                GKAccessPoint.shared.isActive = false
            }
        }
    }

    /// Reports a finished run's streak to its mode's board.
    func submit(score: Int, mode: RunMode) {
        guard isAuthenticated, score > 0 else { return }
        submitted[mode] = max(submitted[mode] ?? 0, score)
        let previous = pendingSubmits[mode]
        let id = Self.leaderboardID(for: mode)
        pendingSubmits[mode] = Task {
            await previous?.value
            try? await GKLeaderboard.submitScore(score, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [id])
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

    /// The top 50 all-time streaks in a mode, plus the player's own entry.
    /// Waits for a score just submitted to this mode first. Game Center can take a moment to show
    /// a new score even after accepting it, so while the player's own entry is below what was
    /// submitted it loads again a few times.
    func loadBoard(mode: RunMode, friendsOnly: Bool) async throws -> Board {
        await pendingSubmits[mode]?.value
        var board = try await fetchBoard(mode: mode, friendsOnly: friendsOnly)
        for _ in 0..<3 {
            guard let expected = submitted[mode], (board.localPlayer?.score ?? 0) < expected else { break }
            try await Task.sleep(for: .seconds(1))
            board = try await fetchBoard(mode: mode, friendsOnly: friendsOnly)
        }
        return board
    }

    private func fetchBoard(mode: RunMode, friendsOnly: Bool) async throws -> Board {
        let id = Self.leaderboardID(for: mode)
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
