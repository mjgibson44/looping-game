import SwiftUI

enum EchoGame {
    static let descriptor = MiniGameDescriptor(
        id: .echo,
        title: "Echo",
        reward: 8
    ) { ctx in
        AnyView(PlaceholderGameView(headline: "Repeat the pattern", ctx: ctx))
    }
}
