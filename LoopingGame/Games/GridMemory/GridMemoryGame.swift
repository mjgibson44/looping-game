import SwiftUI

enum GridMemoryGame {
    static let descriptor = MiniGameDescriptor(
        id: .gridMemory,
        title: "Grid Memory",
        reward: 7
    ) { ctx in
        AnyView(GridMemoryView(ctx: ctx))
    }
}
