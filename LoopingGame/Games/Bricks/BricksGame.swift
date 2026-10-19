import SwiftUI

enum BricksGame {
    /// A round lasts at most 8 s (tier 6's survival time), so the reward stays 3 s ahead of it.
    static let descriptor = MiniGameDescriptor(
        id: .bricks,
        title: "Bricks",
        reward: 11
    ) { ctx in
        AnyView(BricksView(ctx: ctx))
    }
}
