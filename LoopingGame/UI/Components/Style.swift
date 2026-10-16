import SwiftUI

// Shared visual language: a soft gradient backdrop, raised cards, and a colour and symbol for
// every game. Still only shapes, text and SF Symbols.

/// The app-wide backdrop: a gentle vertical gradient with two blurred colour glows.
struct AppBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.accent.opacity(0.10), Theme.background, Color.purple.opacity(0.08)],
                startPoint: .top, endPoint: .bottom
            )
            GeometryReader { proxy in
                let side = max(proxy.size.width, proxy.size.height)
                Circle()
                    .fill(Theme.accent.opacity(0.16))
                    .frame(width: side * 0.7)
                    .blur(radius: 90)
                    .offset(x: -side * 0.25, y: -side * 0.2)
                Circle()
                    .fill(Color.pink.opacity(0.12))
                    .frame(width: side * 0.6)
                    .blur(radius: 90)
                    .offset(x: proxy.size.width - side * 0.3, y: proxy.size.height - side * 0.35)
            }
        }
        .background(Theme.background)
        .ignoresSafeArea()
    }
}

extension View {
    /// A raised surface: the theme's surface colour, a hairline highlight and a soft shadow.
    func card(cornerRadius: CGFloat = Theme.cornerRadius) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Theme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(.white.opacity(0.35), lineWidth: 1)
                        .blendMode(.overlay)
                )
                .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
        )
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

    /// The game's colour, cycling through a lively palette.
    var tint: Color {
        let palette: [Color] = [.blue, .purple, .pink, .orange, .teal, .indigo, .green, .red, .mint, .cyan]
        let index = MiniGameID.allCases.firstIndex(of: self) ?? 0
        return palette[index % palette.count]
    }
}
