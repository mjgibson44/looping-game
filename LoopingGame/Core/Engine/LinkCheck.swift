import Foundation
import Network
import UIKit
import os

// TEMPORARY (build 138 on, with the party's journal; all of this file is out again before the app
// goes to App Review): what the phone's network looks like while a Game Center match will not
// connect, and a journal for Duel like the party's.

private let linkLog = Logger(subsystem: "com.mgibson.loopinggame", category: "link")

/// The lines a Duel's search and match leave behind, so a screenshot says where it stops.
final class LinkJournal {
    static let duel = LinkJournal()

    private(set) var lines: [String] = []

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    /// The time of day, as the journals write it.
    static func stamp() -> String { clock.string(from: Date()) }

    func note(_ line: String) {
        linkLog.info("duel: \(line, privacy: .public)")
        lines.append("\(Self.stamp()) \(line)")
        if lines.count > 40 { lines.removeFirst(lines.count - 40) }
    }

    /// The last error a match failed with, in full (see `full`), for the top of the journals: the
    /// one-line form cuts off the part that says why.
    private(set) static var lastError: [String] = []

    static func keep(_ lines: [String]) {
        guard !lines.isEmpty else { return }
        lastError = ["last match error, \(stamp()):"] + lines
    }

    /// Everything an error says about itself, cut into journal lines: Swift's own description,
    /// which for one of Apple's Swift errors names the case and what it carries, and what the
    /// NSError holds.
    nonisolated static func full(_ error: any Error) -> [String] {
        var parts = [String(describing: error)]
        let mirrored = String(reflecting: error)
        if mirrored != parts[0] { parts.append(mirrored) }
        let userInfo = (error as NSError).userInfo
        if !userInfo.isEmpty, !parts[0].hasPrefix("Error Domain=") { parts.append("userInfo \(userInfo)") }
        let text = parts.joined(separator: " | ").split(whereSeparator: \.isNewline).joined(separator: " ")
        var lines: [String] = []
        var rest = Substring(text)
        while !rest.isEmpty, lines.count < 200 {
            lines.append(String(rest.prefix(64)))
            rest = rest.dropFirst(64)
        }
        // Apple's errors put the underlying reason last, so a long text keeps its end.
        if lines.count > 14 { lines = Array(lines.prefix(4)) + ["(cut)"] + Array(lines.suffix(9)) }
        return lines
    }

    /// An error in a few words.
    nonisolated static func short(_ error: any Error) -> String {
        let error = error as NSError
        return "\(error.domain.replacingOccurrences(of: "ErrorDomain", with: "")) \(error.code) \(error.localizedDescription.prefix(60))"
    }
}

/// The phone's network, and whether iOS lets this app reach the local network (Settings, Privacy &
/// Security, Local Network). Two phones on one Wi-Fi reach each other over the local network, and
/// Game Center's matches run inside the app, so a refusal there could be what stops them.
///
/// The check is the usual one: publish a Bonjour service and look for it. iOS asks the player the
/// first time; found means allowed, and a refusal comes back as the browser waiting on
/// "PolicyDenied".
final class NetCheck {
    static let shared = NetCheck()

    private static let service = "_ttucheck._tcp"

    private var path = "not read yet"
    private var askedAt = "never"
    private var browse = "no answer"
    private var publish = "no answer"
    private var monitor: NWPathMonitor?
    private var browser: NWBrowser?
    private var listener: NWListener?

    /// For the top of a journal.
    var lines: [String] {
        [
            "iOS \(UIDevice.current.systemVersion), net: \(path)",
            "local net \(askedAt): browse \(browse), publish \(publish)",
        ]
    }

    /// Call when the Multiplayer menu opens, so iOS asks before a search is out and not during one.
    func start() {
        watchPath()
        askLocalNetwork()
    }

    private func watchPath() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            let text = NetCheck.describe(path)
            Task { @MainActor in NetCheck.shared.path = text }
        }
        monitor.start(queue: .main)
        self.monitor = monitor
    }

    nonisolated private static func describe(_ path: NWPath) -> String {
        guard path.status == .satisfied else { return "none" }
        var parts = path.availableInterfaces.map { "\($0.name) \(kind($0.type))" }
        if path.isExpensive { parts.append("expensive") }
        if path.isConstrained { parts.append("Low Data Mode") }
        parts.append(path.supportsIPv4 && path.supportsIPv6 ? "v4+v6" : path.supportsIPv6 ? "v6 only" : "v4 only")
        return parts.joined(separator: ", ")
    }

    nonisolated private static func kind(_ type: NWInterface.InterfaceType) -> String {
        switch type {
        case .wifi: return "Wi-Fi"
        case .cellular: return "cellular"
        case .wiredEthernet: return "wired"
        case .loopback: return "loopback"
        case .other: return "VPN/other"
        @unknown default: return "unknown"
        }
    }

    private func askLocalNetwork() {
        // One check at a time; a new one each time the menu opens, since the setting can change.
        guard browser == nil else { return }
        askedAt = LinkJournal.stamp()
        browse = "no answer"
        publish = "no answer"

        let browser = NWBrowser(for: .bonjour(type: Self.service, domain: nil), using: .tcp)
        browser.stateUpdateHandler = { state in
            var answer: String?
            switch state {
            case .waiting(let error): answer = "REFUSED (\(error))"
            case .failed(let error): answer = "failed (\(error))"
            default: break
            }
            guard let answer else { return }
            Task { @MainActor in NetCheck.shared.browsed(answer) }
        }
        browser.browseResultsChangedHandler = { results, _ in
            guard !results.isEmpty else { return }
            Task { @MainActor in NetCheck.shared.browsed("ALLOWED") }
        }
        browser.start(queue: .main)
        self.browser = browser

        guard let listener = try? NWListener(using: .tcp) else {
            publish = "no listener"
            return
        }
        listener.service = NWListener.Service(name: "ttu-\(UUID().uuidString.prefix(8))", type: Self.service)
        listener.newConnectionHandler = { $0.cancel() }
        listener.serviceRegistrationUpdateHandler = { change in
            guard case .add = change else { return }
            Task { @MainActor in NetCheck.shared.published("done") }
        }
        listener.stateUpdateHandler = { state in
            var answer: String?
            switch state {
            case .waiting(let error): answer = "waiting (\(error))"
            case .failed(let error): answer = "failed (\(error))"
            default: break
            }
            guard let answer else { return }
            Task { @MainActor in NetCheck.shared.published(answer) }
        }
        listener.start(queue: .main)
        self.listener = listener
    }

    private func published(_ answer: String) {
        guard browser != nil else { return }
        publish = "\(answer) \(LinkJournal.stamp())"
        linkLog.info("local network publish: \(answer, privacy: .public)")
    }

    /// The browser's answer settles the check, so the service comes down again.
    private func browsed(_ answer: String) {
        guard browser != nil else { return }
        browse = "\(answer) \(LinkJournal.stamp())"
        linkLog.info("local network browse: \(answer, privacy: .public)")
        browser?.cancel()
        listener?.cancel()
        browser = nil
        listener = nil
    }
}
