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
    private enum Screen { case home, run, duel, practice }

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
        #endif
        return config
    }

    /// Debug builds accept `-practice <id>` (and optionally `-tier 1...6` and `-rules Timed|Lives|"Lives Expert"|Infinite|Points`)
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

    /// Debug builds accept `-duelBot showdown|tugOfWar` (and optionally `-pack`, `-difficulty`) to open straight
    /// into a duel against the bot.
    static var duelBotLaunch: DuelSettings? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        func value(_ flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        guard let format = value("-duelBot").flatMap(DuelFormat.init(rawValue:)) else { return nil }
        return DuelSettings(format: format, pack: value("-pack").flatMap(GamePack.init(rawValue:)) ?? .all,
                            difficulty: value("-difficulty").flatMap(RunDifficulty.init(rawValue:)) ?? .classic)
        #else
        return nil
        #endif
    }

    @State private var screen = practiceLaunch == nil ? (duelBotLaunch == nil ? Screen.home : Screen.duel) : Screen.practice
    @State private var mode = RunModeStore.last.normalized
    @State private var duel: (connection: DuelConnection, settings: DuelSettings)? = {
        #if DEBUG
        if let settings = duelBotLaunch { return (BotDuelConnection(), settings) }
        #endif
        return nil
    }()

    var body: some View {
        Group {
            switch screen {
            case .home:
                HomeView(onPlay: { mode = $0; screen = .run },
                         onDuel: { duel = ($0, $1); screen = .duel },
                         onPractice: { screen = .practice })
            case .run:
                RunView(config: Self.runConfig(for: mode), onExit: { screen = .home })
            case .duel:
                if let duel {
                    DuelView(connection: duel.connection, settings: duel.settings, onExit: {
                        self.duel = nil
                        screen = .home
                    })
                }
            case .practice:
                PracticeView(onExit: { screen = .home }, initialTier: Self.practiceLaunch?.tier ?? .one,
                             initialGame: Self.practiceLaunch?.id, initialRules: Self.practiceLaunch?.rules ?? .standard)
            }
        }
        .background(AppBackground())
        .onAppear {
            Sound.prepare()
            GameCenter.shared.authenticate()
        }
        // Game buttons sit near the bottom edge; without this iOS delays their touches
        // while it checks for the home-indicator swipe, which breaks press-and-hold.
        .defersSystemGestures(on: .bottom)
    }
}
