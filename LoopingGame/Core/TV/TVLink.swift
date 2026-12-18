import Foundation
import Network

/// One TCP connection between a phone and the TV, carrying `TVMessage`s. Callbacks arrive on the
/// main actor.
final class TVLink {
    let connection: NWConnection
    var onMessage: (TVMessage) -> Void = { _ in }
    /// Called once when the connection is ready.
    var onReady: () -> Void = {}
    /// Called once when the connection fails or closes.
    var onClose: () -> Void = {}

    private var reader = TVMessageReader()
    private var closed = false

    init(connection: NWConnection) {
        self.connection = connection
    }

    /// TCP with Nagle off, so a tap goes out at once.
    static var parameters: NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in self?.handle(state) }
        }
        connection.start(queue: .main)
        receive()
    }

    func send(_ message: TVMessage) {
        guard !closed else { return }
        connection.send(content: message.framed(), completion: .contentProcessed { _ in })
    }

    func close() {
        guard !closed else { return }
        closed = true
        connection.cancel()
        onClose()
    }

    private func handle(_ state: NWConnection.State) {
        switch state {
        case .ready: onReady()
        case .failed, .cancelled: close()
        default: break
        }
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            Task { @MainActor in
                guard let self else { return }
                if let data, !data.isEmpty {
                    for message in self.reader.append(data) { self.onMessage(message) }
                }
                if isComplete || error != nil {
                    self.close()
                } else {
                    self.receive()
                }
            }
        }
    }
}
