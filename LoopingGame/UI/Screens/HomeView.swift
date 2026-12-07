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
    @State private var showsSetup = false
    @State private var showsMultiplayer = false
    @State private var showsDaily = false
    /// Tries left today across both daily challenges.
    @State private var dailyTries = 0

    var body: some View {
        VStack(spacing: 12) {
            // The logo sits in the middle of the space above the cards, and runs the full width of the
            // screen so its hands can fly in from the sides.
            Spacer(minLength: 0)
            BrandMark(animatesEntrance: true)
                .frame(minHeight: 96, maxHeight: 150)
                .padding(.horizontal, -24)
            Spacer(minLength: 0)

            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                ForEach(RunDifficulty.allCases) { difficulty in
                    GridRow {
                        ForEach(RunStyle.allCases) { style in
                            scoreCard(RunMode(style: style, difficulty: difficulty))
                        }
                    }
                }
            }

            Button { showsSetup = true } label: {
                Text("Play")
                    .font(.system(.title, design: .rounded).weight(.heavy))
                    .foregroundStyle(Theme.background)
                    .frame(maxWidth: .infinity, minHeight: 68)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.accent))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)

            dailyButton

            HStack(spacing: 12) {
                secondaryButton("Multiplayer") { showsMultiplayer = true }
                secondaryButton("Practice", action: onPractice)
            }

            iconButtons(spacing: 28)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .onAppear {
            lastMode = RunModeStore.last
            bests = Dictionary(uniqueKeysWithValues: RunMode.all.map { ($0, HighScoreStore.best(for: $0)) })
            dailyTries = DailyKind.allCases.reduce(0) { $0 + DailyStore.triesLeft(DailyChallenge(kind: $1)) }
        }
        .sheet(isPresented: $showsDaily) {
            DailySetupView { challenge in
                showsDaily = false
                onDaily(challenge)
            }
        }
        .sheet(isPresented: $showsLeaderboard) { LeaderboardView(mode: lastMode) }
        .sheet(isPresented: $showsStats) { StatsView() }
        .sheet(isPresented: $showsMultiplayer) {
            MultiplayerView(onDuel: { connection, settings in
                showsMultiplayer = false
                onDuel(connection, settings)
            }, onParty: { launch in
                showsMultiplayer = false
                onParty(launch)
            })
        }
        .sheet(isPresented: $showsSetup) {
            RunSetupView { mode in
                showsSetup = false
                onPlay(mode)
            }
        }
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

    /// A mode's best score: its style's symbol, its difficulty and the number.
    private func scoreCard(_ mode: RunMode) -> some View {
        let best = bests[mode] ?? 0
        return VStack(alignment: .leading, spacing: 0) {
            Label(mode.difficulty.title, systemImage: mode.style.symbol)
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
            Spacer(minLength: 4)
            Text(best > 0 ? "\(best)" : "–")
                .font(.system(size: 44, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(best == 0 ? Theme.surfaceStrong : best == topBest ? Theme.highlight : Theme.ink)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 104, maxHeight: 132, alignment: .leading)
        .card(cornerRadius: 18)
        .accessibilityElement()
        .accessibilityLabel("\(mode.title), best \(best)")
    }

    /// Opens today's two challenges. The dot says there are tries left to play.
    private var dailyButton: some View {
        Button { showsDaily = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "calendar")
                Text("Daily challenge")
                if dailyTries > 0 {
                    Circle().fill(Theme.highlight).frame(width: 8, height: 8)
                }
            }
            .font(.system(.headline, design: .rounded).weight(.heavy))
            .frame(maxWidth: .infinity, minHeight: 50)
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(dailyTries > 0 ? "Daily challenge, \(dailyTries) tries left today" : "Daily challenge, played")
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(.headline, design: .rounded).weight(.heavy))
                .frame(maxWidth: .infinity, minHeight: 50)
                .card()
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
