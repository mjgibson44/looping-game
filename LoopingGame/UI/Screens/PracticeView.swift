import SwiftUI

/// Play any single mini game with no time bank. Used for testing and tuning.
struct PracticeView: View {
    let onExit: () -> Void
    @State private var tier: Tier
    @State private var selected: MiniGameID?

    init(onExit: @escaping () -> Void, initialTier: Tier = .one, initialGame: MiniGameID? = nil) {
        self.onExit = onExit
        _tier = State(initialValue: initialTier)
        _selected = State(initialValue: initialGame)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Tier") {
                    Picker("Tier", selection: $tier) {
                        ForEach(Tier.allCases) { tier in
                            Text("\(tier.rawValue)").tag(tier)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    ForEach(MiniGameRegistry.all) { game in
                        Button { selected = game.id } label: {
                            Label {
                                Text(game.title)
                            } icon: {
                                Image(systemName: game.id.symbol)
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 28, height: 28)
                                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.accent))
                            }
                        }
                        .foregroundStyle(Theme.ink)
                    }
                }
            }
            .navigationTitle("Practice")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done", action: onExit)
                }
            }
        }
        // Full-screen cover rather than a push, so in-game drags can't trigger swipe-back.
        .fullScreenCover(item: $selected) { id in
            NavigationStack {
                PracticeGameView(descriptor: MiniGameRegistry.descriptor(for: id), difficulty: tier.difficulty)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { selected = nil }
                        }
                    }
            }
            .defersSystemGestures(on: .bottom)
        }
    }
}

private struct PracticeGameView: View {
    let descriptor: MiniGameDescriptor
    let difficulty: Double

    @State private var attempt = 0
    @State private var seed = UInt64.random(in: .min ... .max)
    @State private var result: MiniGameResult?
    @State private var penalties: TimeInterval = 0
    @State private var bonuses: TimeInterval = 0

    var body: some View {
        ZStack {
            if let result {
                VStack(spacing: 24) {
                    ResultCard(result: result, delta: result == .success ? descriptor.reward : -3,
                               summary: .init(gameBonus: bonuses))
                    Text("Seed \(String(seed, radix: 16))")
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.mutedInk)
                    HStack {
                        Button("Same puzzle") { restart(newSeed: false) }
                            .buttonStyle(.bordered)
                        Button("Next") { restart(newSeed: true) }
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
        .navigationTitle(descriptor.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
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

    private var context: MiniGameContext {
        let attempt = attempt
        return MiniGameContext(
            difficulty: difficulty,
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
            }
        )
    }

    private func restart(newSeed: Bool) {
        if newSeed { seed = UInt64.random(in: .min ... .max) }
        penalties = 0
        bonuses = 0
        result = nil
        attempt += 1
    }
}
