import SwiftUI

enum SharpshooterGame {
    static let descriptor = MiniGameDescriptor(
        id: .sharpshooter,
        title: "Sharpshooter",
        reward: 11
    ) { ctx in
        AnyView(SharpshooterView(ctx: ctx))
    }
}
