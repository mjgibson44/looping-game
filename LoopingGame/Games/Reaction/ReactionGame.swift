import SwiftUI

enum ReactionGame {
    static let descriptor = MiniGameDescriptor(
        id: .reaction,
        title: "Reaction",
        reward: 4
    ) { ctx in
        AnyView(PlaceholderGameView(headline: "Tap when it flashes", ctx: ctx))
    }
}
