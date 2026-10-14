import SwiftUI

enum JumperGame {
    static let descriptor = MiniGameDescriptor(
        id: .jumper,
        title: "Jumper",
        reward: 7
    ) { ctx in
        AnyView(JumperView(ctx: ctx))
    }
}
