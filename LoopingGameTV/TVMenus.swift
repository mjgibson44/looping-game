import SwiftUI

/// The first screen: Solo (the phone's four modes, best scores kept) or Multiplayer (everyone at once).
struct TVHomeView: View {
    let host: TVHost

    var body: some View {
        VStack(spacing: 50) {
            BrandMark(animatesEntrance: true)
                .frame(width: 420, height: 250)
            Text("Two Thumbs Up")
                .font(.system(size: 90, weight: .heavy, design: .rounded))
            HStack(spacing: 50) {
                TVMenuButton(symbol: "person.fill", title: "Solo", detail: "Beat your best", width: 540) {
                    host.show(.soloMenu)
                }
                TVMenuButton(symbol: "person.3.fill", title: "Multiplayer", detail: "Up to \(TVHost.maxPlayers) at once", width: 540) {
                    host.show(.lobby)
                }
                TVMenuButton(symbol: "target", title: "Practice", detail: "Any game, any tier", width: 540) {
                    host.show(.practiceMenu)
                }
            }
        }
    }
}

/// Solo: the four modes, each with this TV's best.
struct TVSoloMenuView: View {
    let host: TVHost

    var body: some View {
        VStack(alignment: .leading, spacing: 40) {
            Text("Solo")
                .font(.system(size: 80, weight: .heavy, design: .rounded))
            LazyVGrid(columns: [GridItem(.fixed(640), spacing: 50), GridItem(.fixed(640), spacing: 50)], spacing: 50) {
                ForEach(RunMode.all) { mode in
                    TVMenuButton(symbol: mode.style.symbol, title: mode.title,
                                 detail: "Best \(HighScoreStore.best(for: mode))") {
                        host.startSolo(mode)
                    }
                }
            }
            Text("Play with the Siri Remote, a game controller, or a phone (Multiplayer › Play on TV on the iPhone).")
                .font(.system(size: 30, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.mutedInk)
        }
        .onExitCommand { host.show(.home) }
    }
}

/// A big card button that grows when the Siri Remote focuses it.
struct TVMenuButton: View {
    let symbol: String
    let title: String
    let detail: String
    var width: CGFloat = 640
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 28) {
                Image(systemName: symbol)
                    .font(.system(size: 54, weight: .bold))
                    .frame(width: 80)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.system(size: 50, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(detail)
                        .font(.system(size: 30, weight: .semibold, design: .rounded))
                        .opacity(0.75)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 40)
            .frame(width: width, height: 170)
        }
        .buttonStyle(TVCardButtonStyle())
    }
}

/// Paper card at rest; the brand vermillion, a little larger, when focused.
struct TVCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TVCardBody(configuration: configuration)
    }

    private struct TVCardBody: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .foregroundStyle(isFocused ? Theme.background : Theme.ink)
                .background(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(isFocused ? Theme.accent : Theme.surface)
                )
                .scaleEffect(configuration.isPressed ? 0.97 : isFocused ? 1.06 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isFocused)
        }
    }
}

extension View {
    /// The Siri Remote's Back (Menu) button runs `action` instead of leaving the app. A screen with
    /// nothing to focus takes focus itself, so the press reaches it.
    func tvBack(_ action: @escaping () -> Void) -> some View {
        modifier(TVBackModifier(action: action))
    }
}

/// Holds the focus while a game is on, from the moment it appears, so the remote's first press
/// isn't spent finding something to focus.
private struct TVBackModifier: ViewModifier {
    let action: () -> Void
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .defaultFocus($isFocused, true)
            .onExitCommand(perform: action)
            .onAppear { isFocused = true }
    }
}
