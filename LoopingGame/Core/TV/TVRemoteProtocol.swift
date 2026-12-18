import Foundation

/// The language a phone and the Apple TV app speak when the phone is a remote. Shared by both apps.
///
/// The TV advertises itself on the local network (Bonjour, `serviceType`) with its 4-letter room code
/// in the service name. A phone that joins says hello with a name, the TV answers with the player's
/// slot and colour, and from then on the TV tells the phone which control layout to draw
/// (`RemoteLayout`) and the phone sends what the thumbs do (`RemoteInput`).
enum TVRemote {
    /// Bonjour type. Listed under `NSBonjourServices` in both apps' Info.plist.
    static let serviceType = "_ttutv._tcp"
    /// Bumped when the messages change, so an old phone and a new TV turn each other away.
    static let protocolVersion = 2
    /// The service name is "Two Thumbs Up TV ABCD"; the code is the last word.
    static let serviceNamePrefix = "Two Thumbs Up TV"

    static func serviceName(code: String) -> String { "\(serviceNamePrefix) \(code)" }

    static func code(fromServiceName name: String) -> String? {
        guard name.hasPrefix(serviceNamePrefix) else { return nil }
        let code = name.dropFirst(serviceNamePrefix.count).trimmingCharacters(in: .whitespaces)
        return code.isEmpty ? nil : code
    }

    /// Four letters without look-alikes (no I, O, 0, 1).
    static func makeCode() -> String {
        let letters = Array("ABCDEFGHJKLMNPQRSTUVWXYZ")
        return String((0..<4).map { _ in letters.randomElement()! })
    }
}

/// What a remote's thumbs did. Buttons are numbered left to right as the TV listed them.
enum RemoteInput: Codable, Equatable, Sendable {
    case buttonDown(Int)
    case buttonUp(Int)
    /// Slide along the steering strip: a share of the strip's travel (a full-width slide is 1).
    case steerBy(Double)
    /// A twin slider, -1 (down) ... 1 (up), 0 when let go. `index` 0 is the left one.
    case stick(index: Int, value: Double)
    /// Tap-the-board games: move the highlight one step (`dx`, `dy` are -1, 0 or 1; down is +1).
    case move(dx: Int, dy: Int)
    /// Tap-the-board games: tap the highlighted spot.
    case select
    /// The "Start" button on the lobby and results screens.
    case start
}

/// One button the phone should draw: its label and SF Symbol, as the game's own button shows them.
struct RemoteButtonFace: Codable, Equatable, Hashable, Sendable {
    var title: String
    var systemImage: String?
    var isEnabled: Bool = true
}

/// Which controls the phone shows right now.
enum RemoteLayout: Codable, Equatable, Sendable {
    /// Nothing to press: show `message` (between games, waiting for others).
    case message(String)
    /// The lobby or the results: show `message` and a big Start button.
    case start(String)
    /// One button fills the screen; two or more split it into columns, left to right.
    case buttons([RemoteButtonFace])
    /// A wide strip to slide a thumb along (Slalom, Bricks, Spaceship Defense).
    case steer
    /// Two tall halves, each slid up and down by its own thumb (Ice Cold Beer).
    case twinSliders
    /// A swipe pad: swipe to move the highlight on the board, tap to pick (the puzzle games).
    case pointer
}

/// Everything that goes over the wire, in either direction.
enum TVMessage: Codable, Equatable, Sendable {
    // Phone to TV
    case hello(name: String, version: Int)
    case input(RemoteInput)
    // TV to phone
    case welcome(player: Int, colorIndex: Int)
    case rejected(String)
    case layout(RemoteLayout)

    /// 4-byte big-endian length, then the JSON.
    func framed() -> Data {
        let body = (try? JSONEncoder().encode(self)) ?? Data()
        var length = UInt32(body.count).bigEndian
        var data = Data(bytes: &length, count: 4)
        data.append(body)
        return data
    }
}

/// Splits a byte stream back into messages. Feed it whatever the connection delivers.
struct TVMessageReader {
    private var buffer = Data()

    mutating func append(_ data: Data) -> [TVMessage] {
        buffer.append(data)
        var messages: [TVMessage] = []
        while buffer.count >= 4 {
            let length = buffer.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
            guard length < 1_000_000 else { buffer.removeAll(); break }
            guard buffer.count >= 4 + length else { break }
            let body = buffer.subdata(in: buffer.startIndex + 4 ..< buffer.startIndex + 4 + length)
            buffer.removeSubrange(buffer.startIndex ..< buffer.startIndex + 4 + length)
            if let message = try? JSONDecoder().decode(TVMessage.self, from: body) {
                messages.append(message)
            }
        }
        return messages
    }
}
