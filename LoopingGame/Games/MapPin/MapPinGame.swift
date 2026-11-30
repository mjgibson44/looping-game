import SwiftUI

enum MapPinGame {
    static let descriptor = MiniGameDescriptor(
        id: .mapPin,
        title: "Map Pin",
        reward: 10
    ) { ctx in
        AnyView(MapPinView(ctx: ctx))
    }
}
