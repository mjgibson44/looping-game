import SwiftUI
import QuartzCore

/// Drives real-time mini games with a fixed simulation step, independent of display refresh rate.
final class DisplayLinkDriver: NSObject {
    let fixedStep: Double = 1.0 / 120.0
    private let maxFrame: Double = 0.1
    /// A frame this close to a whole number of steps counts as exactly that many. Real frame times
    /// wobble around 1/120 s, and without snapping the accumulator sometimes runs 0 steps and then
    /// 2, which reads as judder at 120 Hz.
    private let snapTolerance: Double = 0.002

    private var link: CADisplayLink?
    private var lastTimestamp: CFTimeInterval?
    private var accumulator: Double = 0
    private var onStep: ((Double) -> Void)?

    func start(onStep: @escaping (Double) -> Void) {
        stop()
        self.onStep = onStep
        let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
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
        // Step to the time this frame will be on screen, not the time the last one was.
        let now = link.targetTimestamp
        guard let last = lastTimestamp else {
            lastTimestamp = now
            return
        }
        let delta = min(now - last, maxFrame)
        lastTimestamp = now
        let wholeSteps = (delta / fixedStep).rounded()
        if wholeSteps >= 1, abs(delta - wholeSteps * fixedStep) < snapTolerance {
            for _ in 0..<Int(wholeSteps) { onStep?(fixedStep) }
            return
        }
        accumulator += delta
        while accumulator >= fixedStep {
            onStep?(fixedStep)
            accumulator -= fixedStep
        }
    }
}

extension EnvironmentValues {
    /// Set by the run to freeze every mini game's simulation (e.g. during the "Ready" beat).
    @Entry var gameLoopPaused = false
    /// How fast every mini game's simulation runs; 1 is normal. A run past tier 6 (`RunLevel`)
    /// sets it above 1, which makes each step count for that much more time.
    @Entry var gameSpeed: Double = 1
}

private struct GameLoopModifier: ViewModifier {
    let isRunning: Bool
    let step: (Double) -> Void
    @Environment(\.gameLoopPaused) private var isPaused
    @Environment(\.gameSpeed) private var speed
    @State private var driver = DisplayLinkDriver()

    private var shouldRun: Bool { isRunning && !isPaused }

    func body(content: Content) -> some View {
        content
            .onAppear {
                if shouldRun { start() }
            }
            .onChange(of: shouldRun) { _, running in
                if running { start() } else { driver.stop() }
            }
            .onDisappear { driver.stop() }
    }

    private func start() {
        let speed = speed
        let step = step
        if speed == 1 {
            driver.start(onStep: step)
        } else {
            driver.start { dt in step(dt * speed) }
        }
    }
}

extension View {
    /// Calls `step(dt)` at a fixed 120 Hz rate while `running` is true and the view is on screen.
    func gameLoop(running: Bool = true, step: @escaping (Double) -> Void) -> some View {
        modifier(GameLoopModifier(isRunning: running, step: step))
    }
}
