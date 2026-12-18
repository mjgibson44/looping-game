import SwiftUI

/// Lets a game be played from a remote (a phone, a game pad or the Siri Remote) on the Apple TV,
/// without the game knowing. The TV gives each player's game its own panel through the environment;
/// the shared controls (`PressButton`, `SteerSlider`, `VerticalJoystick` and Spaceship Defense's turn
/// control) list themselves on it as they draw, and the panel turns remote input into presses on them.
/// On the iPhone there's no panel and the controls work by touch as always.
///
/// A plain class on purpose: controls update their entries while they draw, and that mustn't make
/// anything redraw.
final class RemotePanel {
    struct ButtonEntry {
        var face: RemoteButtonFace
        /// Where the button sits across the screen, to number buttons left to right.
        var midX: CGFloat
        var press: () -> Void
        var release: () -> Void
    }

    struct SteerEntry {
        /// 0...1, as drawn.
        var value: Double
        var set: (Double) -> Void
    }

    private var buttons: [UUID: ButtonEntry] = [:]
    private var steer: (id: UUID, entry: SteerEntry)?
    /// Spaceship Defense: a slide spins the ship by that share of a turn.
    private var spin: (id: UUID, turn: (Double) -> Void)?
    private var sticks: [UUID: (midX: CGFloat, set: (Double) -> Void)] = [:]
    /// Buttons a remote is holding down, by number, so a release goes to the button that was pressed.
    private var held: [Int: UUID] = [:]

    // MARK: Controls list themselves

    func setButton(_ id: UUID, _ entry: ButtonEntry) { buttons[id] = entry }
    func setSteer(_ id: UUID, _ entry: SteerEntry) { steer = (id, entry) }
    func setSpin(_ id: UUID, turn: @escaping (Double) -> Void) { spin = (id, turn) }
    func setStick(_ id: UUID, midX: CGFloat, set: @escaping (Double) -> Void) { sticks[id] = (midX, set) }

    func remove(_ id: UUID) {
        buttons[id] = nil
        sticks[id] = nil
        if steer?.id == id { steer = nil }
        if spin?.id == id { spin = nil }
    }

    /// Forget every control (a new game is about to draw its own).
    func reset() {
        buttons = [:]
        sticks = [:]
        steer = nil
        spin = nil
        held = [:]
    }

    // MARK: What the remote should show

    private var orderedButtons: [(id: UUID, entry: ButtonEntry)] {
        buttons.map { ($0.key, $0.value) }.sorted { $0.entry.midX < $1.entry.midX }
    }

    private var orderedSticks: [(midX: CGFloat, set: (Double) -> Void)] {
        sticks.values.sorted { $0.midX < $1.midX }
    }

    /// The layout for this game's controls, or nil if it has none a remote can work yet.
    var layout: RemoteLayout? {
        if sticks.count >= 2 { return .twinSliders }
        if steer != nil || spin != nil { return .steer }
        if !buttons.isEmpty { return .buttons(orderedButtons.map(\.entry.face)) }
        return nil
    }

    var buttonCount: Int { buttons.count }

    // MARK: Remote input

    func handle(_ input: RemoteInput) {
        switch input {
        case .buttonDown(let index):
            let ordered = orderedButtons
            guard ordered.indices.contains(index) else { return }
            held[index] = ordered[index].id
            ordered[index].entry.press()
        case .buttonUp(let index):
            guard let id = held.removeValue(forKey: index), let entry = buttons[id] else { return }
            entry.release()
        case .steerBy(let delta):
            if let steer {
                let value = min(max(steer.entry.value + delta, 0), 1)
                self.steer?.entry.value = value
                steer.entry.set(value)
            } else {
                spin?.turn(delta)
            }
        case .stick(let index, let value):
            let ordered = orderedSticks
            guard ordered.indices.contains(index) else { return }
            ordered[index].set(min(max(value, -1), 1))
        case .start:
            break
        }
    }

    /// Steering by rate, for a game pad's stick or a held Siri Remote edge: `speed` is -1...1 of the
    /// track a second.
    func steer(rate speed: Double, dt: Double) {
        guard speed != 0 else { return }
        handle(.steerBy(speed * dt * 1.1))
    }
}

extension EnvironmentValues {
    /// The remote panel of the player this game belongs to, on the Apple TV. Nil on the iPhone.
    @Entry var remotePanel: RemotePanel? = nil
}
