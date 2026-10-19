import SwiftUI

enum RoadCrossingGame {
    static let descriptor = MiniGameDescriptor(
        id: .roadCrossing,
        title: "Road Crossing",
        reward: 11
    ) { ctx in
        AnyView(RoadCrossingView(ctx: ctx))
    }
}
