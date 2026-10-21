import SwiftUI

/// Play mini games with no time bank: one game at a chosen tier, or a mix of several games and
/// tiers back to back. Used for learning games, testing and tuning.
struct PracticeView: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case one = "One game"
        case several = "Several games"
        var id: String { rawValue }
    }

    /// The rules a mode plays a game with, for trying the Lives and Infinite versions.
    enum Rules: String, CaseIterable, Identifiable {
        case standard = "Timed"
        case lives = "Lives"
        case livesExpert = "Lives Expert"
        case infinite = "Infinite"
        case points = "Points"
        var id: String { rawValue }

        var rules: MiniGameRules {
            switch self {
            case .standard: .standard
            case .lives: MiniGameRules(bonuses: false)
            case .livesExpert: MiniGameRules(bonuses: false, hardcore: true, expert: true)
            case .infinite: MiniGameRules(bonuses: false, infinite: true)
            case .points: MiniGameRules(bonuses: false, scored: true)
            }
        }
    }

    let onExit: () -> Void
    @State private var mode = Mode.one
    /// The tier for "One game".
    @State private var tier: Tier
    /// The rules for "One game".
    @State private var rules: Rules
    /// The tiers to mix in "Several games".
    @State private var tiers: Set<Tier>
    /// The games ticked in "Several games".
    @State private var picked: Set<MiniGameID> = []
    @State private var selected: MiniGameID?
    @State private var plan: PracticePlan?

    init(onExit: @escaping () -> Void, initialTier: Tier = .one, initialGame: MiniGameID? = nil,
         initialRules: Rules = .standard) {
        self.onExit = onExit
        _tier = State(initialValue: initialTier)
        _rules = State(initialValue: initialRules)
        _tiers = State(initialValue: [initialTier])
        _selected = State(initialValue: initialGame)
    }

    private var canStart: Bool { mode == .several && !picked.isEmpty && !tiers.isEmpty }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Mode", selection: $mode.animation()) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                switch mode {
                case .one:
                    Section("Rules") {
                        Picker("Rules", selection: $rules.animation()) {
                            ForEach(Rules.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                    if rules != .infinite {
                        Section("Tier") {
                            Picker("Tier", selection: $tier) {
                                ForEach(Tier.allCases) { tier in
                                    Text("\(tier.rawValue)").tag(tier)
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                    }
                case .several:
                    Section {
                        tierToggles
                    } header: {
                        Text("Tiers")
                    } footer: {
                        Text("Every game is played at the lowest tier, then every game at the next tier, and so on.")
                    }
                }
                ForEach(GamePack.groups) { pack in
                    let games = MiniGameRegistry.all.filter { $0.id.pack == pack }
                    Section {
                        ForEach(games) { game in
                            gameRow(game)
                        }
                    } header: {
                        packHeader(pack, games: games.map(\.id))
                    }
                }
            }
            .navigationTitle("Practice")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done", action: onExit)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if canStart {
                    Button {
                        plan = PracticePlan(games: MiniGameRegistry.all.map(\.id).filter(picked.contains),
                                            tiers: Tier.allCases.filter(tiers.contains))
                    } label: {
                        Label("Start Practice", systemImage: "play.fill")
                            .font(.system(.title3, design: .rounded).weight(.heavy))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(
                                RoundedRectangle(cornerRadius: Theme.cornerRadius, style: .continuous)
                                    .fill(Theme.accent)
                            )
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.bar)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.2), value: canStart)
        }
        // Full-screen covers rather than a push, so in-game drags can't trigger swipe-back.
        .fullScreenCover(item: $selected) { id in
            NavigationStack {
                PracticeGameView(descriptor: MiniGameRegistry.descriptor(for: id),
                                 tier: rules == .infinite ? InfiniteRamp.startTier : tier, rules: rules.rules)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { selected = nil }
                        }
                    }
            }
            .defersSystemGestures(on: .bottom)
        }
        .fullScreenCover(item: $plan) { plan in
            NavigationStack {
                PracticeSessionView(plan: plan)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { self.plan = nil }
                        }
                    }
            }
            .defersSystemGestures(on: .bottom)
        }
    }

    /// One capsule per tier; any number can be on, but not none.
    private var tierToggles: some View {
        HStack(spacing: 8) {
            ForEach(Tier.allCases) { tier in
                let isOn = tiers.contains(tier)
                Button {
                    if isOn {
                        if tiers.count > 1 { tiers.remove(tier) }
                    } else {
                        tiers.insert(tier)
                    }
                } label: {
                    Text("\(tier.rawValue)")
                        .font(.system(.headline, design: .rounded).weight(.bold))
                        .foregroundStyle(isOn ? .white : Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(Capsule().fill(isOn ? Theme.accent : Theme.surfaceStrong))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Tier \(tier.rawValue)")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    /// The pack's name; in "Several games" also how many of its games are ticked, and a button to
    /// tick or clear them all.
    private func packHeader(_ pack: GamePack, games: [MiniGameID]) -> some View {
        HStack {
            Label(pack.title, systemImage: pack.symbol)
            if mode == .several {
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
            case .several:
                if isPicked { picked.remove(game.id) } else { picked.insert(game.id) }
            }
        } label: {
            HStack(spacing: 12) {
                if mode == .several {
                    Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isPicked ? Theme.accent : Theme.mutedInk)
                }
                Label {
                    Text(game.title)
                } icon: {
                    Image(systemName: game.id.symbol)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.accent))
                }
                Spacer()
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
    let tiers: [Tier]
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
            tier: tier,
            caption: played == 0 ? "Tier \(tier.rawValue)" : "Tier \(tier.rawValue) · \(wins) of \(played) won",
            nextTitle: "Next game",
            onResult: { result in
                played += 1
                if result == .success { wins += 1 }
            },
            onNext: next
        )
        .id(round)
    }

    private var tier: Tier { plan.tiers[tierIndex] }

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
    let tier: Tier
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
    /// Infinite: the score the game last reported.
    @State private var progress = 0
    /// Points: the quality the game reported.
    @State private var quality: Double?

    var body: some View {
        ZStack {
            if let result {
                VStack(spacing: 24) {
                    ResultCard(result: result, delta: result == .success ? tier.reward(descriptor.reward) : -tier.failurePenalty,
                               summary: .init(gameBonus: result == .success ? bonuses : 0))
                    Text("Seed \(String(seed, radix: 16))")
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.mutedInk)
                    HStack {
                        Button("Same puzzle") { restart(newSeed: false) }
                            .buttonStyle(.bordered)
                        Button(nextTitle) {
                            if let onNext { onNext() } else { restart(newSeed: true) }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .controlSize(.large)
                }
            } else {
                descriptor.makeView(context)
                    .id(attempt)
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
        if rules.infinite { return "Infinite · \(progress)" }
        if rules.scored, let quality { return "Tier \(tier.rawValue) · Quality \(Int((quality * 100).rounded()))%" }
        return "Tier \(tier.rawValue)"
    }

    private var context: MiniGameContext {
        let attempt = attempt
        return MiniGameContext(
            difficulty: tier.difficulty,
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
            progress: { score in
                guard self.attempt == attempt else { return }
                self.progress = score
            },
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
        progress = 0
        quality = nil
        result = nil
        attempt += 1
    }
}
