import GameKit
import UIKit

/// Game Center sign-in, score submission and the leaderboard sheet. Everything is a no-op until
/// the player is signed in, so the game works the same without Game Center.
///
/// The leaderboard must exist in App Store Connect (app → Services → Game Center → Leaderboards)
/// with the ID below, as a "Classic" leaderboard, "High score first", integer format. Game Center
/// scores can't be wiped from the app, so a rules change that resets stats (`StatsMigration`) moves
/// to a new leaderboard ID.
@Observable
final class GameCenter {
    static let shared = GameCenter()

    /// v3 goes with `StatsMigration.current` 3 (the plain `...streak` board holds the old, longer runs).
    static let leaderboardID = "com.mgibson.loopinggame.streak.v3"

    private(set) var isAuthenticated = false
    private var didStart = false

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
                // Re-post the saved best, so a score from a run that finished offline still shows up.
                if GKLocalPlayer.local.isAuthenticated { GameCenter.shared.submit(score: HighScoreStore.best) }
                // Keep the floating Game Center badge out of the way of the games.
                GKAccessPoint.shared.isActive = false
            }
        }
    }

    /// Reports a finished run's streak.
    func submit(score: Int) {
        guard isAuthenticated, score > 0 else { return }
        GKLeaderboard.submitScore(
            score, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [Self.leaderboardID]
        ) { @Sendable _ in }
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

    /// The top 50 all-time streaks, plus the player's own entry.
    func loadBoard(friendsOnly: Bool) async throws -> Board {
        let boards = try await GKLeaderboard.loadLeaderboards(IDs: [Self.leaderboardID])
        guard let board = boards.first else {
            throw NSError(domain: "Looping", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "The leaderboard \(Self.leaderboardID) isn't set up in App Store Connect yet.",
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
