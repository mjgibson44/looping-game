import SwiftUI

enum StackerGame {
    static let descriptor = MiniGameDescriptor(
        id: .stacker,
        title: "Stacker",
        reward: 10
    ) { ctx in
        AnyView(StackerView(ctx: ctx))
    }
}
