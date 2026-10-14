import Foundation
import Observation

struct RunConfig {
    var startingTime: TimeInterval = 30
    var failurePenalty: TimeInterval = 3
    var interstitialDuration: TimeInterval = 0.6
    /// The next game is shown frozen for this long before it starts. The clock is paused.
    var readyDuration: TimeInterval = 0.8
    var pool: [MiniGameID] = MiniGameID.allCases
}

/// One run: the time bank, the score, and which mini game is up.
@Observable
final class RunSession {
    enum Phase: Equatable {
        /// The game is on screen but frozen, so the player can read the headline. Clock paused.
        case ready
        case playing
        /// Brief result card between games. The clock is paused here.
        case result(MiniGameResult, delta: TimeInterval)
        case over
    }

    struct TimeFlash: Equatable {
        let id: Int
        let delta: TimeInterval
    }

    let config: RunConfig
    private(set) var timeRemaining: TimeInterval
    private(set) var score = 0
    private(set) var phase: Phase = .ready
    private(set) var current: MiniGameDescriptor
    /// Increments every time a new game starts; views use it as their identity.
    private(set) var round = 0
    private(set) var roundSeed: UInt64
    /// Most recent mid-game penalty, for the HUD to flash.
    private(set) var flash: TimeFlash?
    private(set) var isNewBest = false

    private var selector: GameSelector
    private var rng: SeededRNG
    private var interstitialRemaining: TimeInterval = 0
    private var readyRemaining: TimeInterval
    private var flashCounter = 0
    private var tickTask: Task<Void, Never>?

    init(config: RunConfig = RunConfig(), seed: UInt64 = UInt64.random(in: .min ... .max)) {
        self.config = config
        var rng = SeededRNG(seed: seed)
        var selector = GameSelector(pool: config.pool)
        current = MiniGameRegistry.descriptor(for: selector.next(using: &rng))
        roundSeed = rng.next()
        self.selector = selector
        self.rng = rng
        timeRemaining = config.startingTime
        readyRemaining = config.readyDuration
    }

    var difficulty: Double { DifficultyCurve.difficulty(forScore: score) }

    /// Context for the current round. Calls from a stale round are ignored.
    func context() -> MiniGameContext {
        let round = round
        return MiniGameContext(
            difficulty: difficulty,
            seed: roundSeed,
            finish: { [weak self] result in self?.finish(round: round, result: result) },
            penalize: { [weak self] seconds in self?.penalize(round: round, seconds: seconds) }
        )
    }

    // MARK: Clock

    func startClock() {
        guard tickTask == nil else { return }
        tickTask = Task { [weak self] in
            let clock = ContinuousClock()
            var last = clock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                let now = clock.now
                let elapsed = now - last
                last = now
                let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
                guard let self else { return }
                self.advance(by: seconds)
                if self.phase == .over { return }
            }
        }
    }

    func stopClock() {
        tickTask?.cancel()
        tickTask = nil
    }

    func advance(by dt: TimeInterval) {
        switch phase {
        case .ready:
            readyRemaining -= dt
            if readyRemaining <= 0 { phase = .playing }
        case .playing:
            timeRemaining -= dt
            if timeRemaining <= 0 { endRun() }
        case .result:
            interstitialRemaining -= dt
            if interstitialRemaining <= 0 { startNextGame() }
        case .over:
            break
        }
    }

    // MARK: Game events

    func finish(round: Int, result: MiniGameResult) {
        guard round == self.round, phase == .playing else { return }
        let delta: TimeInterval
        switch result {
        case .success:
            score += 1
            delta = current.reward
        case .failure:
            delta = -config.failurePenalty
        }
        timeRemaining += delta
        if timeRemaining <= 0 {
            endRun()
            return
        }
        phase = .result(result, delta: delta)
        interstitialRemaining = config.interstitialDuration
    }

    func penalize(round: Int, seconds: TimeInterval) {
        guard round == self.round, phase == .playing else { return }
        timeRemaining -= seconds
        flashCounter += 1
        flash = TimeFlash(id: flashCounter, delta: -seconds)
        if timeRemaining <= 0 { endRun() }
    }

    private func startNextGame() {
        current = MiniGameRegistry.descriptor(for: selector.next(using: &rng))
        roundSeed = rng.next()
        round += 1
        readyRemaining = config.readyDuration
        phase = .ready
    }

    private func endRun() {
        timeRemaining = 0
        phase = .over
        stopClock()
        isNewBest = HighScoreStore.record(score)
    }
}
