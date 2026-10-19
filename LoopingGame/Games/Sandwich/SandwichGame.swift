import SwiftUI

enum SandwichGame {
    static let descriptor = MiniGameDescriptor(
        id: .sandwich,
        title: "Sandwich",
        reward: 11
    ) { ctx in
        AnyView(SandwichView(ctx: ctx))
    }
}
