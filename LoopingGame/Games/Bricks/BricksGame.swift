import SwiftUI

enum BricksGame {
    static let descriptor = MiniGameDescriptor(
        id: .bricks,
        title: "Bricks",
        reward: 10
    ) { ctx in
        AnyView(PlaceholderGameView(headline: "Keep the ball alive", ctx: ctx))
    }
}
