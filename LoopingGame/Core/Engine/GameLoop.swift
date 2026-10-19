import SwiftUI
import QuartzCore

/// Drives real-time mini games with a fixed simulation step, independent of display refresh rate.
final class DisplayLinkDriver: NSObject {
    let fixedStep: Double = 1.0 / 120.0
    private let maxFrame: Double = 0.1

    private var link: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?
    private var accumulator: Double = 0
    private var onStep: ((Double) -> Void)?
    private var onFrame: ((Double) -> Void)?

    /// `onFrame` runs once per display frame after the steps, with the time not yet stepped
    /// (0 up to one step), so a view can draw between steps.
    func start(onStep: @escaping (Double) -> Void, onFrame: ((Double) -> Void)? = nil) {
        stop()
        self.onStep = onStep
        self.onFrame = onFrame
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        lastTimestamp = nil
        accumulator = 0
        onStep = nil
        onFrame = nil
    }

    @objc private func frame(_ link: CADisplayLink) {
        guard let last = lastTimestamp else {
            lastTimestamp = link.timestamp
            return
        }
        accumulator += min(link.timestamp - last, maxFrame)
        lastTimestamp = link.timestamp
        while accumulator >= fixedStep {
            onStep?(fixedStep)
            accumulator -= fixedStep
        }
        onFrame?(accumulator)
    }
}

extension EnvironmentValues {
    /// Set by the run to freeze every mini game's simulation (e.g. during the "Ready" beat).
    @Entry var gameLoopPaused = false
}

private struct GameLoopModifier: ViewModifier {
    let isRunning: Bool
    let step: (Double) -> Void
    let frame: ((Double) -> Void)?
    @Environment(\.gameLoopPaused) private var isPaused
    @State private var driver = DisplayLinkDriver()

    private var shouldRun: Bool { isRunning && !isPaused }

    func body(content: Content) -> some View {
        content
            .onAppear {
                if shouldRun { driver.start(onStep: step, onFrame: frame) }
            }
            .onChange(of: shouldRun) { _, running in
                if running { driver.start(onStep: step, onFrame: frame) } else { driver.stop() }
            }
            .onDisappear { driver.stop() }
    }
}

extension View {
    /// Calls `step(dt)` at a fixed 120 Hz rate while `running` is true and the view is on screen.
    /// `frame(leftover)`, if given, runs once per display frame after the steps with the time not
    /// yet stepped (0 up to 1/120 s): add it to the model's clock to draw fast motion without judder.
    func gameLoop(running: Bool = true, step: @escaping (Double) -> Void,
                  frame: ((Double) -> Void)? = nil) -> some View {
        modifier(GameLoopModifier(isRunning: running, step: step, frame: frame))
    }
}
