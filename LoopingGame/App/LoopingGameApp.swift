import SwiftUI

@main
struct LoopingGameApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

struct RootView: View {
    private enum Screen { case home, run, practice }

    /// Debug builds accept `-pool <id,id,...>` to run only some games (handy for testing one game in a real run).
    static var runConfig: RunConfig {
        var config = RunConfig()
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-pool"), index + 1 < arguments.count {
            let ids = arguments[index + 1].split(separator: ",").compactMap { MiniGameID(rawValue: String($0)) }
            if !ids.isEmpty { config.pool = ids }
        }
        #endif
        return config
    }

    @State private var screen = Screen.home

    var body: some View {
        Group {
            switch screen {
            case .home:
                HomeView(onPlay: { screen = .run }, onPractice: { screen = .practice })
            case .run:
                RunView(config: Self.runConfig, onExit: { screen = .home })
            case .practice:
                PracticeView(onExit: { screen = .home })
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
