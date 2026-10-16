import GameKit
import UIKit

/// Game Center sign-in, score submission and the leaderboard sheet. Everything is a no-op until
/// the player is signed in, so the game works the same without Game Center.
///
/// The leaderboard must exist in App Store Connect (app → Services → Game Center → Leaderboards)
/// with the ID below, as a "Classic" leaderboard, "High score first", integer format.
@Observable
final class GameCenter {
    static let shared = GameCenter()

    static let leaderboardID = "com.mgibson.loopinggame.streak"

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

    /// Opens the leaderboard in the Game Center dashboard.
    func showLeaderboard() {
        guard isAuthenticated else {
            // Not signed in: ask again, which brings up the sign-in sheet if Game Center allows it.
            didStart = false
            authenticate()
            return
        }
        GKAccessPoint.shared.trigger(
            leaderboardID: Self.leaderboardID, playerScope: .global, timeScope: .allTime
        ) { @Sendable in }
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? scenes.first?.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
