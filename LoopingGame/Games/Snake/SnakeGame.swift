import SwiftUI

enum SnakeGame {
    static let descriptor = MiniGameDescriptor(
        id: .snake,
        title: "Snake",
        reward: 7
    ) { ctx in
        AnyView(SnakeView(ctx: ctx))
    }
}
