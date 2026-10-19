import SwiftUI

enum UnscrambleGame {
    /// Covers reading, solving and tapping in a 7-letter word (tiers 5 and 6); see UnscrambleTests.
    static let descriptor = MiniGameDescriptor(
        id: .unscramble,
        title: "Unscramble",
        reward: 11
    ) { ctx in
        AnyView(UnscrambleView(ctx: ctx))
    }
}
