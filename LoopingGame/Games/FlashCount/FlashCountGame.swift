import SwiftUI

enum FlashCountGame {
    static let descriptor = MiniGameDescriptor(
        id: .flashCount,
        title: "Flash Count",
        reward: 6
    ) { ctx in
        AnyView(FlashCountView(ctx: ctx))
    }
}
