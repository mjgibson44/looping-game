import SwiftUI

enum BaseballGame {
    static let descriptor = MiniGameDescriptor(
        id: .baseball,
        title: "Baseball",
        reward: 9
    ) { ctx in
        AnyView(BaseballView(ctx: ctx))
    }
}
