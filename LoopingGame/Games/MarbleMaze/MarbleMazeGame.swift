import SwiftUI

enum MarbleMazeGame {
    static let descriptor = MiniGameDescriptor(
        id: .marbleMaze,
        title: "Marble Maze",
        reward: 10
    ) { ctx in
        AnyView(PlaceholderGameView(headline: "Roll to the goal", ctx: ctx))
    }
}
