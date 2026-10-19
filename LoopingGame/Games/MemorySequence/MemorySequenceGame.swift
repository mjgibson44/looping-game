import SwiftUI

enum MemorySequenceGame {
    static let descriptor = MiniGameDescriptor(
        id: .memorySequence,
        title: "Memory Sequence",
        reward: 10
    ) { ctx in
        AnyView(MemorySequenceView(ctx: ctx))
    }
}
