import SwiftUI

struct HomeView: View {
    let onPlay: (RunMode) -> Void
    let onDaily: (DailyChallenge) -> Void
    let onDuel: (DuelConnection, DuelSettings) -> Void
    let onParty: (PartyLaunch) -> Void
    let onPractice: () -> Void

    @State private var soundOn = Sound.isEnabled
    @State private var lastMode = RunModeStore.last
    @State private var bests: [RunMode: Int] = [:]
    @State private var showsLeaderboard = false
    @State private var showsStats = false
    @State private var showsSolo = false
    @State private var showsDaily = false
    @State private var showsMultiplayer = false
    /// Today's record for each daily challenge.
    @State private var dailies: [DailyKind: DailyRecord] = [:]
    @State private var store = PlayStore.shared

    var body: some View {
        VStack(spacing: 12) {
            // The logo sits in the middle of the space above the cards, and runs the full width of the
            // screen so its hands can fly in from the sides.
            // A little room above, so the sparks aren't cut off on a small screen.
            Spacer(minLength: 8)
            BrandMark(animatesEntrance: true)
                .frame(minHeight: 96, maxHeight: 150)
                .padding(.horizontal, -24)
            Spacer(minLength: 0)

            // Bests: a card for Classic and one for Expert, each with Timed and Lives, then one card for
            // today's four dailies.
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    ForEach(RunDifficulty.allCases) { difficulty in
                        bestsCard(difficulty)
                    }
                }
                dailyCard
            }

            // The four ways to play, in a 2x2 grid at the bottom, all in the accent.
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    playButton("Solo", symbol: "person.fill", detail: playsDetail) { showsSolo = true }
                    playButton("Multiplayer", symbol: "person.3.fill") { showsMultiplayer = true }
                }
                GridRow {
                    playButton("Daily", symbol: "calendar") { showsDaily = true }
                        .accessibilityLabel("Daily challenge")
                    playButton("Practice", symbol: "dumbbell.fill", action: onPractice)
                }
            }
            .padding(.top, 4)

            iconButtons(spacing: 28)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .onAppear {
            store.refresh()
            lastMode = RunModeStore.last
            bests = Dictionary(uniqueKeysWithValues: RunMode.all.map { ($0, HighScoreStore.best(for: $0)) })
            dailies = Dictionary(uniqueKeysWithValues: DailyKind.allCases.map {
                ($0, DailyStore.record(for: DailyChallenge(kind: $0)))
            })
        }
        .sheet(isPresented: $showsSolo) {
            RunSetupView { mode in
                showsSolo = false
                onPlay(mode)
            }
        }
        .sheet(isPresented: $showsDaily) {
            DailySetupView { challenge in
                showsDaily = false
                onDaily(challenge)
            }
        }
        .sheet(isPresented: $showsMultiplayer) {
            MultiplayerView(onDuel: { connection, settings in
                showsMultiplayer = false
                onDuel(connection, settings)
            }, onParty: { launch in
                showsMultiplayer = false
                onParty(launch)
            })
        }
        .sheet(isPresented: $showsLeaderboard) { LeaderboardView(mode: lastMode) }
        .sheet(isPresented: $showsStats) { StatsView() }
    }

    private var soundButton: some View {
        iconButton(soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill", label: soundOn ? "Sound on" : "Sound off") {
            soundOn.toggle()
            Sound.isEnabled = soundOn
            Haptics.tap()
        }
    }

    /// Sound, Stats and Leaderboard.
    private func iconButtons(spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            soundButton
            iconButton("chart.bar.fill", label: "Stats") { showsStats = true }
            iconButton("trophy.fill", label: "Leaderboard") { showsLeaderboard = true }
        }
    }

    /// The highest best across the four modes, shown in the highlight colour.
    private var topBest: Int { bests.values.max() ?? 0 }

    /// One difficulty's bests: its name, then a row each for Timed and Lives.
    private func bestsCard(_ difficulty: RunDifficulty) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            cardTitle(difficulty.title)
            ForEach(RunStyle.allCases) { style in
                let mode = RunMode(style: style, difficulty: difficulty)
                let best = bests[mode] ?? 0
                bestRow(style.title, symbol: style.symbol, value: best,
                        color: best == 0 ? Theme.surfaceStrong : best == topBest ? Theme.highlight : Theme.ink)
                .accessibilityElement()
                .accessibilityLabel("\(mode.title), best \(best)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(cornerRadius: 16)
    }

    /// Today's dailies side by side: each one's name and the day's score (a dash until it's played).
    private var dailyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            cardTitle("Daily #\(DailyDay.today.number)")
            HStack(alignment: .top, spacing: 4) {
                ForEach(DailyKind.allCases) { kind in
                    dailyTile(kind)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(cornerRadius: 16)
    }

    private func dailyTile(_ kind: DailyKind) -> some View {
        let record = dailies[kind] ?? DailyRecord(day: "")
        let played = record.tries > 0
        return VStack(spacing: 4) {
            Text(kind.shortTitle.uppercased())
                .font(.system(.caption2, design: .rounded).weight(.heavy))
                .foregroundStyle(Theme.mutedInk)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(played ? "\(record.best)" : "–")
                .font(.system(.title3, design: .rounded).weight(.heavy).monospacedDigit())
                .foregroundStyle(played ? Theme.ink : Theme.surfaceStrong)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Daily \(kind.title), \(played ? "scored \(record.best) today" : "not played yet")")
    }

    private func cardTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(.caption, design: .rounded).weight(.heavy))
            .foregroundStyle(Theme.mutedInk)
    }

    /// A line in a bests card: a symbol and name, and the number (a dash for none).
    private func bestRow(_ title: String, symbol: String, value: Int, color: Color) -> some View {
        HStack(spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value > 0 ? "\(value)" : "–")
                .font(.system(.title3, design: .rounded).weight(.heavy).monospacedDigit())
                .foregroundStyle(color)
        }
    }

    /// Free players see how many free plays are left under Solo; nothing once unlocked.
    private var playsDetail: String? {
        guard !store.isUnlocked else { return nil }
        return store.playsLeft == 1 ? "1 play left" : "\(store.playsLeft) plays left"
    }

    /// One of the four ways to play: a symbol over a name, on the accent. They share the spare height.
    private func playButton(_ title: String, symbol: String, detail: String? = nil,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.title2.weight(.bold))
                Text(title)
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                if let detail {
                    Text(detail)
                        .font(.system(.caption, design: .rounded).weight(.bold))
                        .opacity(0.8)
                        .padding(.top, -4)
                }
            }
            .foregroundStyle(Theme.background)
            .frame(maxWidth: .infinity, minHeight: 92, maxHeight: 130)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.accent))
        }
        .buttonStyle(.plain)
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
