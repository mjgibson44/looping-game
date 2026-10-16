import SwiftUI

// Shared visual language: a plain backdrop, flat cards and a symbol for every game.

/// The app-wide backdrop: the plain theme background.
struct AppBackground: View {
    var body: some View {
        Theme.background.ignoresSafeArea()
    }
}

extension View {
    /// A flat surface in the theme's surface colour.
    func card(cornerRadius: CGFloat = Theme.cornerRadius) -> some View {
        background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(Theme.surface))
    }
}

extension Color {
    /// The same hue, a little darker, for the bottom of a gradient.
    func deepened() -> Color { mix(with: .black, by: 0.22) }

    /// A top-to-bottom gradient from this colour to its deepened shade.
    var deepGradient: LinearGradient {
        LinearGradient(colors: [self, deepened()], startPoint: .top, endPoint: .bottom)
    }
}

extension MiniGameID {
    /// SF Symbol shown for the game on the home screen and the Ready badge.
    var symbol: String {
        switch self {
        case .cubeCount: "cube.fill"
        case .memorySequence: "brain.head.profile"
        case .gridMath: "plus.forwardslash.minus"
        case .pictureSelect: "photo.on.rectangle.angled"
        case .stacker: "square.stack.3d.up.fill"
        case .tetrisPlacement: "square.grid.3x3.topleft.filled"
        case .jumper: "figure.run"
        case .targetPractice: "target"
        case .spotDifference: "circle.circle.fill"
        case .spaceshipDefense: "airplane"
        case .iceColdBeer: "mug.fill"
        case .roadCrossing: "car.fill"
        case .numberOrder: "number.circle.fill"
        case .baseball: "figure.baseball"
        case .islandGolf: "figure.golf"
        case .sandwich: "takeoutbag.and.cup.and.straw.fill"
        case .pathfinder: "arrow.triangle.turn.up.right.diamond.fill"
        case .piano: "pianokeys"
        case .flashCount: "sparkles"
        case .gridMemory: "square.grid.4x3.fill"
        case .ski: "figure.skiing.downhill"
        }
    }

}
