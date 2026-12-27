import SwiftUI

/// Play mini games with no time bank: one game at a chosen tier. Or High score: one game over and
/// over on the Timed clock, a tier harder every 3 wins, with a best score for each game. Used for
/// learning games, testing and tuning. One game is always free; a High score run costs a free play.
struct PracticeView: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case one = "One game"
        case highScore = "High score"
        var id: String { rawValue }
    }

    /// The rules a mode plays a game with. Practice always plays the Timed rules; debug builds can
    /// open a game with another set (`-rules`) to try the Lives and Points versions.
    enum Rules: String, CaseIterable, Identifiable {
        case standard = "Timed"
        case lives = "Lives"
        case livesExpert = "Lives Expert"
        case points = "Points"
        var id: String { rawValue }

        var rules: MiniGameRules {
            switch self {
            case .standard: .standard
            case .lives: MiniGameRules(bonuses: false)
            case .livesExpert: MiniGameRules(bonuses: false, hardcore: true, expert: true)
            case .points: MiniGameRules(bonuses: false, scored: true)
            }
        }
    }

    let onExit: () -> Void
    @State private var mode = Mode.one
    /// The tier for "One game", 1...12. Past 6 the game keeps its tier 6 settings and runs faster
    /// (`RunLevel`).
    @State private var tier: Int
    /// The rules for "One game": Timed, unless a debug launch asked for others.
    private let rules: Rules
    @State private var selected: MiniGameID?
    /// The game being played in High score.
    @State private var highScoreGame: MiniGameID?
    /// Each game's High score best, read again whenever a High score run closes.
    @State private var bests = PracticeView.loadBests()
    @State private var unlock: UnlockReason?

    init(onExit: @escaping () -> Void, initialTier: Tier = .one, initialGame: MiniGameID? = nil,
         initialRules: Rules = .standard) {
        self.onExit = onExit
        _tier = State(initialValue: initialTier.rawValue)
        rules = initialRules
        _selected = State(initialValue: initialGame)
    }

    var body: some View {
        NavigationStack {
            List {
                Group {
                Section {
                    Picker("Mode", selection: $mode.animation()) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                switch mode {
                case .one:
                    Section("Tier") {
                        Picker("Tier", selection: $tier) {
                            ForEach(Self.levels, id: \.self) { level in
                                Text("\(level)").tag(level)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                case .highScore:
                    Section {
                        EmptyView()
                    } footer: {
                        Text("Play one game over and over on the clock. Every \(HighScorePractice.winsPerTier) wins it gets a tier harder.")
                    }
                }
                Section {
                    ForEach(MiniGameRegistry.all) { game in
                        gameRow(game)
                    }
                } header: {
                    Text("Games")
                }
                            }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Practice")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton(action: onExit)
                }
            }
        }
        // Full-screen covers rather than a push, so in-game drags can't trigger swipe-back.
        .fullScreenCover(item: $selected) { id in
            NavigationStack {
                PracticeGameView(descriptor: MiniGameRegistry.descriptor(for: id),
                                 level: RunLevel(tier), rules: rules.rules)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            CloseButton { selected = nil }
                        }
                    }
            }
            .defersSystemGestures(on: .bottom)
        }
        .sheet(item: $unlock) { UnlockView(reason: $0) }
        .fullScreenCover(item: $highScoreGame, onDismiss: { bests = Self.loadBests() }) { game in
            RunView(config: .highScore(game), onExit: { highScoreGame = nil })
                .foregroundStyle(Theme.ink)
                .statusBarHidden()
                .defersSystemGestures(on: .bottom)
        }
    }

    private static func loadBests() -> [MiniGameID: Int] {
        Dictionary(uniqueKeysWithValues: MiniGameID.allCases.map { ($0, PracticeBestStore.best(for: $0)) })
    }

    /// Every tier Practice offers: the 6 tiers, then the faster levels 7...12.
    static let levels = Array(1...RunLevel.top)

    private func gameRow(_ game: MiniGameDescriptor) -> some View {
        Button {
            switch mode {
            case .one:
                selected = game.id
            case .highScore:
                // A High score run costs a free play, like a Solo run.
                if PlayStore.shared.spendPlay() {
                    highScoreGame = game.id
                } else {
                    unlock = .outOfPlays
                }
            }
        } label: {
            HStack(spacing: 12) {
                Label {
                    Text(game.title)
                } icon: {
                    Image(systemName: game.id.symbol)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 28, height: 28)
                }
                Spacer()
                if mode == .highScore {
                    let best = bests[game.id] ?? 0
                    Text(best > 0 ? "\(best)" : "–")
                        .font(.system(.headline, design: .rounded).weight(.heavy))
                        .monospacedDigit()
                        .foregroundStyle(best > 0 ? Theme.ink : Theme.mutedInk)
                        .accessibilityLabel(best > 0 ? "Best \(best)" : "No best yet")
                }
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(Theme.ink)
    }
}

private struct PracticeGameView: View {
    let descriptor: MiniGameDescriptor
    /// Past tier 6 the game keeps its tier 6 settings and runs faster.
    let level: RunLevel
    var rules = MiniGameRules.standard

    @State private var attempt = 0
    @State private var seed = UInt64.random(in: .min ... .max)
    @State private var result: MiniGameResult?
    @State private var penalties: TimeInterval = 0
    @State private var bonuses: TimeInterval = 0
    /// Points: the quality the game reported.
    @State private var quality: Double?

    var body: some View {
        ZStack {
            if let result {
                VStack(spacing: 24) {
                    ResultCard(result: result, delta: result == .success ? level.reward(descriptor.reward) : -level.failurePenalty,
                               summary: .init(gameBonus: result == .success ? bonuses : 0))
                    Text("Seed \(String(seed, radix: 16))")
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.mutedInk)
                    HStack {
                        Button("Same puzzle") { restart(newSeed: false) }
                            .buttonStyle(SecondaryButtonStyle())
                        Button("Next") { restart(newSeed: true) }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                }
            } else {
                descriptor.makeView(context)
                    .id(attempt)
                    .environment(\.gameSpeed, level.speed)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppBackground())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(descriptor.title).font(.headline)
                    Text(captionText)
                        .font(.caption)
                        .foregroundStyle(Theme.mutedInk)
                }
            }
            if bonuses > 0 || penalties > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 8) {
                        if bonuses > 0 {
                            Text(String(format: "+%.0fs", bonuses))
                                .foregroundStyle(Theme.success)
                        }
                        if penalties > 0 {
                            Text(String(format: "−%.0fs", penalties))
                                .foregroundStyle(Theme.failure)
                        }
                    }
                    .font(.headline.monospacedDigit())
                }
            }
        }
    }

    private var captionText: String {
        if rules.scored, let quality { return "Tier \(level.number) · Quality \(Int((quality * 100).rounded()))%" }
        return "Tier \(level.number)"
    }

    private var context: MiniGameContext {
        let attempt = attempt
        return MiniGameContext(
            difficulty: level.tier.difficulty,
            seed: seed,
            finish: { outcome in
                guard self.attempt == attempt, self.result == nil else { return }
                outcome == .success ? Haptics.success() : Haptics.failure()
                self.result = outcome
            },
            penalize: { seconds in
                guard self.attempt == attempt else { return }
                Haptics.warning()
                self.penalties += seconds
            },
            bonus: { seconds in
                guard self.attempt == attempt, self.result == nil, seconds > 0 else { return }
                Sound.play(.bonus)
                self.bonuses += seconds
            },
            rules: rules,
            score: { quality in
                guard self.attempt == attempt else { return }
                self.quality = quality
            }
        )
    }

    private func restart(newSeed: Bool) {
        if newSeed { seed = UInt64.random(in: .min ... .max) }
        penalties = 0
        bonuses = 0
        quality = nil
        result = nil
        attempt += 1
    }
}
