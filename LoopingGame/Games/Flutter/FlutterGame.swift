import SwiftUI

enum FlutterGame {
    /// The longest course (tier 6) takes about 6.9 s, so the reward stays 3 s ahead of it.
    static let descriptor = MiniGameDescriptor(
        id: .flutter,
        title: "Flutter",
        reward: 10
    ) { ctx in
        AnyView(FlutterView(ctx: ctx))
    }
}
