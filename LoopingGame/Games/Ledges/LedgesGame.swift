import SwiftUI

enum LedgesGame {
    /// Rounds last at most about 6.8 s, so the reward stays 3 s ahead of them.
    static let descriptor = MiniGameDescriptor(
        id: .ledges,
        title: "Ledges",
        reward: 10
    ) { ctx in
        AnyView(LedgesView(ctx: ctx))
    }
}
