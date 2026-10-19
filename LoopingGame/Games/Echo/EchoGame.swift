import SwiftUI

enum EchoGame {
    /// Covers the longest playback (tier 6: 8 steps) plus reading and tapping it back; see EchoTests.
    static let descriptor = MiniGameDescriptor(
        id: .echo,
        title: "Echo",
        reward: 11
    ) { ctx in
        AnyView(EchoView(ctx: ctx))
    }
}
