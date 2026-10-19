import AVFoundation

/// Synthesised sound effects, so the app ships no audio files. Every sound is rendered once into a
/// buffer at launch and played through a small pool of players, so quick sounds can overlap.
///
/// `Haptics.tap()`, `thud()`, `success()`, `failure()` and `warning()` also play their matching
/// sound, so most games get sound for free. Call `Sound.play` directly for anything else.
enum Sound {
    enum Effect: CaseIterable {
        /// A light click for button presses and taps.
        case tap
        /// A dull knock for impacts and mistakes.
        case thud
        /// A short rising two-note chime for a win.
        case success
        /// A falling buzz for a loss.
        case failure
        /// A single high blip, e.g. a countdown or a gate passed.
        case tick
        /// A soft bubble pop, e.g. a tile or shape cleared.
        case pop
        /// A filtered-noise rush, e.g. a swing or a ski turn.
        case whoosh
        /// A rising arpeggio for the "Getting harder" splash.
        case tierUp
        /// A slow falling phrase for the end of a run.
        case gameOver
        /// A bright, quick sparkle for a bonus earned inside a game.
        case bonus
        /// A short fanfare for every 5 wins in a row.
        case streak
    }

    private static let enabledKey = "soundEnabled"

    /// The player's setting (on by default).
    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static func play(_ effect: Effect) {
        guard isEnabled else { return }
        SoundEngine.shared.play(SoundEngine.shared.effects[effect])
    }

    /// Number of piano notes available to `note(_:)`.
    static let noteCount = SoundEngine.noteFrequencies.count

    /// Plays piano key `index` (0 = C4, then the white keys up to E5 in a C major scale).
    static func note(_ index: Int) {
        guard isEnabled, SoundEngine.noteFrequencies.indices.contains(index) else { return }
        SoundEngine.shared.play(SoundEngine.shared.notes[index])
    }

    /// Plays the piano tone for MIDI note `midi` (60 = C4, 61 = C♯4, ...), any key including the
    /// sharps. Each tone is rendered the first time it's asked for; `prepareTones` renders ahead.
    static func tone(midi: Int) {
        guard isEnabled else { return }
        SoundEngine.shared.play(SoundEngine.shared.tone(midi: midi))
    }

    /// Renders these MIDI notes now, so the first `tone(midi:)` of each is on time.
    static func prepareTones(_ midiNotes: [Int]) {
        for midi in midiNotes { _ = SoundEngine.shared.tone(midi: midi) }
    }

    /// Starts the audio engine early so the first sound isn't late. Safe to call more than once.
    static func prepare() {
        _ = SoundEngine.shared
    }
}

private final class SoundEngine {
    static let shared = SoundEngine()

    /// C major from C4 to E5: C D E F G A B C D E.
    static let noteFrequencies: [Double] = [261.63, 293.66, 329.63, 349.23, 392.0, 440.0, 493.88, 523.25, 587.33, 659.25]

    private let sampleRate = 44_100.0
    private let engine = AVAudioEngine()
    private let players: [AVAudioPlayerNode]
    private var nextPlayer = 0
    private let format: AVAudioFormat
    private(set) var effects: [Sound.Effect: AVAudioPCMBuffer] = [:]
    private(set) var notes: [AVAudioPCMBuffer?] = []

    private init() {
        format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
        players = (0..<6).map { _ in AVAudioPlayerNode() }

        // Ambient: respects the silent switch and mixes with the player's music.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        try? session.setActive(true)

        for player in players {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
        }
        engine.mainMixerNode.outputVolume = 0.8

        for effect in Sound.Effect.allCases {
            effects[effect] = render(effect)
        }
        notes = Self.noteFrequencies.map { piano($0) }
        try? engine.start()
    }

    /// Piano tones by MIDI note, rendered on first use.
    private var tones: [Int: AVAudioPCMBuffer] = [:]

    func tone(midi: Int) -> AVAudioPCMBuffer? {
        if let buffer = tones[midi] { return buffer }
        let buffer = piano(440 * pow(2, Double(midi - 69) / 12))
        tones[midi] = buffer
        return buffer
    }

    /// A soft electric-piano tone: a few decaying harmonics with a quick attack.
    private func piano(_ frequency: Double) -> AVAudioPCMBuffer? {
        makeBuffer(duration: 0.7) { t in
            let attack = min(1, t / 0.006)
            let body: Double = sin(2 * .pi * frequency * t) * exp(-t / 0.35)
                + 0.35 * sin(2 * .pi * frequency * 2 * t) * exp(-t / 0.18)
                + 0.12 * sin(2 * .pi * frequency * 3 * t) * exp(-t / 0.09)
            return attack * body * 0.32
        }
    }

    /// Audio calls run here, not on the main thread: stopping a player waits on the audio thread,
    /// which could otherwise hold up a frame.
    private let queue = DispatchQueue(label: "Looping.Sound", qos: .userInteractive)

    func play(_ buffer: AVAudioPCMBuffer?) {
        guard let buffer else { return }
        let job = PlayJob(engine: engine, player: players[nextPlayer], buffer: buffer)
        nextPlayer = (nextPlayer + 1) % players.count
        queue.async { job.run() }
    }

