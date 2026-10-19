import SwiftUI

enum MarbleMazeGame {
    static let descriptor = MiniGameDescriptor(
        id: .marbleMaze,
        title: "Marble Maze",
        reward: 12
    ) { ctx in
        AnyView(MarbleMazeView(ctx: ctx))
    }
}
