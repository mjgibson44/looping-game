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

/// The main action on a screen: ink fill, like the home screen's Play button.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Content(configuration: configuration)
    }

    private struct Content: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(.headline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.background)
                .padding(.horizontal, 18)
                .frame(minHeight: 48)
                .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.ink))
                .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.35)
        }
    }
}

/// Any other action: a flat card.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded).weight(.heavy))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.surface))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// A round close button for screens that cover the page (Stats, Practice).
struct CloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Theme.ink)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Theme.surface))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }
}

/// The brand's time bar: a thick track with a fill. The run's clock and its progress pips share it.
struct BrandBar: View {
    /// 0...1.
    let fraction: Double
    var fill: Color = Theme.highlight
    var track: Color = Theme.surfaceStrong

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(fill).frame(width: proxy.size.width * max(0, min(1, fraction)))
            }
        }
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
        case .bricks: "rectangle.split.3x3.fill"
        case .unscramble: "textformat.abc"
        case .flutter: "bird.fill"
        case .echo: "square.grid.2x2.fill"
        case .beatTap: "music.note"
        case .ledges: "stairs"
        case .deer: "car.side.fill"
        case .innerClock: "stopwatch.fill"
        case .flurry: "wind"
        case .keepCount: "metronome.fill"
        }
    }

}
