import SwiftUI

/// Play mini games with no time bank: one game at a chosen tier, or a mix of several games and
/// tiers back to back. Or High score: one game over and over on the Timed clock, a tier harder
/// every 3 wins, with a best score for each game. Used for learning games, testing and tuning.
struct PracticeView: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case one = "One game"
        case several = "Several games"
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
    /// The tiers to mix in "Several games", 1...12.
    @State private var tiers: Set<Int>
    /// The games ticked in "Several games".
    @State private var picked: Set<MiniGameID> = []
    @State private var selected: MiniGameID?
    @State private var plan: PracticePlan?
    /// The game being played in High score.
    @State private var highScoreGame: MiniGameID?
    /// Each game's High score best, read again whenever a High score run closes.
    @State private var bests = PracticeView.loadBests()

    init(onExit: @escaping () -> Void, initialTier: Tier = .one, initialGame: MiniGameID? = nil,
         initialRules: Rules = .standard) {
        self.onExit = onExit
        _tier = State(initialValue: initialTier.rawValue)
        rules = initialRules
        _tiers = State(initialValue: [initialTier.rawValue])
        _selected = State(initialValue: initialGame)
    }

    private var canStart: Bool { mode == .several && !picked.isEmpty && !tiers.isEmpty }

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
                case .several:
                    Section {
                        tierToggles
                    } header: {
                        Text("Tiers")
                    } footer: {
                        Text("Every game is played at the lowest tier, then every game at the next tier, and so on.")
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
                    gamesHeader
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
            .safeAreaInset(edge: .bottom) {
                if canStart {
                    Button {
                        plan = PracticePlan(games: MiniGameRegistry.all.map(\.id).filter(picked.contains),
                                            tiers: Self.levels.filter(tiers.contains).map(RunLevel.init))
                    } label: {
                        Label("Start Practice", systemImage: "play.fill")
                            .font(.system(.title3, design: .rounded).weight(.heavy))
                            .foregroundStyle(Theme.background)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(
                                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                                    .fill(Theme.ink)
                            )
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Theme.background)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.2), value: canStart)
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
        .fullScreenCover(item: $highScoreGame, onDismiss: { bests = Self.loadBests() }) { game in
            RunView(config: .highScore(game), onExit: { highScoreGame = nil })
                .foregroundStyle(Theme.ink)
                .statusBarHidden()
                .defersSystemGestures(on: .bottom)
        }
        .fullScreenCover(item: $plan) { plan in
            NavigationStack {
                PracticeSessionView(plan: plan)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            CloseButton { self.plan = nil }
                        }
                    }
            }
            .defersSystemGestures(on: .bottom)
        }
    }

    private static func loadBests() -> [MiniGameID: Int] {
        Dictionary(uniqueKeysWithValues: MiniGameID.allCases.map { ($0, PracticeBestStore.best(for: $0)) })
    }

    /// Every tier Practice offers: the 6 tiers, then the faster levels 7...12.
    static let levels = Array(1...RunLevel.top)

    /// One capsule per tier, in two rows; any number can be on, but not none.
    private var tierToggles: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
            ForEach(Self.levels, id: \.self) { tier in
                let isOn = tiers.contains(tier)
                Button {
                    if isOn {
                        if tiers.count > 1 { tiers.remove(tier) }
                    } else {
                        tiers.insert(tier)
                    }
                } label: {
                    Text("\(tier)")
                        .font(.system(.headline, design: .rounded).weight(.bold))
                        .foregroundStyle(isOn ? Theme.background : Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(Capsule().fill(isOn ? Theme.ink : Theme.surfaceStrong))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Tier \(tier)")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    /// In "Several games" also how many games are ticked, and a button to tick or clear them all.
    private var gamesHeader: some View {
        HStack {
            Text("Games")
            if mode == .several {
                let games = MiniGameID.allCases
                let count = games.filter(picked.contains).count
                if count > 0 {
                    Text("\(count) of \(games.count)")
                }
                Spacer()
                Button(count == games.count ? "Clear" : "Select all") {
                    if count == games.count {
                        picked.subtract(games)
                    } else {
                        picked.formUnion(games)
                    }
                }
                .font(.footnote.weight(.semibold))
                .textCase(nil)
            }
        }
    }

    private func gameRow(_ game: MiniGameDescriptor) -> some View {
        let isPicked = picked.contains(game.id)
        return Button {
            switch mode {
            case .one:
                selected = game.id
            case .highScore:
                highScoreGame = game.id
            case .several:
                if isPicked { picked.remove(game.id) } else { picked.insert(game.id) }
            }
        } label: {
            HStack(spacing: 12) {
                if mode == .several {
                    Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isPicked ? Theme.ink : Theme.mutedInk)
                }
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
        .accessibilityAddTraits(mode == .several && isPicked ? .isSelected : [])
    }
}

/// The games and tiers chosen for a "Several games" practice.
struct PracticePlan: Identifiable {
    let id = UUID()
    let games: [MiniGameID]
    let tiers: [RunLevel]
}

/// Plays every chosen game once, in random order, at the lowest chosen tier, then every game again
/// at the next tier, and so on. After the highest tier it starts over at the lowest.
private struct PracticeSessionView: View {
    let plan: PracticePlan

    @State private var selector: GameSelector
    @State private var rng: SeededRNG
    @State private var game: MiniGameID
    /// Index into `plan.tiers` (which is sorted low to high).
    @State private var tierIndex = 0
    /// Games played at the current tier so far.
    @State private var playedAtTier = 1
    @State private var round = 0
    @State private var played = 0
    @State private var wins = 0

    init(plan: PracticePlan) {
        self.plan = plan
        var rng = SeededRNG(seed: UInt64.random(in: .min ... .max))
        var selector = GameSelector(pool: plan.games)
        _game = State(initialValue: selector.next(using: &rng))
        _selector = State(initialValue: selector)
        _rng = State(initialValue: rng)
    }

    var body: some View {
        PracticeGameView(
            descriptor: MiniGameRegistry.descriptor(for: game),
            level: tier,
            caption: played == 0 ? "Tier \(tier.number)" : "Tier \(tier.number) · \(wins) of \(played) won",
            nextTitle: "Next game",
            onResult: { result in
                played += 1
                if result == .success { wins += 1 }
            },
            onNext: next
        )
        .id(round)
    }

    private var tier: RunLevel { plan.tiers[tierIndex] }

    private func next() {
        // The selector starts a fresh cycle once every game has been played, which is when the
        // tier steps up.
        if playedAtTier >= plan.games.count {
            tierIndex = (tierIndex + 1) % plan.tiers.count
            playedAtTier = 0
        }
        game = selector.next(using: &rng)
        playedAtTier += 1
        round += 1
    }
}

private struct PracticeGameView: View {
    let descriptor: MiniGameDescriptor
    /// Past tier 6 the game keeps its tier 6 settings and runs faster.
    let level: RunLevel
    var rules = MiniGameRules.standard
    /// Shown under the title; defaults to the tier.
    var caption: String?
    var nextTitle = "Next"
    var onResult: ((MiniGameResult) -> Void)?
    /// Replaces "Next" (a new seed of the same game) when set.
    var onNext: (() -> Void)?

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
                        Button(nextTitle) {
                            if let onNext { onNext() } else { restart(newSeed: true) }
                        }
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
                    Text(caption ?? captionText)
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
                onResult?(outcome)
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