    // MARK: Synthesis

    private func render(_ effect: Sound.Effect) -> AVAudioPCMBuffer? {
        var noise = NoiseSource()
        switch effect {
        case .tap:
            return makeBuffer(duration: 0.04) { t in
                sin(2 * .pi * 1_400 * t) * exp(-t / 0.008) * 0.25
            }
        case .thud:
            return makeBuffer(duration: 0.16) { t in
                let tone = sin(2 * .pi * 140 * exp(-t / 0.08) * t)
                return (0.8 * tone + 0.2 * noise.next() * exp(-t / 0.015)) * exp(-t / 0.05) * 0.5
            }
        case .success:
            return makeBuffer(duration: 0.32) { t in
                let frequency = t < 0.1 ? 659.25 : 987.77  // E5 then B5
                let local = t < 0.1 ? t : t - 0.1
                return Self.bell(frequency, local) * 0.35
            }
        case .failure:
            return makeBuffer(duration: 0.38) { t in
                let frequency = 220 - 90 * t / 0.38
                let square = sin(2 * .pi * frequency * t) >= 0 ? 1.0 : -1.0
                return square * exp(-t / 0.18) * 0.16
            }
        case .tick:
            return makeBuffer(duration: 0.06) { t in
                sin(2 * .pi * 1_760 * t) * exp(-t / 0.018) * 0.22
            }
        case .pop:
            return makeBuffer(duration: 0.09) { t in
                let frequency = 500 + 900 * t / 0.09
                return sin(2 * .pi * frequency * t) * exp(-t / 0.03) * 0.3
            }
        case .whoosh:
            var smoothed = 0.0
            return makeBuffer(duration: 0.25) { t in
                // Low-passed noise that swells and fades.
                smoothed += (noise.next() - smoothed) * 0.08
                return smoothed * sin(.pi * t / 0.25) * 0.9
            }
        case .tierUp:
            return makeBuffer(duration: 0.6) { t in
                let steps = [523.25, 659.25, 783.99, 1_046.5]  // C E G C
                let index = min(Int(t / 0.12), steps.count - 1)
                return Self.bell(steps[index], t - Double(index) * 0.12) * 0.3
            }
        case .gameOver:
            return makeBuffer(duration: 0.9) { t in
                let steps = [392.0, 329.63, 261.63]  // G E C
                let index = min(Int(t / 0.22), steps.count - 1)
                return Self.bell(steps[index], t - Double(index) * 0.22) * 0.32
            }
        case .bonus:
            return makeBuffer(duration: 0.34) { t in
                let steps = [1_318.5, 1_568.0, 2_093.0]  // E6 G6 C7, fast
                let index = min(Int(t / 0.055), steps.count - 1)
                return Self.bell(steps[index], t - Double(index) * 0.055) * 0.24
            }
        case .streak:
            return makeBuffer(duration: 0.75) { t in
                // "Da-da-DAA": two short G5s, then a held C6 with a fifth above it.
                if t < 0.2 {
                    let local = t.truncatingRemainder(dividingBy: 0.1)
                    return Self.bell(783.99, local) * 0.3
                }
                let local = t - 0.2
                return (Self.bell(1_046.5, local, decay: 0.25) + 0.5 * Self.bell(1_568.0, local, decay: 0.25)) * 0.24
            }
        }
    }

    /// A struck tone with a quick attack and a soft overtone.
    private static func bell(_ frequency: Double, _ t: Double, decay: Double = 0.12) -> Double {
        let attack = min(1, t / 0.004)
        return attack * (sin(2 * .pi * frequency * t) + 0.3 * sin(2 * .pi * frequency * 2.01 * t)) * exp(-t / decay)
    }

    private func makeBuffer(duration: Double, _ sample: (Double) -> Double) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(duration * sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        for i in 0..<Int(frames) {
            channel[i] = Float(sample(Double(i) / sampleRate))
        }
        // Fade the last few milliseconds so nothing clicks.
        let fade = min(Int(frames), Int(0.004 * sampleRate))
        for k in 0..<fade {
            channel[Int(frames) - 1 - k] *= Float(k) / Float(fade)
        }
        return buffer
    }
}

/// A tiny deterministic noise generator for synthesis (the sound isn't gameplay, but this avoids
/// pulling the system RNG into the audio code at all).
private struct NoiseSource {
    private var state: UInt32 = 0x1234_5678

    /// White noise in -1...1.
    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 17
        state ^= state << 5
        return Double(state) / Double(UInt32.max) * 2 - 1
    }
}

/// One sound to start on the audio queue. The engine, player and buffer are only touched there
/// once handed over (each player plays one sound at a time, in order).
private nonisolated struct PlayJob: @unchecked Sendable {
    let engine: AVAudioEngine
    let player: AVAudioPlayerNode
    let buffer: AVAudioPCMBuffer

    func run() {
        if !engine.isRunning { try? engine.start() }
        guard engine.isRunning else { return }
        // Interrupt whatever this player had queued so a sound is never late.
        player.stop()
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        player.play()
    }
}
