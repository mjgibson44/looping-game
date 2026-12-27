import Foundation

/// One WebSocket to the relay, carrying lines of text. What happens is reported on the main actor
/// and in order: each frame as it arrives, then `onClose` once when the socket has gone, unless
/// this side closed it. A socket is used once; the connections open a new one to try again.
final class RelaySocket {
    var onText: ((String) -> Void)?
    /// Why the socket went, in a few words.
    var onClose: ((String) -> Void)?

    private let line: Line
    private var isClosed = false
    /// The relay has sent something, so the socket is known to be open.
    private var isUp = false

    /// Holds the task, and cancels it when nothing holds the line any more: a socket that is let
    /// go without `close()` must not stay open, or the relay would count its player as still there.
    private final class Line: Sendable {
        let task: URLSessionWebSocketTask

        init(_ task: URLSessionWebSocketTask) {
            self.task = task
        }

        deinit {
            task.cancel(with: .goingAway, reason: nil)
        }
    }

    /// One session for every socket. It keeps nothing, and with no network it fails at once
    /// where it could wait: the connections try again by themselves.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    init(url: URL) {
        line = Line(Self.session.webSocketTask(with: url))
    }

    func open() {
        line.task.resume()
        listen()
    }

    func send(_ text: String) {
        guard !isClosed else { return }
        line.task.send(.string(text)) { [weak self] error in
            guard let error else { return }
            let why = "send failed: \(RelaySocket.words(for: error))"
            Task { @MainActor [weak self] in self?.finish(why) }
        }
    }

    /// Closes the socket from this side. Nothing more is reported.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        onText = nil
        onClose = nil
        let line = self.line
        let task = line.task
        // A socket that never got through has nothing to say, and must not get through now.
        guard isUp else {
            task.cancel(with: .normalClosure, reason: nil)
            return
        }
        // What was sent just before (a goodbye) goes out first: frames are written in order, and
        // the socket closes once this last one has been written or has failed. The line is held
        // until then, even if this socket is let go at once.
        task.send(.string(Relay.ping)) { _ in
            withExtendedLifetime(line) { task.cancel(with: .normalClosure, reason: nil) }
        }
    }

    /// Asks for the next frame. URLSession answers off the main actor, so only the text crosses
    /// over, and the frame after it is asked for once this one has been handled.
    private func listen() {
        line.task.receive { [weak self] result in
            let text: String?
            let failure: String?
            switch result {
            case .success(.string(let string)):
                text = string
                failure = nil
            case .success:
                text = nil
                failure = nil
            case .failure(let error):
                text = nil
                failure = RelaySocket.words(for: error)
            }
            Task { @MainActor [weak self] in self?.heard(text: text, failure: failure) }
        }
    }

    private func heard(text: String?, failure: String?) {
        guard !isClosed else { return }
        if let failure {
            // The relay's own reasons for closing are 4000 and up (see relay/src/protocol.js).
            let code = line.task.closeCode.rawValue
            finish(code >= 1000 ? "\(failure) (close \(code))" : failure)
            return
        }
        isUp = true
        if let text { onText?(text) }
        if !isClosed { listen() }
    }

    /// The socket has failed: it is dropped and its owner told why.
    private func finish(_ why: String) {
        guard !isClosed else { return }
        isClosed = true
        line.task.cancel(with: .goingAway, reason: nil)
        let report = onClose
        onText = nil
        onClose = nil
        report?(why)
    }

    /// An error in a few words.
    nonisolated static func words(for error: any Error) -> String {
        let error = error as NSError
        return "\(error.domain.replacingOccurrences(of: "ErrorDomain", with: "")) \(error.code) \(error.localizedDescription.prefix(60))"
    }
}
