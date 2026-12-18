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
            case .lobby: TVLobbyView(host: host)
            case .match: TVMatchView(host: host)
            }
        }
        .foregroundStyle(Theme.ink)
        .fontDesign(.rounded)
    }
}
