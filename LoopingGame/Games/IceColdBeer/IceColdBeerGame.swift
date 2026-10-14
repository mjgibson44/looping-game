import SwiftUI

enum IceColdBeerGame {
    static let descriptor = MiniGameDescriptor(
        id: .iceColdBeer,
        title: "Ice Cold Beer",
        reward: 8
    ) { ctx in
        AnyView(IceColdBeerView(ctx: ctx))
    }
}
