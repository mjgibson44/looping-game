import SwiftUI

enum SkiGame {
    static let descriptor = MiniGameDescriptor(
        id: .ski,
        title: "Slalom",
        reward: 9
    ) { ctx in
        AnyView(SkiView(ctx: ctx))
    }
}
