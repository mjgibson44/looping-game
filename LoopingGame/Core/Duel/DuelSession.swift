import Foundation
import Observation

struct DuelConfig {
    var settings = DuelSettings()
    /// "Round 2 · Slalom" (or "Tug of War") before play starts.
    var introDuration: TimeInterval = 2
    /// Each game is shown frozen this long before it starts, as in a run.
    var readyDuration: TimeInterval = 0.8
    /// Points and Tug of War: the result card between games.
    var gameResultDuration: TimeInterval = 0.9
    /// Showdown and Points: the round's result before the next round.
    var roundResultDuration: TimeInterval = 3
    /// Hello is resent this often until the match starts, in case the first one arrived before the
    /// other player was listening.
    var helloInterval: TimeInterval = 1
}

/// A duel with one other player: Showdown (best of 5 Infinite rounds), Points (best of 5 rounds of
/// 5 scored games) or Tug of War (one shared bank). The host decides every result and sends it, so
/// the guest's screen always agrees.
@Observable
final class DuelSession {
    enum Phase: Equatable {
        /// Waiting for the other player to say hello (or for the host to start the next round).
        case connecting
        case intro
        /// The game is on screen but frozen.
        case ready
        case playing
        /// Points and Tug of War: the result card between games.
        case gameResult(MiniGameResult)
        /// Showdown: out of this round. Points: played every game. Waiting for the opponent.
        case out
        case roundResult(DuelRound)
        case over
    }

    let config: DuelConfig
    var settings: DuelSettings { config.settings }
    let side: DuelSide
    let opponentName: String

    private(set) var phase = Phase.connecting
    private(set) var current: MiniGameDescriptor?
    /// Increments for every game started; views use it as their identity.
    private(set) var play = 0
    private(set) var gameSeed: UInt64 = 0
    /// Play time of the game on screen (excludes the intro and Ready beat).
    private(set) var gameElapsed: TimeInterval = 0
    /// What the opponent is playing, for the HUD.
    private(set) var opponentGame: MiniGameID?

    /// 1 for the first match, 2 after a rematch...
    private(set) var matchNumber = 0
    private(set) var winner: DuelSide?
    private(set) var opponentLeft = false
    private(set) var wantsRematch = false
    private(set) var opponentWantsRematch = false

    // Rounds (Showdown and Points)
    private(set) var rounds: [DuelRound] = []
    private(set) var roundIndex = 1
    private(set) var attempt = 1
    /// The round's games: one for Showdown, `PointsRules.gamesPerRound` for Points.
    private(set) var roundGames: [MiniGameID] = []
    /// Points: the index into `roundGames` of the game on screen.
    private(set) var gameIndex = 0
    /// Showdown: the live score. Points: the round's total points so far.
    private(set) var myScore = 0
    /// Points: games finished this round.
    private(set) var myGames = 0
    /// Points: play time this round, over every game.
    private var roundTime: TimeInterval = 0
    /// Set once out of (Showdown) or through (Points) the current round.
    private(set) var myEntry: DuelEntry?
    private(set) var opponentScore = 0
    private(set) var opponentGames = 0
    private(set) var opponentEntry: DuelEntry?
    /// The opponent's play time in the round so far, from their last score.
    private var opponentSeconds: TimeInterval = 0
    /// Points: what the game on screen reported with `ctx.score`.
    private var reportedQuality: Double?
    /// Points: the points the last game scored, for the result card.
    private(set) var lastPoints = 0

    // Tug of War
    private(set) var rope = TugRope()
    private(set) var lastEvent: TugEvent?
    /// Total play time, which sets the tier.
    private(set) var tugElapsed: TimeInterval = 0
    private(set) var gamesPlayed = 0
    private(set) var gamesWon = 0
    /// What the player's last game moved the bank, for the result card.
    private(set) var lastGain: Double = 0

    private let connection: DuelConnection
    private var matchSeed: UInt64 = 0
    /// The host picks round games and seeds from it; in Tug of War both players draw games from it in
    /// the same order, so both play the same puzzles.
    private var rng = SeededRNG(seed: 0)
    private var selector: GameSelector
    /// The round's game seeds, drawn in order from the round's seed.
    private var roundRNG = SeededRNG(seed: 0)
    private var phaseRemaining: TimeInterval = 0
    private var helloRemaining: TimeInterval = 0
    private var tickTask: Task<Void, Never>?

    init(connection: DuelConnection, config: DuelConfig) {
        self.connection = connection
        self.config = config
        side = connection.localSide
        opponentName = connection.opponentName
        selector = GameSelector(pool: Self.pool(for: config.settings))
        connection.onMessage = { [weak self] in self?.handle($0) }
        connection.onDisconnect = { [weak self] in self?.opponentDropped() }
        sayHello()
    }

