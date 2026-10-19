import SwiftUI

enum PathfinderGame {
    static let descriptor = MiniGameDescriptor(
        id: .pathfinder,
        title: "Pathfinder",
        reward: 9
    ) { ctx in
        AnyView(PathfinderView(ctx: ctx))
    }
}
