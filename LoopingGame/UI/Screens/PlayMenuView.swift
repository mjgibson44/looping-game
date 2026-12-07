import SwiftUI

/// What the home screen's Play button opens, full screen: Solo, Daily challenge, Multiplayer and
/// Practice. Each of the first three opens its own page in place, with a back button; the X in the
/// top right closes the whole thing.
struct PlayMenuView: View {
    let onPlay: (RunMode) -> Void
    let onDaily: (DailyChallenge) -> Void
    let onDuel: (DuelConnection, DuelSettings) -> Void
    let onParty: (PartyLaunch) -> Void
    let onPractice: () -> Void
    let onClose: () -> Void

    private enum Page { case root, solo, daily, multiplayer }

    @State private var page = Page.root
    private let day = DailyDay.today

    /// Tries left today across both daily challenges.
    private var dailyTries: Int {
        DailyKind.allCases.reduce(0) { $0 + DailyStore.triesLeft(DailyChallenge(kind: $1, day: day)) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                CloseButton(action: onClose)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            switch page {
            case .root: root
            case .solo: scrolling { solo }
            case .daily: scrolling { daily }
            case .multiplayer:
                MultiplayerView(onDuel: onDuel, onParty: onParty) { page = .root }
            }
        }
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.background.ignoresSafeArea())
    }

    // MARK: - Pages

    /// The four ways to play, as big tiles sharing the screen's height.
    private var root: some View {
        VStack(spacing: 14) {
            Text("Play")
                .font(.system(size: 40, weight: .heavy, design: .rounded))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 4)
            tile("Solo", detail: "Classic or Expert, Timed or Lives", symbol: "person.fill") { page = .solo }
            tile("Daily challenge", detail: "Two new runs every day", symbol: "calendar", dot: dailyTries > 0) {
                page = .daily
            }
            tile("Multiplayer", detail: "Party or Duel", symbol: "person.3.fill") { page = .multiplayer }
            tile("Practice", detail: "Any game, any tier", symbol: "dumbbell.fill", action: onPractice)
        }
        .padding(.horizontal, 24)
        .padding(.top, 4)
        .padding(.bottom, 24)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var solo: some View {
        header("Solo")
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
    }

    @ViewBuilder
    private var daily: some View {
        header("Daily challenge")
        Text("The same games in the same order for everyone. \(DailyChallenge.triesPerDay) tries each, your best one counts.")
            .font(.subheadline)
            .foregroundStyle(Theme.mutedInk)
            .fixedSize(horizontal: false, vertical: true)
        ForEach(DailyKind.allCases) { kind in
            DailyRow(challenge: DailyChallenge(kind: kind, day: day)) { challenge in
                // The try is used when the run starts, so backing out of it doesn't give it back.
                guard DailyStore.beginTry(challenge) else { return }
                onDaily(challenge)
            }
        }
        Text("New games at midnight")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.mutedInk)
            .frame(maxWidth: .infinity)
    }

    // MARK: - Pieces

    private func scrolling<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) { content() }
                .padding(.horizontal, 24)
                .padding(.top, 4)
                .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// A page's back button and title.
    private func header(_ title: String) -> some View {
        HStack(spacing: 10) {
            Button { page = .root } label: {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.surface))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            Text(title)
                .font(.system(.title3, design: .rounded).weight(.heavy))
            Spacer()
        }
        .padding(.bottom, 4)
    }

    /// One of the four ways to play: a big card that grows to share the screen with the others.
    /// The dot says there's something to play there today.
    private func tile(_ title: String, detail: String, symbol: String, dot: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: symbol)
                    .font(.title.weight(.bold))
                    .frame(width: 44)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(title.uppercased())
                            .font(.system(.title2, design: .rounded).weight(.heavy))
                        if dot {
                            Circle().fill(Theme.highlight).frame(width: 9, height: 9)
                        }
                    }
                    Text(detail)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.mutedInk)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(Theme.mutedInk)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: 84, maxHeight: 140)
            .background(RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous).fill(Theme.surface))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(dot ? "\(title), \(dailyTries) tries left today" : title)
    }
}
