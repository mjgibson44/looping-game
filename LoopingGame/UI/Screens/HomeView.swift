import SwiftUI

struct HomeView: View {
    let onPlay: (RunMode) -> Void
    let onDuel: (DuelConnection, DuelSettings) -> Void
    let onPractice: () -> Void

    @State private var soundOn = Sound.isEnabled
    @State private var lastMode = RunModeStore.last
    @State private var bests: [RunMode: Int] = [:]
    @State private var showsLeaderboard = false
    @State private var showsStats = false
    @State private var showsSetup = false
    @State private var showsDuelSetup = false

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top) {
                wordmark
                Spacer()
                HStack(spacing: 2) {
                    iconButton(soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill", label: soundOn ? "Sound on" : "Sound off") {
                        soundOn.toggle()
                        Sound.isEnabled = soundOn
                        Haptics.tap()
                    }
                    iconButton("chart.bar.fill", label: "Stats") { showsStats = true }
                    iconButton("trophy.fill", label: "Leaderboard") { showsLeaderboard = true }
                }
                .padding(.trailing, -10)
            }
            .padding(.top, 12)

            Spacer(minLength: 8)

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
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.ink))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)

            HStack(spacing: 12) {
                secondaryButton("Duel") { showsDuelSetup = true }
                secondaryButton("Practice", action: onPractice)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .onAppear {
            lastMode = RunModeStore.last
            bests = Dictionary(uniqueKeysWithValues: RunMode.all.map { ($0, HighScoreStore.best(for: $0)) })
        }
        .sheet(isPresented: $showsLeaderboard) { LeaderboardView(mode: lastMode) }
        .sheet(isPresented: $showsStats) { StatsView() }
        .sheet(isPresented: $showsDuelSetup) {
            DuelSetupView { connection, settings in
                showsDuelSetup = false
                onDuel(connection, settings)
            }
        }
        .sheet(isPresented: $showsSetup) {
            RunSetupView { mode in
                showsSetup = false
                onPlay(mode)
            }
        }
    }

    /// The name over a part-drained time bar, the game's clock.
    private var wordmark: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: -12) {
                Text("Tiny")
                Text("Trials")
            }
            .font(.system(size: 52, weight: .heavy, design: .rounded))
            .fixedSize()
            Capsule()
                .fill(Theme.surfaceStrong)
                .frame(width: 168, height: 12)
                .overlay(alignment: .leading) {
                    Capsule().fill(Theme.highlight).frame(width: 104)
                }
        }
        .accessibilityElement()
        .accessibilityLabel("Tiny Trials")
        .accessibilityAddTraits(.isHeader)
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
