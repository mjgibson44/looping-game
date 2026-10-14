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

    @State private var screen = Screen.home

    var body: some View {
        Group {
            switch screen {
            case .home:
                HomeView(onPlay: { screen = .run }, onPractice: { screen = .practice })
            case .run:
                RunView(onExit: { screen = .home })
            case .practice:
                PracticeView(onExit: { screen = .home })
            }
        }
        .background(Theme.background)
        // Game buttons sit near the bottom edge; without this iOS delays their touches
        // while it checks for the home-indicator swipe, which breaks press-and-hold.
        .defersSystemGestures(on: .bottom)
    }
}
