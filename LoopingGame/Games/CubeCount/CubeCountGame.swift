import SwiftUI

enum CubeCountGame {
    static let descriptor = MiniGameDescriptor(
        id: .cubeCount,
        title: "Cube Count",
        reward: 7
    ) { ctx in
        AnyView(CubeCountView(ctx: ctx))
    }
}
