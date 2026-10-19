import SwiftUI

enum JumperGame {
    static let descriptor = MiniGameDescriptor(
        id: .jumper,
        title: "Jumper",
        reward: 9
    ) { ctx in
        AnyView(JumperView(ctx: ctx))
    }
}
