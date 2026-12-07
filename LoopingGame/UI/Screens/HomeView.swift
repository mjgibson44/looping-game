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
    /// Tries left today across both daily challenges.
    private var dailyTries: Int {
        dailies.values.reduce(0) { $0 + max(0, DailyChallenge.triesPerDay - $1.tries) }
    }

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

            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                // Classic down the left and Expert down the right, a row for each style, to match the
                // dailies' row below.
                ForEach(RunStyle.allCases) { style in
                    GridRow {
                        ForEach(RunDifficulty.allCases) { difficulty in
                            scoreCard(RunMode(style: style, difficulty: difficulty))
                        }
                    }
                }
                // Today's two challenges: the best of the day's tries, and a pip for each try left.
                GridRow {
                    ForEach(DailyKind.allCases) { kind in
                        dailyCard(kind)
                    }
                }
            }

            // The four ways to play, in a 2x2 grid at the bottom. Solo is the main one, in the accent.
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    playButton("Solo", symbol: "person.fill", primary: true) { showsSolo = true }
                    playButton("Multiplayer", symbol: "person.3.fill") { showsMultiplayer = true }
                }
                GridRow {
                    playButton("Daily", symbol: "calendar", dot: dailyTries > 0) { showsDaily = true }
                        .accessibilityLabel(dailyTries > 0 ? "Daily challenge, \(dailyTries) tries left today" : "Daily challenge")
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

    /// A mode's best score: its style's symbol, its difficulty and the number.
    private func scoreCard(_ mode: RunMode) -> some View {
        let best = bests[mode] ?? 0
        return panel(best > 0 ? "\(best)" : "–",
                     color: best == 0 ? Theme.surfaceStrong : best == topBest ? Theme.highlight : Theme.ink) {
            Label(mode.difficulty.title, systemImage: mode.style.symbol)
        }
        .accessibilityElement()
        .accessibilityLabel("\(mode.title), best \(best)")
    }

    /// A daily challenge's best score today, and a pip for each try left.
    private func dailyCard(_ kind: DailyKind) -> some View {
        let record = dailies[kind] ?? DailyRecord(day: "")
        let left = max(0, DailyChallenge.triesPerDay - record.tries)
        return panel(record.tries > 0 ? "\(record.best)" : "–",
                     color: record.tries == 0 ? Theme.surfaceStrong : Theme.ink) {
            HStack(spacing: 6) {
                // The calendar tells these from the solo Classic and Expert panels above.
                Label(kind.title, systemImage: "calendar")
                Spacer(minLength: 0)
                HStack(spacing: 3) {
                    ForEach(0..<DailyChallenge.triesPerDay, id: \.self) { index in
                        Circle()
                            .fill(index < left ? Theme.highlight : Theme.surfaceStrong)
                            .frame(width: 7, height: 7)
                    }
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Daily \(kind.title) challenge, best today \(record.best), \(left) tries left")
    }

    /// One score panel: a caption over a big number. Six of them share the home screen, so they are
    /// compact.
    private func panel<Caption: View>(_ value: String, color: Color,
                                      @ViewBuilder caption: () -> Caption) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            caption()
                .font(.system(.footnote, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.mutedInk)
                .lineLimit(1)
            Spacer(minLength: 2)
            Text(value)
                .font(.system(size: 34, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 72, maxHeight: 100, alignment: .leading)
        .card(cornerRadius: 16)
    }

    /// One of the four ways to play: a symbol over a name. The primary one is filled with the accent;
    /// the dot says there's something to play there today.
    private func playButton(_ title: String, symbol: String, primary: Bool = false, dot: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.title2.weight(.bold))
                Text(title)
                    .font(.system(.title3, design: .rounded).weight(.heavy))
            }
            .foregroundStyle(primary ? Theme.background : Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(primary ? Theme.accent : Theme.surface))
            .overlay(alignment: .topTrailing) {
                if dot {
                    Circle().fill(Theme.highlight).frame(width: 10, height: 10).padding(12)
                }
            }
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
