import SwiftUI

enum PicturePuzzleGame {
    static let descriptor = MiniGameDescriptor(
        id: .picturePuzzle,
        title: "Picture Puzzle",
        reward: 9
    ) { ctx in
        AnyView(PlaceholderGameView(headline: "Fix the picture", ctx: ctx))
    }
}
