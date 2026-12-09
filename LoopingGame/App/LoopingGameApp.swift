import SwiftUI

@main
struct LoopingGameApp: App {
    init() {
        StatsMigration.run()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

struct RootView: View {
    private enum Screen { case home, run, duel, party, practice }

    /// Debug builds accept `-pool <id,id,...>` to run only some games (handy for testing one game in a real run),
    /// and `-startingTime <seconds>` to start with a smaller bank (handy for reaching sudden death).
    static func runConfig(for mode: RunMode) -> RunConfig {
        var config = RunConfig(mode: mode)
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-pool"), index + 1 < arguments.count {
            let ids = arguments[index + 1].split(separator: ",").compactMap { MiniGameID(rawValue: String($0)) }
            if !ids.isEmpty { config.pool = ids }
        }
        if let index = arguments.firstIndex(of: "-startingTime"), index + 1 < arguments.count,
           let seconds = TimeInterval(arguments[index + 1]) {
            config.startingTime = seconds
        }
        // A pretend score for screenshots. The run saves nothing, so it can't set a best score.
        if let index = arguments.firstIndex(of: "-startingScore"), index + 1 < arguments.count,
           let score = Int(arguments[index + 1]) {
            config.startingScore = score
            config.recordsStats = false
        }
        #endif
        return config
    }

    /// Debug builds accept `-practice <id>` (and optionally `-tier 1...6` and `-rules Timed|Lives|"Lives Expert"|Points`)
    /// to open straight into one game in Practice.
    static var practiceLaunch: (id: MiniGameID, tier: Tier, rules: PracticeView.Rules)? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-practice"), index + 1 < arguments.count,
              let id = MiniGameID(rawValue: arguments[index + 1]) else { return nil }
        var tier = Tier.one
        if let tierIndex = arguments.firstIndex(of: "-tier"), tierIndex + 1 < arguments.count,
           let value = Int(arguments[tierIndex + 1]), let parsed = Tier(rawValue: value) {
            tier = parsed
        }
        var rules = PracticeView.Rules.standard
        if let rulesIndex = arguments.firstIndex(of: "-rules"), rulesIndex + 1 < arguments.count,
           let parsed = PracticeView.Rules(rawValue: arguments[rulesIndex + 1]) {
            rules = parsed
        }
        return (id, tier, rules)
        #else
        return nil
        #endif
    }

    /// Debug builds accept `-duelBot points|tugOfWar` (and optionally `-difficulty`) to open straight
    /// into a duel against the bot.
    static var duelBotLaunch: DuelSettings? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        func value(_ flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        guard let format = value("-duelBot").flatMap(DuelFormat.init(rawValue:)) else { return nil }
        return DuelSettings(format: format,
                            difficulty: value("-difficulty").flatMap(RunDifficulty.init(rawValue:)) ?? .classic)
        #else
        return nil
        #endif
    }

    /// Debug builds accept `-partyBots <n>` to open straight into a party lobby with that many bots.
    static var partyBotsLaunch: Int? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-partyBots"), index + 1 < arguments.count else { return nil }
        return Int(arguments[index + 1])
        #else
        return nil
        #endif
    }

    /// The party `-partyBots <n>` opens. Add `-partyFormat freeForAll|teams|duels` to pick its format.
    static var partyBotsRoom: PartyRoom? {
        guard let count = partyBotsLaunch else { return nil }
        let room = PartyRoom(.bots(count))
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-partyFormat"), index + 1 < arguments.count,
           let format = PartyFormat(rawValue: arguments[index + 1]) {
            room.session.setFormat(format)
        }
        return room
    }

    /// Debug builds accept `-daily classic|expert|marathon|gauntlet` (Puzzle Precision and Golden Thumb go by their
    /// old raw values) to open straight into today's challenge without
    /// using a try or saving the score (add `-startingScore <n>` to start further up its climb).
    static var dailyLaunch: DailyChallenge? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-daily"), index + 1 < arguments.count,
              let kind = DailyKind(rawValue: arguments[index + 1]) else { return nil }
        return DailyChallenge(kind: kind)
        #else
        return nil
        #endif
    }

    /// A try at a daily challenge. It keeps its own best, apart from the solo modes' scores.
    static func dailyConfig(for challenge: DailyChallenge) -> RunConfig {
        var config = runConfig(for: challenge.kind.mode)
        config.play(challenge)
        if dailyLaunch != nil { config.recordsStats = false }
        return config
    }

    /// Debug builds accept `-run` to open straight into a Classic Timed run (for store screenshots).
    static var runLaunch: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-run")
        #else
        return false
        #endif
    }

    @State private var screen = practiceLaunch != nil ? Screen.practice
        : duelBotLaunch != nil ? Screen.duel
        : partyBotsLaunch != nil ? Screen.party
        : runLaunch || dailyLaunch != nil ? Screen.run : Screen.home
    @State private var mode = runLaunch ? RunMode.standard : RunModeStore.last
    @State private var duel: (connection: DuelConnection, settings: DuelSettings)? = {
        #if DEBUG
        if let settings = duelBotLaunch { return (BotDuelConnection(), settings) }
        #endif
        return nil
    }()

    @State private var daily = dailyLaunch
    @Environment(\.scenePhase) private var scenePhase
    @State private var party: PartyRoom? = partyBotsRoom

    var body: some View {
        Group {
            switch screen {
            case .home:
                HomeView(onPlay: { daily = nil; mode = $0; screen = .run },
                         onDaily: { daily = $0; screen = .run },
                         onDuel: { duel = ($0, $1); screen = .duel },
                         onParty: { party = PartyRoom($0); screen = .party },
                         onPractice: { screen = .practice })
            case .run:
                RunView(config: daily.map(Self.dailyConfig(for:)) ?? Self.runConfig(for: mode),
                        onExit: { screen = .home })
            case .duel:
                if let duel {
                    DuelView(connection: duel.connection, settings: duel.settings, onExit: {
                        self.duel = nil
                        screen = .home
                    })
                }
            case .party:
                if let party {
                    PartyView(room: party, onExit: {
                        self.party = nil
                        screen = .home
                    })
                }
            case .practice:
                PracticeView(onExit: { screen = .home }, initialTier: Self.practiceLaunch?.tier ?? .one,
                             initialGame: Self.practiceLaunch?.id, initialRules: Self.practiceLaunch?.rules ?? .standard)
            }
        }
        .foregroundStyle(Theme.ink)
        .tint(Theme.accent)
        .background(AppBackground())
        // A game owns the whole screen: no clock or battery across the top.
        .statusBarHidden()
        .onAppear {
            Sound.prepare()
            GameCenter.shared.authenticate()
            PlayStore.shared.start()
        }
        // A new day tops the free plays up while the app was in the background.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { PlayStore.shared.refresh() }
        }
        // Game buttons sit near the bottom edge; without this iOS delays their touches
        // while it checks for the home-indicator swipe, which breaks press-and-hold.
        .defersSystemGestures(on: .bottom)
    }
}
