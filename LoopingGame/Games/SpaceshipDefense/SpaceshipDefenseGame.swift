import SwiftUI

enum SpaceshipDefenseGame {
    static let descriptor = MiniGameDescriptor(
        id: .spaceshipDefense,
        title: "Spaceship Defense",
        reward: 8
    ) { ctx in
        AnyView(SpaceshipDefenseView(ctx: ctx))
    }
}
