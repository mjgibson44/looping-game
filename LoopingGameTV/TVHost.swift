import SwiftUI
import Network
import GameController
import Observation

/// One player at the TV: a phone, a game pad or the Siri Remote.
@Observable
final class TVPlayer: Identifiable {
    enum Source {
        case phone(TVLink)
        case controller(GCController)
        /// Debug: a pretend player that mashes its controls (`-tvBots <n>`).
        case bot
    }

    let id = UUID()
    var name: String
    let colorIndex: Int
    var score = 0
    /// Points won in the round just played, shown on the results screen.
    var roundPoints = 0
    var isConnected = true

    @ObservationIgnored let source: Source
    @ObservationIgnored let panel = RemotePanel()
    @ObservationIgnored var lastSentLayout: RemoteLayout?

    init(name: String, colorIndex: Int, source: Source) {
        self.name = name
        self.colorIndex = colorIndex
        self.source = source
    }

    var color: Color { PlayerColors.color(colorIndex) }

    var isPhone: Bool {
        if case .phone = source { true } else { false }
    }
}

/// How one player's game in a round ended.
struct TVLaneResult: Equatable {
    let result: MiniGameResult
    /// Seconds from the end of the Ready beat to the finish.
    let seconds: Double
}

/// The TV app's brain: the room code, who's playing, and the match. Phones join over the local
/// network; game pads and the Siri Remote join by pressing a button. Everyone plays the same game at
/// once, side by side.
@Observable
final class TVHost {
    enum Screen: Equatable { case home, soloMenu, solo, lobby, match }
    enum Phase: Equatable { case intro, playing, results, finished }

    static let maxPlayers = 8
    static let roundCount = 10
    /// The Ready beat before each game, in seconds.
    static let readyBeat = 1.2
    static let introLength = 2.6
    static let resultsLength = 4.0

    /// The games that can be played from a remote so far: every control they use lists itself on the
    /// player's `RemotePanel` (buttons, steering sliders, the twin sticks).
    static let pool: [MiniGameID] = [
        .baseball, .deer, .flutter, .innerClock, .keepCount, .stacker, .tetrisPlacement, .targetPractice,
        .jumper, .ledges, .pathfinder, .roadCrossing, .islandGolf, .ski, .bricks, .iceColdBeer, .spaceshipDefense,
    ]

    let code = TVRemote.makeCode()
    private(set) var players: [TVPlayer] = []
    private(set) var screen = Screen.home

    // Solo: one of the phone's four modes, played with whatever remote is to hand.
    private(set) var solo: RunSession?
    private(set) var soloMode = RunMode.standard
    @ObservationIgnored let soloPanel = RemotePanel()
    private(set) var listenerProblem: String?

    // The match
    private(set) var phase = Phase.intro
    private(set) var round = 0
    private(set) var gameID = MiniGameID.baseball
    private(set) var seed: UInt64 = 1
    private(set) var results: [UUID: TVLaneResult] = [:]
    /// Seconds into the current phase.
    private(set) var phaseTime = 0.0
    private var deck: [MiniGameID] = []

    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var pendingLinks: [TVLink] = []
    @ObservationIgnored private let driver = DisplayLinkDriver()
    @ObservationIgnored private var controllers = TVControllers()
    @ObservationIgnored private var layoutClock = 0.0

    var descriptor: MiniGameDescriptor { MiniGameRegistry.descriptor(for: gameID) }
    var tier: Tier { Tier(rawValue: min(6, round / 2 + 1)) ?? .one }
    var isReady: Bool { phase == .playing && phaseTime < Self.readyBeat }
    /// The longest a game may take before an unfinished player is out.
    var timeCap: Double { descriptor.reward + 10 }

    func start() {
        startListening()
        driver.start { [weak self] dt in self?.tick(dt) }
        #if DEBUG
        // `-tvBots <n>` fills the room with n pretend players and starts, to see the split screen
        // without phones.
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-tvBots"), index + 1 < arguments.count,
           let count = Int(arguments[index + 1]) {
            for number in 1...max(1, min(count, Self.maxPlayers)) {
                players.append(TVPlayer(name: "Bot \(number)", colorIndex: nextColor(), source: .bot))
            }
            startMatch()
        }
        #endif
    }

    // MARK: - Network

