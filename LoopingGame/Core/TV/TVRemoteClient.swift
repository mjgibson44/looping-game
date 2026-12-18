import Foundation
import Network
import Observation

/// The phone's side of playing on the Apple TV: finds TVs on the Wi-Fi, joins one, and passes the
/// thumbs' input along. The TV decides everything; the phone just draws the controls it's told to.
@Observable
final class TVRemoteClient {
    struct FoundTV: Identifiable, Equatable {
        let code: String
        let endpoint: NWEndpoint
        var id: String { code }
    }

    enum State: Equatable {
        case searching
        case connecting(String)
        case connected(player: Int, colorIndex: Int)
        case failed(String)
    }

    private(set) var state = State.searching
    private(set) var found: [FoundTV] = []
    private(set) var layout = RemoteLayout.message("Joining…")
    private(set) var tvCode: String?

    private var browser: NWBrowser?
    private var link: TVLink?

    func startBrowsing() {
        browser?.cancel()
        let browser = NWBrowser(for: .bonjour(type: TVRemote.serviceType, domain: nil), using: TVLink.parameters)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let endpoints = results.map(\.endpoint)
            Task { @MainActor in self?.update(endpoints) }
        }
        browser.stateUpdateHandler = { [weak self] state in
            if case .failed(let error) = state {
                Task { @MainActor in self?.state = .failed("Couldn't look for TVs: \(error.localizedDescription)") }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    private func update(_ endpoints: [NWEndpoint]) {
        found = endpoints.compactMap { endpoint -> FoundTV? in
            guard case .service(let name, _, _, _) = endpoint,
                  let code = TVRemote.code(fromServiceName: name) else { return nil }
            return FoundTV(code: code, endpoint: endpoint)
        }
        .sorted { $0.code < $1.code }
    }

    func join(_ tv: FoundTV, name: String) {
        link?.close()
        state = .connecting(tv.code)
        tvCode = tv.code
        let link = TVLink(connection: NWConnection(to: tv.endpoint, using: TVLink.parameters))
        link.onReady = { [weak link] in
            link?.send(.hello(name: name, version: TVRemote.protocolVersion))
        }
        link.onMessage = { [weak self] message in self?.receive(message) }
        link.onClose = { [weak self] in
            guard let self, self.link === link else { return }
            self.link = nil
            if case .failed = self.state { return }
            self.state = .failed("Lost the TV. Check you're on the same Wi-Fi.")
        }
        self.link = link
        link.start()
    }

    func send(_ input: RemoteInput) {
        link?.send(.input(input))
    }

    func leave() {
        let link = self.link
        self.link = nil
        link?.close()
        state = .searching
        layout = .message("Joining…")
    }

    func stop() {
        leave()
        browser?.cancel()
        browser = nil
    }

    private func receive(_ message: TVMessage) {
        switch message {
        case .welcome(let player, let colorIndex):
            state = .connected(player: player, colorIndex: colorIndex)
        case .rejected(let reason):
            state = .failed(reason)
            let link = self.link
            self.link = nil
            link?.close()
        case .layout(let layout):
            self.layout = layout
        case .hello, .input:
            break
        }
    }
}
