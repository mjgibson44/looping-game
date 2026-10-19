import SwiftUI

enum UnscrambleGame {
    static let descriptor = MiniGameDescriptor(
        id: .unscramble,
        title: "Unscramble",
        reward: 7
    ) { ctx in
        AnyView(PlaceholderGameView(headline: "Unscramble the word", ctx: ctx))
    }
}
