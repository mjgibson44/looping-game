import SwiftUI

enum BeatTapGame {
    static let descriptor = MiniGameDescriptor(
        id: .beatTap,
        title: "Beat Tap",
        reward: 11
    ) { ctx in
        AnyView(BeatTapView(ctx: ctx))
    }
}
