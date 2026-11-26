import SwiftUI

/// Standard layout for every mini game: a short headline, then the game.
///
/// The headline sits at the top by default. When the game marks the part the player works with
/// using `.miniGamePlayArea()` and that part is lower down (a grid centred in a tall space), the
/// headline moves down to sit just above it, so the instruction is next to the action.
struct MiniGameScaffold<Content: View>: View {
    let headline: Text
    /// Identifies the headline's wording, so a change can fade between them.
    let headlineKey: String
    var content: Content

    init(headline: String, @ViewBuilder content: () -> Content) {
        self.headline = Text(headline)
        self.headlineKey = headline
        self.content = content()
    }

    /// A headline built from `Text`, so it can draw a symbol inline (Flash Count's orange star).
    init(headline: Text, key: String, @ViewBuilder content: () -> Content) {
        self.headline = headline
        self.headlineKey = key
        self.content = content()
    }

    @State private var headlineHeight: CGFloat = 0
    private static var gap: CGFloat { 12 }

    var body: some View {
        VStack(spacing: Self.gap) {
            // Reserves the headline's space at the top; the visible copy is drawn in the overlay.
            title
                .hidden()
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { headlineHeight = $0 }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .overlayPreferenceValue(MiniGamePlayAreaKey.self, alignment: .top) { anchor in
            GeometryReader { proxy in
                let playTop = anchor.map { proxy[$0].minY } ?? 0
                title
                    .offset(y: max(0, playTop - Self.gap - headlineHeight))
                    .animation(.easeOut(duration: 0.2), value: playTop)
            }
            .allowsHitTesting(false)
        }
        .padding(.horizontal, MiniGameLayout.sideInset)
        .padding(.bottom, 12)
    }

    private var title: some View {
        headline
            .font(.system(.title2, design: .rounded).weight(.heavy))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .contentTransition(.opacity)
            .animation(.default, value: headlineKey)
    }
}

enum MiniGameLayout {
    /// The scaffold's gap at each side of the screen.
    static let sideInset: CGFloat = 16
}

private struct MiniGamePlayAreaKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

extension View {
    /// Marks the top of what the player looks at and touches (the grid, the board, the first row
    /// of the cluster) so `MiniGameScaffold` can put the headline right above it. Mark one view only:
    /// the topmost part of the cluster the headline belongs to.
    func miniGamePlayArea() -> some View {
        anchorPreference(key: MiniGamePlayAreaKey.self, value: .bounds) { $0 }
    }

    /// Lets a board reach the sides of the screen, through the scaffold's side gaps. Put it after
    /// the board's `aspectRatio` (so the board scales up to the full width) and after any
    /// `.clipped()` (a clip after it would cut the board back to the gaps).
    func miniGameEdgeToEdge() -> some View {
        padding(.horizontal, -MiniGameLayout.sideInset)
    }
}
