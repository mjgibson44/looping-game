import SwiftUI

enum IceColdBeerGame {
    static let descriptor = MiniGameDescriptor(
        id: .iceColdBeer,
        title: "Ice Cold Beer",
        reward: 12
    ) { ctx in
        AnyView(IceColdBeerView(ctx: ctx))
    }
}
