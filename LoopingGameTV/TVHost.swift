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
    /// Their id in the match's `PartyTable`.
    var key: PartyPlayerID { id.uuidString }

    var isPhone: Bool {
        if case .phone = source { true } else { false }
    }
}

/// How one player's game in a round ended.
struct TVLaneResult: Equatable {
    let result: MiniGameResult
    /// Seconds from the end of the Ready beat to the finish.
    let seconds: Double
    /// The game's score, 0...100 as in a phone party (`PointsScoring`), before the late doubling.
    var base = 0
}

/// The TV app's brain: the room code, who's playing, and the match. Phones join over the local
/// network; game pads and the Siri Remote join by pressing a button. Everyone plays the same game at
/// once, side by side.
@Observable
final class TVHost {
    enum Screen: Equatable { case home, soloMenu, solo, practiceMenu, practicePick, practiceOne, lobby, match }

    /// What a solo run is: one of the four modes, or Practice's High score of one game.
    enum SoloKind: Equatable {
        case mode(RunMode)
        case highScore(MiniGameID)
    }
    enum Phase: Equatable { case intro, playing, results, finished }

    static let maxPlayers = 8
    /// The phone's party formats that work on one TV. Multi-duel is still to come.
    static let formats: [PartyFormat] = [.freeForAll, .teams, .royale, .royaleDuos]
    /// The Ready beat before each game, in seconds.
    static let readyBeat = 1.2
    static let introLength = 2.6
    static let resultsLength = 4.0
    /// The end of a Royale round, with who went out, stays up longer.
    var resultsLength: Double { royale?.roundJustEnded == true ? 7 : Self.resultsLength }

    /// The games that can be played from a remote so far: every control they use lists itself on the
    /// player's `RemotePanel` (buttons, steering sliders, the twin sticks).
    static let pool: [MiniGameID] = MiniGameID.allCases

    let code = TVRemote.makeCode()
    private(set) var players: [TVPlayer] = []
    private(set) var screen = Screen.home

    // Solo: one of the phone's four modes, played with whatever remote is to hand.
    private(set) var solo: RunSession?
    private(set) var soloKind = SoloKind.mode(.standard)

    // Practice: one game at a chosen tier (1...12), as often as you like, or its High score.
    private(set) var practiceGame = MiniGameID.baseball
    private(set) var practiceLevel = 1
    private(set) var practiceAttempt = 0
    private(set) var practiceSeed: UInt64 = 1
    private(set) var practiceResult: MiniGameResult?
    @ObservationIgnored let soloPanel = RemotePanel()
    private(set) var listenerProblem: String?

    // The match: the phone party's formats and lengths, scored the phone party's way.
    var settings = PartySettings()
    private(set) var phase = Phase.intro
    /// Every result of the match, by game and player (`TVPlayer.key`).
    private(set) var table = PartyTable()
    /// Royale and Royale duos: who's still in.
    private(set) var royale: RoyaleState?
    /// The match's line-up, for Royale's replay.
    @ObservationIgnored private var partyStart: PartyStart?
    @ObservationIgnored private var qualities: [UUID: Double] = [:]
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
    var tier: Tier {
        if let royale { return royale.tier }
        return PartyRules.scheduleTier(index: round, length: settings.length)
    }
    var isReady: Bool { phase == .playing && phaseTime < Self.readyBeat }
    /// The longest a game may take before an unfinished player is out, as in a phone party.
    var timeCap: Double { PartyRules.timeLimit(game: descriptor, tier: tier) }

    /// Games in the match: the length's count, or for Royale as many as it takes.
    var plannedGames: Int? { settings.format.isRoyale ? nil : settings.length.games }

    /// The players in the game on now: everyone, or in Royale those still in.
    var playing: [TVPlayer] {
        guard let royale else { return players }
        return players.filter { royale.plays($0.key) }
    }

    /// Teams: dealt in joining order, alternately. Royale duos: pairs in joining order.
    func team(of player: TVPlayer) -> PartyTeam {
        (players.firstIndex { $0.id == player.id } ?? 0) % 2 == 0 ? .left : .right
    }

    func pair(of player: TVPlayer) -> Int { (players.firstIndex { $0.id == player.id } ?? 0) / 2 }

    /// Why the match can't start with these players, if it can't.
    var startProblem: String? {
        if players.isEmpty { return "Waiting for players" }
        switch settings.format {
        case .teams where players.count < 2: return "Teams needs at least 2 players"
        case .royale where players.count < 2: return "Royale needs at least 2 players"
        case .royaleDuos where players.count < 4 || players.count % 2 != 0:
            return "Royale duos needs an even number of players, 4 or more"
        default: return nil
        }
    }

    /// A Siri Remote's first click in the lobby joins it; that click must not also change a setting.
    @ObservationIgnored private var lastJoin = Date.distantPast
    private var clickJustJoined: Bool { Date().timeIntervalSince(lastJoin) < 0.8 }

