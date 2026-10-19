import SwiftUI

enum PicturePuzzleGame {
    static let descriptor = MiniGameDescriptor(
        id: .picturePuzzle,
        title: "Picture Puzzle",
        reward: 12
    ) { ctx in
        AnyView(PicturePuzzleView(ctx: ctx))
    }
}
