import SwiftUI

enum KeepCountGame {
    static let descriptor = MiniGameDescriptor(
        id: .keepCount,
        title: "Keep Count",
        reward: 14,
        // The run's clock ticks off seconds, which would keep the beat for you.
        hidesClock: true
    ) { ctx in
        AnyView(KeepCountView(ctx: ctx))
    }
}
