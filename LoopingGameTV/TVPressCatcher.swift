import SwiftUI
import UIKit

/// Reads the Siri Remote for the button and tap-the-board games the way tvOS reports it, so nothing
/// is guessed: a click on the ring's edge arrives as an arrow press, a click in the middle as a
/// select press, and a swipe on the clickpad as a swipe.
///
/// - Tap-the-board games: an arrow or a swipe moves the highlight one spot; only select picks.
/// - Button games: select presses the main button; left and down the first, right the last, up the
///   middle one of three (Road Crossing: left, forward, right). A button is held while the press is.
///
/// The recognizers sit on the window, so they hear the remote whatever SwiftUI has focused, and they
/// take part only while `TVHost.siriRoute` says such a game is being played with the Siri Remote; the
/// menus get every press as usual the rest of the time.
struct TVPressCatcher: UIViewRepresentable {
    let host: TVHost

    func makeCoordinator() -> Coordinator { Coordinator(host: host) }

    func makeUIView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.coordinator = context.coordinator
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: CatcherView, context: Context) {
        context.coordinator.host = host
    }

    final class CatcherView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { coordinator?.attach(to: window) }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private enum Key { case select, up, down, left, right }

        var host: TVHost
        private weak var window: UIWindow?
        private var recognizers: [UIGestureRecognizer] = []
        private var keys: [ObjectIdentifier: Key] = [:]
        /// A button a press is holding down, to let go of when the press ends.
        private var held: [ObjectIdentifier: (index: Int, deliver: (RemoteInput) -> Void)] = [:]

        init(host: TVHost) { self.host = host }

        func attach(to window: UIWindow) {
            guard self.window !== window else { return }
            recognizers.forEach { $0.view?.removeGestureRecognizer($0) }
            recognizers = []
            keys = [:]
            self.window = window

            // Presses, seen the moment they go down (a long press of no length) and when they end.
            // No touches, so resting or tapping a thumb on the clickpad never counts as a click.
            let presses: [(UIPress.PressType, Key)] = [
                (.select, .select), (.upArrow, .up), (.downArrow, .down), (.leftArrow, .left), (.rightArrow, .right),
            ]
            for (type, key) in presses {
                let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
                press.minimumPressDuration = 0
                press.allowedPressTypes = [NSNumber(value: type.rawValue)]
                press.allowedTouchTypes = []
                add(press, key: key, to: window)
            }

            // Swipes on the clickpad: one spot per swipe, in the tap-the-board games.
            let swipes: [(UISwipeGestureRecognizer.Direction, Key)] = [
                (.up, .up), (.down, .down), (.left, .left), (.right, .right),
            ]
            for (direction, key) in swipes {
                let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
                swipe.direction = direction
                swipe.allowedPressTypes = []
                add(swipe, key: key, to: window)
            }
        }

        private func add(_ recognizer: UIGestureRecognizer, key: Key, to window: UIWindow) {
            keys[ObjectIdentifier(recognizer)] = key
            recognizer.delegate = self
            window.addGestureRecognizer(recognizer)
            recognizers.append(recognizer)
        }

        private static func move(_ key: Key) -> RemoteInput {
            switch key {
            case .up: .move(dx: 0, dy: -1)
            case .down: .move(dx: 0, dy: 1)
            case .left: .move(dx: -1, dy: 0)
            case .right: .move(dx: 1, dy: 0)
            case .select: .select
            }
        }

        /// Which of `count` buttons (left to right) a press works.
        private static func button(_ key: Key, count: Int) -> Int {
            let last = count - 1
            switch key {
            case .select: return count == 1 ? 0 : count == 2 ? last : count / 2
            case .left, .down: return 0
            case .right: return last
            case .up: return count == 3 ? 1 : last
            }
        }

        @objc private func pressed(_ recognizer: UILongPressGestureRecognizer) {
            let id = ObjectIdentifier(recognizer)
            switch recognizer.state {
            case .began:
                guard let key = keys[id], let route = host.siriRoute else { return }
                switch route.panel.layout {
                case .pointer?:
                    route.deliver(Self.move(key))
                case .buttons(let faces)? where !faces.isEmpty:
                    let index = Self.button(key, count: faces.count)
                    held[id] = (index, route.deliver)
                    route.deliver(.buttonDown(index))
                default:
                    break
                }
            case .ended, .cancelled, .failed:
                if let hold = held.removeValue(forKey: id) { hold.deliver(.buttonUp(hold.index)) }
            default:
                break
            }
        }

        @objc private func swiped(_ recognizer: UISwipeGestureRecognizer) {
            guard let key = keys[ObjectIdentifier(recognizer)], let route = host.siriRoute,
                  route.panel.layout == .pointer else { return }
            route.deliver(Self.move(key))
        }

        // Only while a button or highlight game is on and the Siri Remote plays it.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive press: UIPress) -> Bool {
            host.siriRoute != nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            host.siriRoute?.panel.layout == .pointer
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
