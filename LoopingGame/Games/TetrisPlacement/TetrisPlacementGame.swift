import SwiftUI

enum TetrisPlacementGame {
    static let descriptor = MiniGameDescriptor(
        id: .tetrisPlacement,
        title: "Block Fit",
        reward: 8
    ) { ctx in
        AnyView(TetrisPlacementView(ctx: ctx))
    }
}