    private static func pool(for settings: DuelSettings) -> [MiniGameID] {
        switch settings.format {
        case .showdown: MiniGameID.infiniteGames
        case .points: PointsScoring.games(in: settings.pack)
        case .tugOfWar: settings.pack.games
        }
    }

    var isHost: Bool { side == .host }
    var format: DuelFormat { settings.format }
    var isShowdown: Bool { format == .showdown }
    var playsRounds: Bool { format != .tugOfWar }
    var didWin: Bool { winner == side }

    /// Tug of War: the tier the player has reached. Points: the round's tier.
    var tier: Tier {
        switch format {
        case .showdown: InfiniteRamp.startTier
        case .points: PointsRules.tier(start: settings.difficulty.startTier, round: roundIndex)
        case .tugOfWar: TugRules.tier(start: settings.difficulty.startTier, elapsed: tugElapsed)
        }
    }

    var myRoundWins: Int { DuelRounds.wins(rounds, for: side) }
    var opponentRoundWins: Int { DuelRounds.wins(rounds, for: side.other) }

    /// Context for the game on screen. Calls from an old game are ignored.
    func context() -> MiniGameContext {
        let play = play
        let rules = switch format {
        case .showdown: MiniGameRules(bonuses: false, infinite: true)
        case .points: MiniGameRules(bonuses: false, expert: settings.difficulty == .expert, scored: true)
        case .tugOfWar: MiniGameRules(bonuses: false, expert: settings.difficulty == .expert)
        }
        return MiniGameContext(
            difficulty: tier.difficulty,
            seed: gameSeed,
            finish: { [weak self] result in self?.finish(play: play, result: result) },
            penalize: { _ in },
            rules: rules,
            progress: { [weak self] score in self?.progress(play: play, score: score) },
            score: { [weak self] quality in self?.score(play: play, quality: quality) }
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
                guard let self else { return }
                self.advance(by: Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18)
            }
        }
    }

    func stopClock() {
        tickTask?.cancel()
        tickTask = nil
    }

    func advance(by dt: TimeInterval) {
        switch phase {
        case .connecting:
            helloRemaining -= dt
            if helloRemaining <= 0, matchNumber == 0 { sayHello() }
        case .intro:
            phaseRemaining -= dt
            if phaseRemaining <= 0 {
                phase = .ready
                phaseRemaining = config.readyDuration
            }
        case .ready:
            phaseRemaining -= dt
            if phaseRemaining <= 0 { phase = .playing }
        case .playing:
            gameElapsed += dt
            if format == .tugOfWar { tugElapsed += dt }
            // A stuck puzzle can't stall a duel (an Infinite game is meant to run long).
            if !isShowdown, gameElapsed >= TugRules.gameTimeLimit { finish(play: play, result: .failure) }
        case .gameResult:
            phaseRemaining -= dt
            guard phaseRemaining <= 0 else { return }
            if format == .points { nextPointsGame() } else { nextTugGame() }
        case .out:
            break
        case .roundResult(let round):
            phaseRemaining -= dt
            guard phaseRemaining <= 0 else { return }
            if let matchWinner = DuelRounds.matchWinner(rounds) {
                winner = matchWinner
                phase = .over
            } else if isHost {
                // A tie replays the round with other games.
                if round.winner == nil {
                    startRound(index: round.index, attempt: round.attempt + 1)
                } else {
                    startRound(index: round.index + 1, attempt: 1)
                }
            } else {
                phase = .connecting
            }
        case .over:
            break
        }
    }

    // MARK: Player actions

    func requestRematch() {
        guard phase == .over, !opponentLeft, !wantsRematch else { return }
        wantsRematch = true
        connection.send(.rematch)
        startRematchIfReady()
    }

    func leave() {
        stopClock()
        connection.send(.leave)
        connection.disconnect()
    }

    // MARK: Game events

    func finish(play: Int, result: MiniGameResult) {
        guard play == self.play, phase == .playing, let game = current else { return }
        switch format {
        case .showdown:
            // An Infinite game only ends in a loss; a win would be a game without an Infinite mode,
            // so it counts the same: out with the score so far.
            let entry = DuelEntry(score: myScore, seconds: gameElapsed)
            myEntry = entry
            phase = .out
            connection.send(.roundDone(index: roundIndex, attempt: attempt, entry: entry))
            decideRound()
        case .points:
            lastPoints = PointsScoring.points(for: result, game: game, tier: tier, elapsed: gameElapsed,
                                              reported: reportedQuality)
            myScore += lastPoints
            myGames += 1
            roundTime += gameElapsed
            connection.send(.roundScore(index: roundIndex, attempt: attempt,
                                        entry: DuelEntry(score: myScore, seconds: roundTime, games: myGames)))
            phase = .gameResult(result)
            phaseRemaining = config.gameResultDuration
        case .tugOfWar:
            gamesPlayed += 1
            if result == .success { gamesWon += 1 }
            lastGain = TugRules.seconds(for: result, game: game, tier: tier)
            let event = TugEvent(by: side, seconds: lastGain, game: game.id, won: result == .success)
            phase = .gameResult(result)
            phaseRemaining = config.gameResultDuration
            if isHost { applyTug(event) } else { connection.send(.tugPush(event)) }
        }
    }

    func progress(play: Int, score: Int) {
        guard play == self.play, isShowdown, phase == .playing, score != myScore else { return }
        myScore = max(0, score)
        connection.send(.roundScore(index: roundIndex, attempt: attempt,
                                    entry: DuelEntry(score: myScore, seconds: gameElapsed)))
        decideRound()
    }

    func score(play: Int, quality: Double) {
        guard play == self.play, format == .points, phase == .playing else { return }
        reportedQuality = quality
    }

    // MARK: Messages

    private func sayHello() {
        helloRemaining = config.helloInterval
        connection.send(.hello(version: DuelSettings.protocolVersion, settings: settings.normalized))
    }

    private func handle(_ message: DuelMessage) {
        switch message {
        case .hello(let version, let theirs):
            guard version == DuelSettings.protocolVersion, theirs == settings.normalized, isHost else { return }
            if matchNumber == 0 {
                startMatch(number: 1, seed: UInt64.random(in: .min ... .max))
            } else {
                // They missed the start; send it again (a guest ignores a start it already has).
                connection.send(.start(match: matchNumber, seed: matchSeed))
            }
        case .start(let match, let seed):
            guard !isHost, match > matchNumber else { return }
            beginMatch(number: match, seed: seed)
        case .nowPlaying(let game):
            opponentGame = game
        case .round(let index, let attempt, let games, let seed):
            guard !isHost, (index, attempt) > (roundIndex, self.attempt) || roundGames.isEmpty else { return }
            beginRound(index: index, attempt: attempt, games: games, seed: seed)
        case .roundScore(let index, let attempt, let entry):
            guard isCurrentRound(index, attempt), opponentEntry == nil else { return }
            opponentScore = entry.score
            opponentGames = entry.games
            opponentSeconds = entry.seconds
            decideRound()
        case .roundDone(let index, let attempt, let entry):
            guard isCurrentRound(index, attempt) else { return }
            opponentEntry = entry
            opponentScore = entry.score
            opponentGames = entry.games
            decideRound()
        case .roundResult(let round):
            guard !isHost else { return }
            record(round)
        case .tugPush(let event):
            guard isHost else { return }
            applyTug(event)
        case .tugState(let rope, let event, let winner):
            guard !isHost, self.winner == nil else { return }
            self.rope = rope
            lastEvent = event
            if let winner { end(winner: winner) }
        case .rematch:
            opponentWantsRematch = true
            startRematchIfReady()
        case .leave:
            opponentDropped()
        }
    }

    private func isCurrentRound(_ index: Int, _ attempt: Int) -> Bool {
        index == roundIndex && attempt == self.attempt
    }

    private func opponentDropped() {
        guard !opponentLeft else { return }
        opponentLeft = true
        if phase != .over && matchNumber > 0 {
            end(winner: side)
        } else if matchNumber == 0 {
            phase = .over
        }
    }

    // MARK: Match

    private func startRematchIfReady() {
        guard isHost, wantsRematch, opponentWantsRematch else { return }
        startMatch(number: matchNumber + 1, seed: UInt64.random(in: .min ... .max))
    }

    /// Host: starts a match and tells the guest.
    private func startMatch(number: Int, seed: UInt64) {
        connection.send(.start(match: number, seed: seed))
        beginMatch(number: number, seed: seed)
    }

    private func beginMatch(number: Int, seed: UInt64) {
        matchNumber = number
        matchSeed = seed
        rng = SeededRNG(seed: seed)
        selector = GameSelector(pool: Self.pool(for: settings))
        winner = nil
        wantsRematch = false
        opponentWantsRematch = false
        rounds = []
        roundGames = []
        current = nil
        roundIndex = 1
        attempt = 1
        rope = TugRope()
        lastEvent = nil
        tugElapsed = 0
        gamesPlayed = 0
        gamesWon = 0
        opponentGame = nil
        if playsRounds {
            phase = .connecting
            if isHost { startRound(index: 1, attempt: 1) }
        } else {
            nextTugGame()
            phase = .intro
            phaseRemaining = config.introDuration
        }
    }

    private func end(winner: DuelSide) {
        guard phase != .over || self.winner == nil else { return }
        self.winner = winner
        phase = .over
    }

    // MARK: Rounds

    /// Host: picks the round's games and seed and starts it on both screens.
    private func startRound(index: Int, attempt: Int) {
        let count = isShowdown ? 1 : PointsRules.gamesPerRound
        let games = (0..<count).map { _ in selector.next(using: &rng) }
        let seed = rng.next()
        connection.send(.round(index: index, attempt: attempt, games: games, seed: seed))
        beginRound(index: index, attempt: attempt, games: games, seed: seed)
    }

    private func beginRound(index: Int, attempt: Int, games: [MiniGameID], seed: UInt64) {
        roundIndex = index
        self.attempt = attempt
        roundGames = games
        roundRNG = SeededRNG(seed: seed)
        myScore = 0
        myGames = 0
        roundTime = 0
        myEntry = nil
        opponentScore = 0
        opponentGames = 0
        opponentSeconds = 0
        opponentEntry = nil
        gameIndex = -1
        startRoundGame()
        phase = .intro
        phaseRemaining = config.introDuration
    }

    /// Puts up the round's next game.
    private func startRoundGame() {
        gameIndex += 1
        let game = roundGames[gameIndex]
        current = MiniGameRegistry.descriptor(for: game)
        gameSeed = roundRNG.next()
        play += 1
        gameElapsed = 0
        reportedQuality = nil
        if isShowdown { opponentGame = game } else { connection.send(.nowPlaying(game)) }
    }

    /// Points: the next game in the round, or done and waiting for the opponent.
    private func nextPointsGame() {
        if gameIndex + 1 < roundGames.count {
            startRoundGame()
            phase = .ready
            phaseRemaining = config.readyDuration
            return
        }
        let entry = DuelEntry(score: myScore, seconds: roundTime, games: myGames)
        myEntry = entry
        phase = .out
        connection.send(.roundDone(index: roundIndex, attempt: attempt, entry: entry))
        decideRound()
    }

    /// Host: settles the round. Points waits for both to finish; Showdown also settles as soon as the
    /// one still playing beats the other's final score.
    private func decideRound() {
        guard isHost, !roundGames.isEmpty,
              !rounds.contains(where: { $0.index == roundIndex && $0.attempt == attempt }) else { return }
        let mine = myEntry ?? DuelEntry(score: myScore, seconds: isShowdown ? gameElapsed : roundTime, games: myGames)
        let theirs = opponentEntry ?? DuelEntry(score: opponentScore, seconds: opponentSeconds, games: opponentGames)
        let winner: DuelSide?
        switch (myEntry, opponentEntry) {
        case (.some, .some):
            winner = isShowdown ? ShowdownRules.winner(host: mine, guest: theirs) : PointsRules.winner(host: mine, guest: theirs)
        case (.some(let out), nil) where isShowdown && ShowdownRules.survivorHasWon(out: out, survivorScore: opponentScore):
            winner = .guest
        case (nil, .some(let out)) where isShowdown && ShowdownRules.survivorHasWon(out: out, survivorScore: myScore):
            winner = .host
        default:
            return
        }
        let round = DuelRound(index: roundIndex, attempt: attempt, games: roundGames, host: mine, guest: theirs, winner: winner)
        connection.send(.roundResult(round))
        record(round)
    }

    private func record(_ round: DuelRound) {
        guard !rounds.contains(where: { $0.id == round.id }) else { return }
        rounds.append(round)
        phase = .roundResult(round)
        phaseRemaining = config.roundResultDuration
    }

    // MARK: Tug of War

    private func nextTugGame() {
        guard winner == nil else { return }
        current = MiniGameRegistry.descriptor(for: selector.next(using: &rng))
        gameSeed = rng.next()
        play += 1
        gameElapsed = 0
        phase = .ready
        phaseRemaining = config.readyDuration
        if let id = current?.id { connection.send(.nowPlaying(id)) }
    }

    /// Host: moves the bank and tells the guest.
    private func applyTug(_ event: TugEvent) {
        guard winner == nil else { return }
        let winner = rope.apply(event)
        lastEvent = event
        connection.send(.tugState(rope: rope, event: event, winner: winner))
        if let winner { end(winner: winner) }
    }
}