    private func startListening() {
        do {
            let listener = try NWListener(using: TVLink.parameters)
            listener.service = NWListener.Service(name: TVRemote.serviceName(code: code), type: TVRemote.serviceType)
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.accept(connection) }
            }
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    switch state {
                    case .failed(let error): self?.listenerProblem = "Phones can't join: \(error.localizedDescription)"
                    case .ready: self?.listenerProblem = nil
                    default: break
                    }
                }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            listenerProblem = "Phones can't join: \(error.localizedDescription)"
        }
    }

    private func accept(_ connection: NWConnection) {
        let link = TVLink(connection: connection)
        pendingLinks.append(link)
        link.onMessage = { [weak self, weak link] message in
            guard let self, let link else { return }
            self.receive(message, from: link)
        }
        link.onClose = { [weak self, weak link] in
            guard let self, let link else { return }
            self.pendingLinks.removeAll { $0 === link }
            self.phoneLeft(link)
        }
        link.start()
    }

    private func receive(_ message: TVMessage, from link: TVLink) {
        switch message {
        case .hello(let name, let version):
            pendingLinks.removeAll { $0 === link }
            guard version == TVRemote.protocolVersion else {
                link.send(.rejected("Update Two Thumbs Up on this phone and the TV to the same version."))
                return
            }
            guard screen != .match else {
                link.send(.rejected("A match is on. Join when it ends."))
                return
            }
            guard players.count < Self.maxPlayers else {
                link.send(.rejected("The TV is full (\(Self.maxPlayers) players)."))
                return
            }
            let player = TVPlayer(name: String(name.prefix(12)), colorIndex: nextColor(), source: .phone(link))
            players.append(player)
            link.send(.welcome(player: players.count - 1, colorIndex: player.colorIndex))
            Sound.play(.pop)
        case .input(let input):
            guard let player = players.first(where: { if case .phone(let l) = $0.source { l === link } else { false } }) else { return }
            handle(input, from: player)
        case .welcome, .rejected, .layout:
            break
        }
    }

    private func phoneLeft(_ link: TVLink) {
        guard let index = players.firstIndex(where: { if case .phone(let l) = $0.source { l === link } else { false } }) else { return }
        if screen != .match {
            players.remove(at: index)
        } else {
            players[index].isConnected = false
        }
    }

    private func nextColor() -> Int {
        let used = Set(players.map(\.colorIndex))
        return (0..<PlayerColors.all.count).first { !used.contains($0) } ?? players.count
    }

    // MARK: - Input

    func handle(_ input: RemoteInput, from player: TVPlayer) {
        if case .start = input {
            startPressed()
            return
        }
        if screen == .solo {
            handleSolo(input)
            return
        }
        guard screen == .match, phase == .playing, !isReady, results[player.id] == nil else { return }
        player.panel.handle(input)
    }

    /// Any remote plays a solo run, joined or not.
    func handleSolo(_ input: RemoteInput) {
        if case .start = input {
            startPressed()
            return
        }
        guard let solo, solo.phase == .playing, !solo.isPaused else { return }
        soloPanel.handle(input)
    }

    /// Whether a remote or pad shows up through GameController. When none does (the Simulator's
    /// remote), the solo screen falls back to the focus engine's move, select and play commands.
    var noGameControllers: Bool {
        !GCController.controllers().contains { $0.microGamepad != nil || $0.extendedGamepad != nil }
    }

    /// A tap from the focus engine: press and let go of one on-screen button, or nudge the steer.
    func soloCommand(_ direction: MoveCommandDirection?) {
        guard noGameControllers else { return }
        switch soloPanel.layout {
        case .buttons(let faces)?:
            let count = faces.count
            guard count > 0 else { return }
            let last = count - 1
            let index: Int
            switch direction {
            case .left?, .down?: index = 0
            case .right?: index = last
            case .up?: index = count == 3 ? 1 : last
            default: index = count == 1 ? 0 : count == 2 ? last : count / 2
            }
            handleSolo(.buttonDown(index))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                self?.handleSolo(.buttonUp(index))
            }
        case .steer?:
            if direction == .left { handleSolo(.steerBy(-0.12)) }
            if direction == .right { handleSolo(.steerBy(0.12)) }
        default:
            break
        }
    }

    /// Play/Pause on the Siri Remote, Menu on a game pad, Start on a phone.
    func startPressed() {
        switch screen {
        case .home, .soloMenu:
            break
        case .solo:
            guard let solo else { return }
            if solo.phase == .over {
                startSolo(soloMode)
            } else if solo.isPaused {
                solo.resume()
            } else {
                solo.pause()
            }
        case .lobby:
            if !players.isEmpty { startMatch() }
        case .match:
            if phase == .finished { backToLobby() }
        }
    }

    // MARK: - Menus

    /// Back during a match: only the final scores give way, to the lobby.
    func backPressedInMatch() {
        if phase == .finished { backToLobby() }
    }

    func show(_ screen: Screen) {
        if screen != .solo { endSolo() }
        if screen == .home || screen == .soloMenu {
            // Players stay connected, but only a phone keeps its seat; remotes join again in the lobby.
            players.removeAll { !$0.isPhone }
        }
        self.screen = screen
    }

    // MARK: - Solo

    /// Solo plays the games a remote can work so far; their best scores are this TV's own.
    func startSolo(_ mode: RunMode) {
        endSolo()
        soloMode = mode
        RunModeStore.last = mode
        var config = RunConfig(mode: mode)
        config.pool = Self.pool
        soloPanel.reset()
        let session = RunSession(config: config)
        solo = session
        screen = .solo
        session.startClock()
    }

    func endSolo() {
        guard let solo else { return }
        if solo.phase != .over { solo.abandon() }
        solo.stopClock()
        self.solo = nil
    }

    /// Between games the panel is emptied, ready for the next game's controls.
    private func tickSolo() {
        guard let solo else { return }
        if solo.phase != .playing, solo.phase != .ready, soloPanel.layout != nil { soloPanel.reset() }
    }

    // MARK: - Controllers (Siri Remote and game pads)

    func addController(_ controller: GCController) {
        guard players.count < Self.maxPlayers, screen == .lobby else { return }
        let name = controller.microGamepad != nil && controller.extendedGamepad == nil ? "Remote" : "Pad"
        let sameKind = players.filter { $0.name.hasPrefix(name) }.count
        let player = TVPlayer(name: sameKind == 0 ? name : "\(name) \(sameKind + 1)", colorIndex: nextColor(),
                              source: .controller(controller))
        players.append(player)
        Sound.play(.pop)
    }

    func player(for controller: GCController) -> TVPlayer? {
        players.first { if case .controller(let c) = $0.source { c === controller } else { false } }
    }

    func removePlayer(_ player: TVPlayer) {
        guard screen == .lobby else { return }
        if case .phone(let link) = player.source { link.close() }
        players.removeAll { $0.id == player.id }
    }

    // MARK: - The match

    private func startMatch() {
        var rng = SeededRNG(seed: UInt64.random(in: 1...UInt64.max))
        deck = Self.pool
        for index in stride(from: deck.count - 1, to: 0, by: -1) {
            deck.swapAt(index, Int.random(in: 0...index, using: &rng))
        }
        for player in players {
            player.score = 0
            player.roundPoints = 0
        }
        players.removeAll { !$0.isConnected }
        screen = .match
        round = 0
        beginRound()
    }

    private func beginRound() {
        gameID = deck[round % deck.count]
        seed = UInt64.random(in: 1...UInt64.max)
        results = [:]
        for player in players {
            player.panel.reset()
            player.roundPoints = 0
        }
        phase = .intro
        phaseTime = 0
    }

    private func backToLobby() {
        screen = .lobby
        phase = .intro
        players.removeAll { !$0.isConnected }
    }

    /// The context each player's game is given. Every player gets the same seed, so the same puzzle.
    func context(for player: TVPlayer) -> MiniGameContext {
        let round = self.round
        let playerID = player.id
        var context = MiniGameContext(
            difficulty: tier.difficulty,
            seed: seed,
            finish: { [weak self] result in self?.finish(playerID, result, round: round) },
            penalize: { _ in }
        )
        context.rules.bonuses = false
        return context
    }

    private func finish(_ playerID: UUID, _ result: MiniGameResult, round: Int) {
        guard round == self.round, phase == .playing, results[playerID] == nil else { return }
        results[playerID] = TVLaneResult(result: result, seconds: max(0, phaseTime - Self.readyBeat))
        result == .success ? Haptics.success() : Haptics.failure()
    }

    private func scoreRound() {
        let winners = players.filter { results[$0.id]?.result == .success }
        for player in winners {
            player.roundPoints = 2
        }
        // The quickest win earns a point more, when there's someone to beat.
        if players.count > 1, let fastest = winners.min(by: { results[$0.id]!.seconds < results[$1.id]!.seconds }) {
            fastest.roundPoints += 1
        }
        for player in players { player.score += player.roundPoints }
    }

    var standings: [TVPlayer] {
        players.sorted { $0.score != $1.score ? $0.score > $1.score : $0.colorIndex < $1.colorIndex }
    }

    // MARK: - The clock

    private func tick(_ dt: Double) {
        controllers.poll(host: self, dt: dt)
        playBots(dt)
        tickSolo()
        phaseTime += dt
        if screen == .match {
            switch phase {
            case .intro:
                if phaseTime >= Self.introLength {
                    phase = .playing
                    phaseTime = 0
                }
            case .playing:
                let elapsed = phaseTime - Self.readyBeat
                if elapsed > timeCap {
                    for player in players where results[player.id] == nil {
                        results[player.id] = TVLaneResult(result: .failure, seconds: timeCap)
                    }
                }
                if players.allSatisfy({ results[$0.id] != nil }) {
                    // A moment to see how it ended before the scores.
                    let lastFinish = results.values.map(\.seconds).max() ?? 0
                    if elapsed > lastFinish + 1.2 {
                        scoreRound()
                        phase = .results
                        phaseTime = 0
                    }
                }
                // A phone that dropped out mid-game is out of this one.
                for player in players where !player.isConnected && results[player.id] == nil {
                    results[player.id] = TVLaneResult(result: .failure, seconds: max(0, elapsed))
                }
            case .results:
                if phaseTime >= Self.resultsLength {
                    round += 1
                    if round >= Self.roundCount {
                        phase = .finished
                        phaseTime = 0
                        Haptics.success(.success)
                    } else {
                        beginRound()
                    }
                }
            case .finished:
                break
            }
        }
        layoutClock += dt
        if layoutClock >= 0.1 {
            layoutClock = 0
            sendLayouts()
        }
    }

    /// Debug bots press their first button now and then and wobble any steering.
    private func playBots(_ dt: Double) {
        guard screen == .match, phase == .playing, !isReady else { return }
        for player in players {
            guard case .bot = player.source, results[player.id] == nil else { continue }
            // Mashing rarely wins, so a bot sometimes just finishes, to show the scoring.
            if phaseTime - Self.readyBeat > 3, Double.random(in: 0..<1) < dt * 0.4 {
                finish(player.id, Bool.random() ? .success : .failure, round: round)
                continue
            }
            switch player.panel.layout {
            case .buttons(let faces)?:
                if Double.random(in: 0..<1) < dt * 1.5 {
                    let index = Int.random(in: 0..<faces.count)
                    player.panel.handle(.buttonDown(index))
                    player.panel.handle(.buttonUp(index))
                }
            case .steer?:
                player.panel.handle(.steerBy(Double.random(in: -1...1) * dt))
            case .twinSliders?:
                player.panel.handle(.stick(index: Int.random(in: 0...1), value: Double.random(in: -0.5...1)))
            default:
                break
            }
        }
    }

    /// What each phone should show now. Sent whenever it changes.
    private func sendLayouts() {
        for player in players {
            guard case .phone(let link) = player.source else { continue }
            let layout = layout(for: player)
            guard layout != player.lastSentLayout else { continue }
            player.lastSentLayout = layout
            link.send(.layout(layout))
        }
    }

    func layout(for player: TVPlayer) -> RemoteLayout {
        switch screen {
        case .home, .soloMenu:
            return .message("Pick Solo or Multiplayer on the TV")
        case .solo:
            guard let solo else { return .message("") }
            switch solo.phase {
            case .playing where !solo.isPaused:
                return soloPanel.layout ?? .message("Watch the TV")
            case .over:
                return .start("Game over: \(solo.score). Again?")
            default:
                return solo.isPaused ? .start("Paused. Start to carry on.") : .message("Ready…")
            }
        case .lobby:
            return .start(players.count == 1 ? "You're in! Start when everyone has joined." : "\(players.count) players. Start when everyone has joined.")
        case .match:
            switch phase {
            case .intro:
                return .message("Next up: \(descriptor.title)")
            case .playing:
                if let result = results[player.id] {
                    return .message(result.result == .success ? "You did it!" : "Out this round")
                }
                if isReady { return .message("Ready…") }
                return player.panel.layout ?? .message("Watch the TV")
            case .results:
                return .message(player.roundPoints > 0 ? "+\(player.roundPoints) points" : "No points this round")
            case .finished:
                let winner = standings.first.map(\.name) ?? ""
                return .start("\(winner) wins! Start a new match?")
            }
        }
    }
}
