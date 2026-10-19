import SwiftUI

enum CubeCountGame {
    static let descriptor = MiniGameDescriptor(
        id: .cubeCount,
        title: "Cube Count",
        reward: 11
    ) { ctx in
        AnyView(CubeCountView(ctx: ctx))
    }
}
