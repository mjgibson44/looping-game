import SwiftUI

enum InnerClockGame {
    static let descriptor = MiniGameDescriptor(
        id: .innerClock,
        title: "Inner Clock",
        reward: 10,
        // The run's clock counts seconds too, so it would do the counting for you.
        hidesClock: true
    ) { ctx in
        AnyView(InnerClockView(ctx: ctx))
    }
}
