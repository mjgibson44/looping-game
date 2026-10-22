import SwiftUI

enum InnerClockGame {
    static let descriptor = MiniGameDescriptor(
        id: .innerClock,
        title: "Inner Clock",
        reward: 10
    ) { ctx in
        AnyView(InnerClockView(ctx: ctx))
    }
}
