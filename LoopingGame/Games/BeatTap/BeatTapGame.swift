import SwiftUI

enum BeatTapGame {
    static let descriptor = MiniGameDescriptor(
        id: .beatTap,
        title: "Beat Tap",
        reward: 9
    ) { ctx in
        AnyView(PlaceholderGameView(headline: "Tap on the beat", ctx: ctx))
    }
}
