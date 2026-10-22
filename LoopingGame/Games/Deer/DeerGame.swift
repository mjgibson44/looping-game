import SwiftUI

enum DeerGame {
    static let descriptor = MiniGameDescriptor(
        id: .deer,
        title: "Oh Deer",
        reward: 8
    ) { ctx in
        AnyView(DeerView(ctx: ctx))
    }
}
