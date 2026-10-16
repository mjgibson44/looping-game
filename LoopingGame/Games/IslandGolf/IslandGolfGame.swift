import SwiftUI

enum IslandGolfGame {
    static let descriptor = MiniGameDescriptor(
        id: .islandGolf,
        title: "Island Golf",
        reward: 8
    ) { ctx in
        AnyView(IslandGolfView(ctx: ctx))
    }
}
