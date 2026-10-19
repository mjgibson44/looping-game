import SwiftUI

enum SkiGame {
    static let descriptor = MiniGameDescriptor(
        id: .ski,
        title: "Slalom",
        reward: 10
    ) { ctx in
        AnyView(SkiView(ctx: ctx))
    }
}