    func cycleFormat() {
        guard !clickJustJoined else { return }
        let index = Self.formats.firstIndex(of: settings.format) ?? 0
        settings.format = Self.formats[(index + 1) % Self.formats.count]
    }

    func cycleLength() {
        guard !clickJustJoined else { return }
        let all = PartyLength.allCases
        let index = all.firstIndex(of: settings.length) ?? 0
        settings.length = all[(index + 1) % all.count]
    }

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
            if let index = arguments.firstIndex(of: "-tvFormat"), index + 1 < arguments.count,
               let format = PartyFormat(rawValue: arguments[index + 1]) {
                settings.format = format
            }
            if let index = arguments.firstIndex(of: "-tvLength"), index + 1 < arguments.count,
               let length = PartyLength(rawValue: arguments[index + 1]) {
                settings.length = length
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
        if usesSoloPanel {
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
        if screen == .practiceOne {
            guard practiceResult == nil else { return }
            soloPanel.handle(input)
            return
        }
        guard let solo, solo.phase == .playing, !solo.isPaused else { return }
        soloPanel.handle(input)
    }

    /// Solo and Practice take any remote, joined or not.
    var usesSoloPanel: Bool { screen == .solo || screen == .practiceOne }

    /// Whether a remote or pad shows up through GameController. When none does (the Simulator's
    /// remote), the solo screen falls back to the focus engine's move, select and play commands.
    var noGameControllers: Bool {
        !GCController.controllers().contains { $0.microGamepad != nil || $0.extendedGamepad != nil }
    }

    /// The Siri Remote through the focus engine: a swipe or arrow press (`direction`), or a centre
    /// click (nil). In the tap-the-board games it always drives the highlight, for the solo player or
    /// the match player holding the Siri Remote; otherwise only when no remote shows up through
    /// GameController (the Simulator).
    func remoteCommand(_ direction: MoveCommandDirection?) {
        if direction != nil {
            // An arrow press also reads as a clickpad click; this one was an arrow.
            lastArrow = Date()
            pendingSelect?.cancel()
        } else if !noGameControllers {
            // A real remote's centre click comes through GameController (`siriClick`).
            return
        }
        let input: RemoteInput = switch direction {
        case .left?: .move(dx: -1, dy: 0)
        case .right?: .move(dx: 1, dy: 0)
        case .up?: .move(dx: 0, dy: -1)
        case .down?: .move(dx: 0, dy: 1)
        default: .select
        }
        if usesSoloPanel {
            if soloPanel.layout == .pointer { handleSolo(input) } else { soloCommand(direction) }
            return
        }
        if screen == .match, let player = siriRemotePlayer, player.panel.layout == .pointer {
            handle(input, from: player)
        }
    }

    @ObservationIgnored private var lastArrow = Date.distantPast
    @ObservationIgnored private var pendingSelect: DispatchWorkItem?

    /// The Siri Remote's clickpad was pressed in a tap-the-board game. An arrow press on its ring is
    /// a click too, so the pick waits a moment and is dropped if the focus engine saw an arrow.
    func siriClick(_ deliver: @escaping (RemoteInput) -> Void) {
        guard Date().timeIntervalSince(lastArrow) > 0.15 else { return }
        pendingSelect?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, Date().timeIntervalSince(self.lastArrow) > 0.15 else { return }
            deliver(.select)
        }
        pendingSelect = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: item)
    }

    /// The match player playing with the Siri Remote, if one is.
    private var siriRemotePlayer: TVPlayer? {
        players.first { player in
            if case .controller(let controller) = player.source {
                controller.microGamepad != nil && controller.extendedGamepad == nil
            } else { false }
        }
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
        case .pointer?:
            switch direction {
            case .left?: handleSolo(.move(dx: -1, dy: 0))
            case .right?: handleSolo(.move(dx: 1, dy: 0))
            case .up?: handleSolo(.move(dx: 0, dy: -1))
            case .down?: handleSolo(.move(dx: 0, dy: 1))
            default: handleSolo(.select)
            }
        default:
            break
        }
    }

    /// Play/Pause on the Siri Remote, Menu on a game pad, Start on a phone.
    func startPressed() {
        switch screen {
        case .home, .soloMenu, .practiceMenu, .practicePick:
            break
        case .practiceOne:
            practiceAgain()
        case .solo:
            guard let solo else { return }
            if solo.phase == .over {
                restartSolo()
            } else if solo.isPaused {
                solo.resume()
            } else {
                solo.pause()
            }
        case .lobby:
            if startProblem == nil { startMatch() }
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
        if [.home, .soloMenu, .practiceMenu, .practicePick].contains(screen) {
            // Players stay connected, but only a phone keeps its seat; remotes join again in the lobby.
            players.removeAll { !$0.isPhone }
        }
        self.screen = screen
    }

    // MARK: - Solo

    /// Solo plays the games a remote can work so far; their best scores are this TV's own.
    func startSolo(_ mode: RunMode) {
        RunModeStore.last = mode
        var config = RunConfig(mode: mode)
        config.pool = Self.pool
        startSolo(.mode(mode), config: config)
    }

    /// Practice's High score: the one game over and over, a tier harder every few wins.
    func startHighScore(_ game: MiniGameID) {
        startSolo(.highScore(game), config: .highScore(game))
    }

    func restartSolo() {
        switch soloKind {
        case .mode(let mode): startSolo(mode)
        case .highScore(let game): startHighScore(game)
        }
    }

    /// Where Back from a solo run goes.
    var soloMenu: Screen {
        if case .highScore = soloKind { return .practicePick }
        return .soloMenu
    }

    var soloTitle: String {
        switch soloKind {
        case .mode(let mode): mode.title
        case .highScore(let game): "High score: \(MiniGameRegistry.descriptor(for: game).title)"
        }
    }

    var soloBest: Int {
        switch soloKind {
        case .mode(let mode): HighScoreStore.best(for: mode)
        case .highScore(let game): PracticeBestStore.best(for: game)
        }
    }

    private func startSolo(_ kind: SoloKind, config: RunConfig) {
        endSolo()
        soloKind = kind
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

    // MARK: - Practice

    func pickPractice(_ game: MiniGameID) {
        practiceGame = game
        show(.practicePick)
    }

    /// One game at a level, then again (a new puzzle) as often as you like.
    func startPractice(level: Int) {
        practiceLevel = min(max(level, 1), RunLevel.top)
        show(.practiceOne)
        practiceAgain()
    }

    func practiceAgain() {
        soloPanel.reset()
        practiceResult = nil
        practiceSeed = UInt64.random(in: 1...UInt64.max)
        practiceAttempt += 1
    }

    /// After a game, up or down changes the tier and plays again.
    func practiceStep(_ delta: Int) {
        guard practiceResult != nil else { return }
        practiceLevel = min(max(practiceLevel + delta, 1), RunLevel.top)
        practiceAgain()
    }

    var practiceContext: MiniGameContext {
        let attempt = practiceAttempt
        let level = RunLevel(practiceLevel)
        return MiniGameContext(
            difficulty: level.tier.difficulty,
            seed: practiceSeed,
            finish: { [weak self] outcome in
                guard let self, self.practiceAttempt == attempt, self.practiceResult == nil else { return }
                outcome == .success ? Haptics.success() : Haptics.failure()
                self.practiceResult = outcome
                self.soloPanel.reset()
            },
            penalize: { _ in }
        )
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
        lastJoin = Date()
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
        table = PartyTable()
        let lineup = players.map { player in
            PartyLineupEntry(id: player.key, team: team(of: player), startTier: 1, pair: pair(of: player))
        }
        let start = PartyStart(match: 1, seed: rng.next(), settings: settings, lineup: lineup)
        partyStart = start
        royale = settings.format.isRoyale ? RoyaleState(start: start) : nil
        screen = .match
        round = 0
        beginRound()
    }

    private func beginRound() {
        gameID = deck[round % deck.count]
        seed = UInt64.random(in: 1...UInt64.max)
        results = [:]
        qualities = [:]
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
        context.rules.scored = true
        context.score = { [weak self] quality in self?.qualities[playerID] = quality }
        return context
    }

    private func finish(_ playerID: UUID, _ result: MiniGameResult, round: Int) {
        guard round == self.round, phase == .playing, results[playerID] == nil else { return }
        record(playerID, result, seconds: max(0, phaseTime - Self.readyBeat))
        result == .success ? Haptics.success() : Haptics.failure()
    }

    /// Scores a player's game the phone party's way and puts it in the table.
    private func record(_ playerID: UUID, _ result: MiniGameResult, seconds: Double) {
        let base = PointsScoring.points(for: result, game: descriptor, tier: tier, elapsed: seconds,
                                        reported: qualities[playerID])
        results[playerID] = TVLaneResult(result: result, seconds: seconds, base: base)
        let entry = PartyResult(
            base: base,
            points: PartyRules.points(base: base, index: round, settings: settings),
            centiseconds: Int((seconds * 100).rounded()),
            won: result == .success,
            tier: tier.rawValue
        )
        table.record(entry, player: playerID.uuidString, game: round)
    }

    private func scoreRound() {
        for player in players {
            player.roundPoints = table.result(player: player.key, game: round)?.points ?? 0
            player.score = table.total(player.key)
        }
        royale?.apply(table.results(game: round))
    }

    /// Whether the game just scored was the match's last.
    private var matchIsOver: Bool {
        if let royale { return royale.isOver }
        guard round + 1 >= settings.length.games else { return false }
        // Teams level on points after the last game? Then the quicker team wins; no sudden death on the TV.
        return true
    }

    /// Everyone, best first: by total (free-for-all, Teams), or Royale's finishing order.
    var standings: [TVPlayer] {
        if let royale {
            let order = royale.ranking.flatMap(\.members)
            return players.sorted { (order.firstIndex(of: $0.key) ?? .max) < (order.firstIndex(of: $1.key) ?? .max) }
        }
        let order = table.standings(of: players.map(\.key)).map(\.id)
        return players.sorted { (order.firstIndex(of: $0.key) ?? .max) < (order.firstIndex(of: $1.key) ?? .max) }
    }

    /// Teams: each team's total (the average of its members, game by game) and play time.
    func teamTotal(_ team: PartyTeam) -> Int {
        table.teamTotal(members: players.filter { self.team(of: $0) == team }.map(\.key))
    }

    func teamGamePoints(_ team: PartyTeam) -> Int {
        table.teamScore(game: round, members: players.filter { self.team(of: $0) == team }.map(\.key))
    }

    /// Teams: the team ahead, nil when level on points and time.
    var leadingTeam: PartyTeam? {
        let left = teamTotal(.left), right = teamTotal(.right)
        if left != right { return left > right ? .left : .right }
        let members: (PartyTeam) -> [PartyPlayerID] = { team in self.players.filter { self.team(of: $0) == team }.map(\.key) }
        let leftTime = table.teamCentiseconds(members: members(.left))
        let rightTime = table.teamCentiseconds(members: members(.right))
        if leftTime != rightTime { return leftTime < rightTime ? .left : .right }
        return nil
    }

    /// The headline of the final screen.
    var winnerTitle: String {
        switch settings.format {
        case .teams:
            guard let team = leadingTeam else { return "It's a tie!" }
            return "\(team.title) win!"
        case .royaleDuos:
            guard let winner = royale?.winner else { return "" }
            let names = players.filter { winner.members.contains($0.key) }.map(\.name)
            return names.joined(separator: " & ") + " win!"
        default:
            return "\(standings.first?.name ?? "") wins!"
        }
    }

    /// What the game just scored did to a Royale player, for the board.
    func royaleEntry(of player: TVPlayer) -> RoyaleState.Entry? { royale?.entry(of: player.key) }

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
                    for player in playing where results[player.id] == nil {
                        record(player.id, .failure, seconds: timeCap)
                    }
                }
                if playing.allSatisfy({ results[$0.id] != nil }) {
                    // A moment to see how it ended before the scores.
                    let lastFinish = results.values.map(\.seconds).max() ?? 0
                    if elapsed > lastFinish + 1.2 {
                        scoreRound()
                        phase = .results
                        phaseTime = 0
                    }
                }
                // A phone that dropped out mid-game is out of this one.
                for player in playing where !player.isConnected && results[player.id] == nil {
                    record(player.id, .failure, seconds: max(0, elapsed))
                }
            case .results:
                if phaseTime >= resultsLength {
                    if matchIsOver {
                        phase = .finished
                        phaseTime = 0
                        Haptics.success(.success)
                    } else {
                        round += 1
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
        for player in playing {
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
            case .pointer?:
                if Double.random(in: 0..<1) < dt * 3 {
                    if Bool.random() {
                        player.panel.handle(.select)
                    } else {
                        let steps = [(1, 0), (-1, 0), (0, 1), (0, -1)]
                        let step = steps.randomElement()!
                        player.panel.handle(.move(dx: step.0, dy: step.1))
                    }
                }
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
        case .practiceMenu, .practicePick:
            return .message("Pick a game to practise on the TV")
        case .practiceOne:
            if let practiceResult {
                return .start(practiceResult == .success ? "You did it! Start to go again." : "Missed. Start to go again.")
            }
            return soloPanel.layout ?? .message("Ready…")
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
            if let problem = startProblem { return .message("You're in! \(problem).") }
            return .start("\(settings.format.title), \(players.count) players. Start when everyone has joined.")
        case .match:
            switch phase {
            case .intro:
                return .message("Next up: \(descriptor.title)")
            case .playing:
                if royale != nil, !playing.contains(where: { $0.id == player.id }) {
                    return .message("You're out. Watch the TV")
                }
                if let result = results[player.id] {
                    return .message(result.result == .success ? "You did it!" : "Out this round")
                }
                if isReady { return .message("Ready…") }
                return player.panel.layout ?? .message("Watch the TV")
            case .results:
                return .message(player.roundPoints > 0 ? "+\(player.roundPoints) points" : "No points this game")
            case .finished:
                return .start("\(winnerTitle) Start a new match?")
            }
        }
    }
}
