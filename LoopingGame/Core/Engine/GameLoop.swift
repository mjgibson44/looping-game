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

    func start(onStep: @escaping (Double) -> Void) {
        stop()
        self.onStep = onStep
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
    }
}

extension EnvironmentValues {
    /// Set by the run to freeze every mini game's simulation (e.g. during the "Ready" beat).
    @Entry var gameLoopPaused = false
}

private struct GameLoopModifier: ViewModifier {
    let isRunning: Bool
    let step: (Double) -> Void
    @Environment(\.gameLoopPaused) private var isPaused
    @State private var driver = DisplayLinkDriver()

    private var shouldRun: Bool { isRunning && !isPaused }

    func body(content: Content) -> some View {
        content
            .onAppear {
                if shouldRun { driver.start(onStep: step) }
            }
            .onChange(of: shouldRun) { _, running in
                if running { driver.start(onStep: step) } else { driver.stop() }
            }
            .onDisappear { driver.stop() }
    }
}

extension View {
    /// Calls `step(dt)` at a fixed 120 Hz rate while `running` is true and the view is on screen.
    func gameLoop(running: Bool = true, step: @escaping (Double) -> Void) -> some View {
        modifier(GameLoopModifier(isRunning: running, step: step))
    }
}
