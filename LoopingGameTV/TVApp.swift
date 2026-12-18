import SwiftUI

@main
struct TwoThumbsUpTVApp: App {
    @State private var host = TVHost()

    var body: some Scene {
        WindowGroup {
            TVRootView(host: host)
                .onAppear {
                    Sound.prepare()
                    host.start()
                }
        }
    }
}

struct TVRootView: View {
    let host: TVHost

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch host.screen {
            case .home: TVHomeView(host: host)
            case .soloMenu: TVSoloMenuView(host: host)
            case .solo: TVSoloView(host: host)
            case .practiceMenu: TVPracticeMenuView(host: host)
            case .practicePick: TVPracticePickView(host: host)
            case .practiceOne: TVPracticeOneView(host: host)
            case .lobby:
                TVLobbyView(host: host)
                    .onExitCommand { host.show(.home) }
            case .match:
                TVMatchView(host: host)
                    .tvBack { host.backPressedInMatch() }
                    .onMoveCommand { host.remoteCommand($0) }
                    .onTapGesture { host.remoteCommand(nil) }
            }
        }
        .background(TVPressCatcher(host: host))
        .foregroundStyle(Theme.ink)
        .fontDesign(.rounded)
    }
}
