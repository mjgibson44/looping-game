import SwiftUI
import Observation

/// Which spot on the board a remote's highlight is on, in the tap-the-board games. Observable, so
/// the highlighted spot redraws its ring as the highlight moves.
@Observable
final class RemoteCursor {
    var focused: UUID?
}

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

    /// Tap-the-board games: every spot that can be tapped, where it sits on screen and what a tap
    /// does. A remote moves a highlight between them (`cursor`) and clicks the highlighted one.
    struct TargetEntry {
        var frame: CGRect
        var isEnabled: Bool
        /// Where the highlight starts (the 5 on a number pad).
        var isPreferred = false
        var tap: () -> Void
    }

    private var targets: [UUID: TargetEntry] = [:]
    let cursor = RemoteCursor()
    /// Buttons a remote is holding down, by number, so a release goes to the button that was pressed.
    private var held: [Int: UUID] = [:]

    // MARK: Controls list themselves

    func setButton(_ id: UUID, _ entry: ButtonEntry) { buttons[id] = entry }
    func setSteer(_ id: UUID, _ entry: SteerEntry) { steer = (id, entry) }
    func setSpin(_ id: UUID, turn: @escaping (Double) -> Void) { spin = (id, turn) }
    func setStick(_ id: UUID, midX: CGFloat, set: @escaping (Double) -> Void) { sticks[id] = (midX, set) }
    func setTarget(_ id: UUID, _ entry: TargetEntry) {
        targets[id] = entry
        // A new board starts with a spot highlighted, so the first click can pick straight away.
        if cursor.focused == nil, !autoFocusPending {
            autoFocusPending = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.autoFocusPending = false
                if self.cursor.focused == nil { self.cursor.focused = self.firstTarget() }
            }
        }
    }

    private var autoFocusPending = false

    func remove(_ id: UUID) {
        buttons[id] = nil
        sticks[id] = nil
        targets[id] = nil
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
        targets = [:]
        if cursor.focused != nil { cursor.focused = nil }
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
        if !targets.isEmpty { return .pointer }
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
        case .move(let dx, let dy):
            moveCursor(dx: dx, dy: dy)
        case .select:
            selectCursor()
        case .start:
            break
        }
    }

    // MARK: The highlight

    private var liveTargets: [(id: UUID, entry: TargetEntry)] {
        targets.filter { $0.value.isEnabled && !$0.value.frame.isEmpty }.map { ($0.key, $0.value) }
    }

    /// The spot to start from: the preferred one, or the one nearest the top left.
    private func firstTarget() -> UUID? {
        let live = liveTargets
        if let preferred = live.first(where: { $0.entry.isPreferred }) { return preferred.id }
        return live.min { a, b in
            let ra = (a.entry.frame.midY / 40).rounded(), rb = (b.entry.frame.midY / 40).rounded()
            return ra != rb ? ra < rb : a.entry.frame.midX < b.entry.frame.midX
        }?.id
    }

    /// Moves the highlight to the nearest spot in a direction (`dx`, `dy` are -1, 0 or 1; down is +1).
    private func moveCursor(dx: Int, dy: Int) {
        let live = liveTargets
        guard let current = cursor.focused, let from = live.first(where: { $0.id == current }) else {
            cursor.focused = firstTarget()
            if cursor.focused != nil { Sound.play(.tick) }
            return
        }
        let origin = CGPoint(x: from.entry.frame.midX, y: from.entry.frame.midY)
        var best: (id: UUID, score: CGFloat)?
        for candidate in live where candidate.id != current {
            let x = candidate.entry.frame.midX - origin.x
            let y = candidate.entry.frame.midY - origin.y
            let along = x * CGFloat(dx) + y * CGFloat(dy)
            let across = abs(dx != 0 ? y : x)
            guard along > 1 else { continue }
            let score = along + across * 2
            if best == nil || score < best!.score { best = (candidate.id, score) }
        }
        if let best {
            cursor.focused = best.id
            Sound.play(.tick)
        }
    }

    /// Taps the highlighted spot, or highlights a first one.
    private func selectCursor() {
        guard let current = cursor.focused, let entry = targets[current], entry.isEnabled else {
            cursor.focused = firstTarget()
            return
        }
        entry.tap()
    }

    /// Steering by rate, for a game pad's stick or a held Siri Remote edge: `speed` is -1...1 of the
    /// track a second.
    func steer(rate speed: Double, dt: Double) {
        guard speed != 0 else { return }
        handle(.steerBy(speed * dt * 1.1))
    }
}

/// Lets a remote tap this spot on the board (see `RemotePanel`): it lists itself with what a tap
/// does, and draws a ring while the remote's highlight is on it. Nothing on the iPhone.
private struct RemoteTargetModifier: ViewModifier {
    var isEnabled: Bool
    var isPreferred: Bool
    var cornerRadius: CGFloat
    let tap: () -> Void
    @Environment(\.remotePanel) private var remotePanel
    @State private var id = UUID()
    @State private var frame = CGRect.zero

    @ViewBuilder
    func body(content: Content) -> some View {
        if let remotePanel {
            let _ = remotePanel.setTarget(id, RemotePanel.TargetEntry(frame: frame, isEnabled: isEnabled, isPreferred: isPreferred, tap: tap))
            content
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame = $0 }
                .overlay {
                    if remotePanel.cursor.focused == id {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(Theme.accent, lineWidth: 6)
                            .padding(-5)
                            .allowsHitTesting(false)
                    }
                }
                .onDisappear { remotePanel.remove(id) }
        } else {
            content
        }
    }
}

extension View {
    /// A spot a remote can highlight and click (tap-the-board games on the Apple TV).
    func remoteTarget(isEnabled: Bool = true, isPreferred: Bool = false, cornerRadius: CGFloat = 12,
                      tap: @escaping () -> Void) -> some View {
        modifier(RemoteTargetModifier(isEnabled: isEnabled, isPreferred: isPreferred, cornerRadius: cornerRadius, tap: tap))
    }

    /// On the Apple TV the remote is the control, so a game's on-screen buttons, sliders and sticks
    /// take no room and aren't drawn; they still list themselves on the player's `RemotePanel`.
    /// `keepsWidth` leaves the width alone, so a row of buttons keeps its left-to-right order.
    @ViewBuilder
    func hiddenOnTV(keepsWidth: Bool = true) -> some View {
        #if os(tvOS)
        if keepsWidth {
            frame(height: 0).opacity(0).allowsHitTesting(false)
        } else {
            frame(width: 0, height: 0).opacity(0).allowsHitTesting(false)
        }
        #else
        self
        #endif
    }
}

extension EnvironmentValues {
    /// The remote panel of the player this game belongs to, on the Apple TV. Nil on the iPhone.
    @Entry var remotePanel: RemotePanel? = nil
}
