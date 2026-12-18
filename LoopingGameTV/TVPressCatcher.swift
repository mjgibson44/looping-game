import SwiftUI
import UIKit

/// Reads the Siri Remote for the tap-the-board games the way tvOS reports it, so nothing is guessed:
/// a click on the ring's edge arrives as an arrow press and moves the highlight, a swipe on the
/// clickpad moves it one spot, and only a click on the centre (a select press) picks.
///
/// The recognizers sit on the window, so they hear the remote whatever SwiftUI has focused, and they
/// take part only while `isActive` says a highlight game is being played with the Siri Remote; the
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
        var host: TVHost
        private weak var window: UIWindow?
        private var recognizers: [UIGestureRecognizer] = []
        /// What each recognizer sends.
        private var inputs: [ObjectIdentifier: RemoteInput] = [:]

        init(host: TVHost) { self.host = host }

        func attach(to window: UIWindow) {
            guard self.window !== window else { return }
            recognizers.forEach { $0.view?.removeGestureRecognizer($0) }
            recognizers = []
            inputs = [:]
            self.window = window

            // Presses: the centre click and the four arrows on the ring. No touches, so resting or
            // tapping a thumb on the clickpad never counts as a click.
            let presses: [(UIPress.PressType, RemoteInput)] = [
                (.select, .select),
                (.upArrow, .move(dx: 0, dy: -1)),
                (.downArrow, .move(dx: 0, dy: 1)),
                (.leftArrow, .move(dx: -1, dy: 0)),
                (.rightArrow, .move(dx: 1, dy: 0)),
            ]
            for (type, input) in presses {
                let tap = UITapGestureRecognizer(target: self, action: #selector(fire(_:)))
                tap.allowedPressTypes = [NSNumber(value: type.rawValue)]
                tap.allowedTouchTypes = []
                add(tap, input: input, to: window)
            }

            // Swipes on the clickpad: one spot per swipe.
            let swipes: [(UISwipeGestureRecognizer.Direction, RemoteInput)] = [
                (.up, .move(dx: 0, dy: -1)),
                (.down, .move(dx: 0, dy: 1)),
                (.left, .move(dx: -1, dy: 0)),
                (.right, .move(dx: 1, dy: 0)),
            ]
            for (direction, input) in swipes {
                let swipe = UISwipeGestureRecognizer(target: self, action: #selector(fire(_:)))
                swipe.direction = direction
                swipe.allowedPressTypes = []
                add(swipe, input: input, to: window)
            }
        }

        private func add(_ recognizer: UIGestureRecognizer, input: RemoteInput, to window: UIWindow) {
            inputs[ObjectIdentifier(recognizer)] = input
            recognizer.delegate = self
            window.addGestureRecognizer(recognizer)
            recognizers.append(recognizer)
        }

        @objc private func fire(_ recognizer: UIGestureRecognizer) {
            guard let input = inputs[ObjectIdentifier(recognizer)], let deliver = host.siriPointerTarget else { return }
            deliver(input)
        }

        // Only while a highlight game is on and the Siri Remote plays it.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive press: UIPress) -> Bool {
            host.siriPointerTarget != nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            host.siriPointerTarget != nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
