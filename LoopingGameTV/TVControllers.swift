import GameController

/// Reads the Siri Remote and game pads every frame and turns them into the same `RemoteInput` a phone
/// sends, so a game never knows which kind of remote is playing it.
///
/// Siri Remote ("one thumb"): a click presses a button. With two or three buttons on screen, where
/// the thumb rests when it clicks picks which: the left or bottom edge is the first button, the right
/// or top edge the last, the middle the middle one. Sliding along the touch surface steers. In Ice
/// Cold Beer the thumb is a stick: up and down raise and lower the bar, left and right tilt it.
/// Play/Pause starts the match.
///
/// Game pads: A, B, X, Y, the shoulders and the d-pad press buttons (left ones the first button, right
/// ones the last, A the main one). The left stick steers; in Ice Cold Beer the two sticks are the two
/// sides of the bar. Menu starts the match.
struct TVControllers {
    private struct State {
        /// Physical buttons down last frame.
        var down: Set<String> = []
        /// Which on-screen button each held physical button pressed.
        var held: [String: Int] = [:]
        var lastTouchX: Float?
        var sticks: [Double] = [0, 0]
        /// Tap-the-board games: where a swipe on the Siri Remote started, and a pad stick's last step.
        var swipeAnchor: (x: Float, y: Float)?
        /// After a click, the thumb must lift before it can swipe again.
        var swipeBlocked = false
        var stickStep: (dx: Int, dy: Int) = (0, 0)
    }

    private var states: [ObjectIdentifier: State] = [:]
    private var configured: Set<ObjectIdentifier> = []

    mutating func poll(host: TVHost, dt: Double) {
        for controller in GCController.controllers() {
            let key = ObjectIdentifier(controller)
            if !configured.contains(key) {
                configured.insert(key)
                if let micro = controller.microGamepad {
                    micro.reportsAbsoluteDpadValues = true
                    micro.allowsRotation = false
                }
            }
            var state = states[key] ?? State()
            let now = pressedButtons(controller)
            let pressed = now.subtracting(state.down)
            let released = state.down.subtracting(now)
            state.down = now

            // Solo takes any remote; a match only the players who joined.
            let panel: RemotePanel
            let deliver: (RemoteInput) -> Void
            if host.screen == .practiceOne, host.practiceResult != nil {
                // After a practice game the main button goes again.
                if pressed.contains("click") || pressed.contains("a") || pressed.contains("start") { host.practiceAgain() }
                states[key] = state
                continue
            }
            if host.usesSoloPanel {
                panel = host.soloPanel
                deliver = { host.handleSolo($0) }
            } else if let player = host.player(for: controller) {
                panel = player.panel
                deliver = { host.handle($0, from: player) }
            } else {
                // Not playing yet: the main button joins (in the lobby).
                if pressed.contains("a") || pressed.contains("click") { host.addController(controller) }
                states[key] = state
                continue
            }

            if pressed.contains("start") { host.startPressed() }

            switch panel.layout {
            case .buttons(let faces)?:
                let count = faces.count
                for name in pressed {
                    guard let index = buttonIndex(for: name, controller: controller, count: count) else { continue }
                    state.held[name] = index
                    deliver(.buttonDown(index))
                }
                for name in released {
                    guard let index = state.held.removeValue(forKey: name) else { continue }
                    deliver(.buttonUp(index))
                }
            case .steer?:
                if let pad = controller.extendedGamepad {
                    var speed = Double(pad.leftThumbstick.xAxis.value)
                    if pad.dpad.left.isPressed { speed = -1 }
                    if pad.dpad.right.isPressed { speed = 1 }
                    if abs(speed) > 0.12 { deliver(.steerBy(speed * dt * 1.1)) }
                } else if let micro = controller.microGamepad {
                    let x = micro.dpad.xAxis.value
                    let touching = x != 0 || micro.dpad.yAxis.value != 0
                    if touching, let last = state.lastTouchX {
                        deliver(.steerBy(Double(x - last) * 0.6))
                    }
                    state.lastTouchX = touching ? x : nil
                }
            case .twinSliders?:
                var left = 0.0
                var right = 0.0
                if let pad = controller.extendedGamepad {
                    left = Double(pad.leftThumbstick.yAxis.value)
                    right = Double(pad.rightThumbstick.yAxis.value)
                } else if let micro = controller.microGamepad {
                    let x = Double(micro.dpad.xAxis.value)
                    let y = Double(micro.dpad.yAxis.value)
                    left = max(-1, min(1, y - x))
                    right = max(-1, min(1, y + x))
                }
                if left != state.sticks[0] { deliver(.stick(index: 0, value: left)) }
                if right != state.sticks[1] { deliver(.stick(index: 1, value: right)) }
                state.sticks = [left, right]
            case .pointer?:
                // Swipe or the d-pad moves the highlight; a click or A taps the highlighted spot.
                // The Siri Remote's clickpad: a press on the ring's edge is an arrow and moves the
                // highlight; only a press in the middle picks.
                if pressed.contains("click"), let micro = controller.microGamepad {
                    let x = micro.dpad.xAxis.value, y = micro.dpad.yAxis.value
                    if max(abs(x), abs(y)) > 0.5 {
                        if abs(x) >= abs(y) {
                            deliver(.move(dx: x > 0 ? 1 : -1, dy: 0))
                        } else {
                            deliver(.move(dx: 0, dy: y > 0 ? -1 : 1))
                        }
                    } else {
                        deliver(.select)
                    }
                    // The press itself isn't a swipe.
                    state.swipeAnchor = nil
                    state.swipeBlocked = true
                }
                if pressed.contains("a") { deliver(.select) }
                if pressed.contains("dleft") { deliver(.move(dx: -1, dy: 0)) }
                if pressed.contains("dright") { deliver(.move(dx: 1, dy: 0)) }
                if pressed.contains("dup") { deliver(.move(dx: 0, dy: -1)) }
                if pressed.contains("ddown") { deliver(.move(dx: 0, dy: 1)) }
                if let pad = controller.extendedGamepad {
                    let x = pad.leftThumbstick.xAxis.value, y = pad.leftThumbstick.yAxis.value
                    let step = (dx: abs(x) > 0.6 ? (x > 0 ? 1 : -1) : 0, dy: abs(y) > 0.6 ? (y > 0 ? -1 : 1) : 0)
                    if step != state.stickStep, step.dx != 0 || step.dy != 0 {
                        deliver(.move(dx: abs(x) >= abs(y) ? step.dx : 0, dy: abs(y) > abs(x) ? step.dy : 0))
                    }
                    state.stickStep = step
                } else if let micro = controller.microGamepad {
                    let x = micro.dpad.xAxis.value, y = micro.dpad.yAxis.value
                    let touching = x != 0 || y != 0
                    if !touching { state.swipeBlocked = false }
                    if state.swipeBlocked || now.contains("click") {
                        state.swipeAnchor = nil
                    } else if touching, let anchor = state.swipeAnchor {
                        let moveX = x - anchor.x, moveY = y - anchor.y
                        if abs(moveX) > 0.35, abs(moveX) >= abs(moveY) {
                            deliver(.move(dx: moveX > 0 ? 1 : -1, dy: 0))
                            state.swipeAnchor = (x, y)
                        } else if abs(moveY) > 0.35 {
                            deliver(.move(dx: 0, dy: moveY > 0 ? -1 : 1))
                            state.swipeAnchor = (x, y)
                        }
                    } else {
                        state.swipeAnchor = touching ? (x, y) : nil
                    }
                }
            default:
                // Let go of anything held when the controls change.
                state.held = [:]
                state.lastTouchX = nil
            }
            states[key] = state
        }
    }

