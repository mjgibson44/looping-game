import SwiftUI

enum PianoGame {
    static let descriptor = MiniGameDescriptor(
        id: .piano,
        title: "Piano",
        reward: 8
    ) { ctx in
        AnyView(PianoView(ctx: ctx))
    }
}
