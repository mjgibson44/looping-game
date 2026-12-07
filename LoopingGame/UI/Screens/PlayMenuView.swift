import SwiftUI

/// What the home screen's Play button opens: every way to play, in sections. Solo has the four run
/// modes with their bests, Daily today's two challenges with their tries, Multiplayer opens Party or
/// Duel in place, and Practice opens the practice screen.
struct PlayMenuView: View {
    let onPlay: (RunMode) -> Void
    let onDaily: (DailyChallenge) -> Void
    let onDuel: (DuelConnection, DuelSettings) -> Void
    let onParty: (PartyLaunch) -> Void
    let onPractice: () -> Void

    /// Set while Party or Duel is open in place of the menu.
    @State private var multiplayer: MultiplayerView.Step?
    private let day = DailyDay.today

    var body: some View {
        if let multiplayer {
            MultiplayerView(onDuel: onDuel, onParty: onParty, start: multiplayer) { self.multiplayer = nil }
        } else {
            menu
        }
    }

    private var menu: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                section("Solo")
                ForEach(RunMode.all) { mode in
                    MenuRow(symbol: mode.style.symbol, title: mode.title) {
                        RunModeStore.last = mode
                        onPlay(mode)
                    } trailing: {
                        Label("\(HighScoreStore.best(for: mode))", systemImage: "flame.fill")
                            .font(.system(.headline, design: .rounded).weight(.bold).monospacedDigit())
                            .foregroundStyle(Theme.highlight)
                    }
                    .accessibilityLabel("\(mode.title), best \(HighScoreStore.best(for: mode))")
                }

                section("Daily", detail: "New games at midnight")
                ForEach(DailyKind.allCases) { kind in
                    DailyRow(challenge: DailyChallenge(kind: kind, day: day)) { challenge in
                        // The try is used when the run starts, so backing out of it doesn't give it back.
                        guard DailyStore.beginTry(challenge) else { return }
                        onDaily(challenge)
                    }
                }

                section("Multiplayer")
                MenuRow(symbol: PartyFormat.freeForAll.symbol, title: "Party") {
                    multiplayer = .party
                } trailing: {
                    detail("2 to \(PartyRules.maxPlayers) players")
                }
                MenuRow(symbol: "person.2.fill", title: "Duel") {
                    multiplayer = .duel
                } trailing: {
                    detail("1 v 1")
                }

                section("Practice")
                MenuRow(symbol: "dumbbell.fill", title: "Practice", action: onPractice)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.background)
    }

    /// A section's name, with an optional note on the right.
    private func section(_ title: String, detail note: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(.subheadline, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.mutedInk)
                .textCase(.uppercase)
            Spacer()
            if let note {
                Text(note)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.mutedInk)
            }
        }
        .padding(.top, 8)
        .padding(.horizontal, 4)
        .accessibilityAddTraits(.isHeader)
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.mutedInk)
    }
}