    /// Physical buttons that are down, by name.
    private func pressedButtons(_ controller: GCController) -> Set<String> {
        var names: Set<String> = []
        if let pad = controller.extendedGamepad {
            if pad.buttonA.isPressed { names.insert("a") }
            if pad.buttonB.isPressed { names.insert("b") }
            if pad.buttonX.isPressed { names.insert("x") }
            if pad.buttonY.isPressed { names.insert("y") }
            if pad.leftShoulder.isPressed { names.insert("left") }
            if pad.rightShoulder.isPressed { names.insert("right") }
            if pad.dpad.left.isPressed { names.insert("dleft") }
            if pad.dpad.right.isPressed { names.insert("dright") }
            if pad.dpad.up.isPressed { names.insert("dup") }
            if pad.dpad.down.isPressed { names.insert("ddown") }
            if pad.buttonMenu.isPressed { names.insert("start") }
        } else if let micro = controller.microGamepad {
            if micro.buttonA.isPressed { names.insert("click") }
            if micro.buttonX.isPressed { names.insert("start") }
        }
        return names
    }

    /// Which of `count` on-screen buttons (left to right) a physical button presses.
    private func buttonIndex(for name: String, controller: GCController, count: Int) -> Int? {
        guard count > 0 else { return nil }
        let first = 0
        let last = count - 1
        let middle = count == 1 ? 0 : count == 2 ? last : count / 2
        switch name {
        case "a": return middle
        case "b": return last
        case "x", "left", "dleft", "ddown": return first
        case "y": return count == 3 ? middle : last
        case "right", "dright": return last
        case "dup": return count == 3 ? middle : last
        case "click":
            // Where the thumb rests on the clickpad picks the button.
            guard let micro = controller.microGamepad, count > 1 else { return 0 }
            let x = micro.dpad.xAxis.value
            let y = micro.dpad.yAxis.value
            if abs(x) > 0.5, abs(x) >= abs(y) { return x < 0 ? first : last }
            if y > 0.5 { return count == 3 ? middle : last }
            if y < -0.5 { return first }
            return middle
        default: return nil
        }
    }
}
