import SwiftUI

enum PerfectCircleGame {
    static let descriptor = MiniGameDescriptor(
        id: .perfectCircle,
        title: "Perfect Circle",
        reward: 10
    ) { ctx in
        AnyView(PerfectCircleView(ctx: ctx))
    }
}
