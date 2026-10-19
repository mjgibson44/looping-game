import SwiftUI

enum ReactionGame {
    /// The round lasts at most 3s of waiting plus the window, so the base reward is small; the speed
    /// bonus (`ReactionModel.bonus(forReaction:)`) is the point.
    static let descriptor = MiniGameDescriptor(
        id: .reaction,
        title: "Reaction",
        reward: 5
    ) { ctx in
        AnyView(ReactionView(ctx: ctx))
    }
}
