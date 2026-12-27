import Foundation
import os

private let linkLog = Logger(subsystem: "com.mgibson.loopinggame", category: "link")

/// What a multiplayer connection does, as lines in the phone's own log (Console on a Mac with the
/// phone attached, or a sysdiagnose), so that a connection that fails on someone's network can be
/// looked into. Nothing here is shown to the player and nothing leaves the phone.
enum LinkLog {
    /// A line about a duel's search or its link.
    static func duel(_ line: String) {
        linkLog.info("duel: \(line, privacy: .public)")
    }

    /// A line about a party's connection.
    static func party(_ code: String, _ line: String) {
        linkLog.info("party \(code, privacy: .public): \(line, privacy: .public)")
    }

    /// An error in a few words.
    nonisolated static func short(_ error: any Error) -> String {
        let error = error as NSError
        return "\(error.domain.replacingOccurrences(of: "ErrorDomain", with: "")) \(error.code) \(error.localizedDescription.prefix(60))"
    }
}
