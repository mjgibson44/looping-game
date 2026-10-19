import SwiftUI
import UIKit

struct BeatTapView: View {
    let ctx: MiniGameContext
    @State private var model: BeatTapModel
    @State private var reported = false
    /// Time since the last simulation step, so notes are drawn exactly where they are this frame.
    @State private var frameLead = 0.0
    @Environment(\.gameLoopPaused) private var isPaused

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: BeatTapModel(chart: BeatTapGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var isPlaying: Bool { model.outcome == .playing }

    var body: some View {
        MiniGameScaffold(headline: "Tap on the beat") {
            VStack(spacing: 12) {
                statusRow
                GeometryReader { proxy in
                    let layout = BeatTapLayout(size: proxy.size)
                    Canvas { context, _ in draw(in: &context, layout: layout) }
                        .overlay(
                            // Raw UIKit touches, one per finger, so chords and fast notes land on time.
                            BeatTapTouchSurface { point in handleTap(lane: layout.lane(atX: point.x)) }
                                .allowsHitTesting(isPlaying)
                                .accessibilityHidden(true)
                        )
                }
            }
        }
        .gameLoop(running: isPlaying, step: { dt in model.step(dt: dt) }, frame: { lead in frameLead = lead })
        .onChange(of: model.misses) { _, _ in Haptics.thud() }
        .onChange(of: model.outcome) { _, outcome in report(outcome) }
    }

    // MARK: - Hearts and progress

    private var statusRow: some View {
        HStack(spacing: 14) {
            HStack(spacing: 5) {
                ForEach(0..<model.chart.hearts, id: \.self) { index in
                    Image(systemName: "heart.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(index < model.heartsLeft ? Theme.failure : Theme.surfaceStrong)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("\(model.heartsLeft) hearts left")
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.surfaceStrong)
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: max(proxy.size.height, proxy.size.width * model.progress))
                }
            }
            .frame(height: 6)
        }
        .frame(height: 22)
    }

    // MARK: - Input

    private func handleTap(lane: Int) {
        guard !isPaused else { return }
        switch model.tap(lane: lane) {
        case let .hit(index):
            let note = model.chart.notes[index]
            Sound.note(note.pitch)
            if note.isGold { ctx.bonus(BeatTapModel.bonusSeconds) }
        case .stray, .ignored:
            break  // a miss thuds via `misses`
        }
    }

    private func report(_ outcome: BeatTapModel.Outcome) {
        guard outcome != .playing, !reported else { return }
        reported = true
        Task {
            try? await Task.sleep(for: .milliseconds(Int(BeatTapGenerator.finishDelay * 1000)))
            ctx.finish(outcome == .won ? .success : .failure)
        }
    }

    // MARK: - Drawing

    /// Seconds a pad or the hit marker stays lit after a tap.
    private static let flashTime = 0.18

    /// How far a moment of song time has fallen at the drawn time (see `BeatTapModel.fall(of:)`).
    private func fall(at songTime: Double, now: Double) -> Double {
        1 - (songTime - now) / model.chart.lookAhead
    }

    private func draw(in context: inout GraphicsContext, layout: BeatTapLayout) {
        let chart = model.chart
        // The model steps at a fixed rate; drawing at the true time in between keeps the scroll smooth.
        let now = model.time + (isPlaying ? frameLead : 0)
        context.fill(Path(roundedRect: layout.bounds, cornerRadius: Theme.cornerRadius), with: .color(Theme.surface))

        for lane in 0..<BeatTapChart.laneCount {
            context.fill(Path(roundedRect: layout.laneRect(lane), cornerRadius: 8), with: .color(Theme.surfaceStrong))

            // The pad lights accent on a hit and red on a stray tap, fading out.
            var flash = 0.0, hit = true
            if let tap = model.lastTaps[lane] {
                flash = max(0, 1 - (model.time - tap.time) / Self.flashTime)
                hit = tap.hit
            }
            let pad = Path(roundedRect: layout.padRect(lane), cornerRadius: 10)
            context.fill(pad, with: .color(Theme.surfaceStrong))
            if flash > 0 {
                context.fill(pad, with: .color((hit ? Theme.accent : Theme.failure).opacity(flash)))
            }

            // The hit marker: where a note should be when you tap.
            let marker = layout.noteRect(lane: lane, fall: 1)
            if flash > 0, hit {
                context.fill(Path(roundedRect: marker, cornerRadius: layout.noteCorner),
                             with: .color(Theme.accent.opacity(0.5 * flash)))
            }
            context.stroke(Path(roundedRect: marker, cornerRadius: layout.noteCorner),
                           with: .color(Theme.mutedInk.opacity(0.7)), lineWidth: 1.5)
        }

        // Notes and the beat grid, clipped to the lanes so they slide in from the top and out at the bottom.
        context.drawLayer { notes in
            notes.clip(to: Path(layout.lanesArea))

            // One line per beat, a stronger one every bar of four, scrolling with the notes. A note
            // sits on a line, and the lines cross the hit marker exactly on the beat.
            let firstVisible = Int(((now - chart.firstBeat - chart.lookAhead * 0.25) / chart.beat).rounded(.down))
            let lastVisible = Int(((now - chart.firstBeat + chart.lookAhead * 1.1) / chart.beat).rounded(.up))
            for beat in firstVisible...max(firstVisible, lastVisible) {
                let y = layout.noteRect(lane: 0, fall: fall(at: chart.firstBeat + Double(beat) * chart.beat, now: now)).midY
                var line = Path()
                line.move(to: CGPoint(x: 0, y: y))
                line.addLine(to: CGPoint(x: layout.size.width, y: y))
                let isBar = beat.isMultiple(of: 4)
                notes.stroke(line, with: .color(Theme.mutedInk.opacity(isBar ? 0.55 : 0.3)), lineWidth: isBar ? 2 : 1)
            }

            for index in chart.notes.indices {
                let state = model.states[index]
                guard state != .hit else { continue }
                let fall = fall(at: chart.notes[index].time, now: now)
                guard fall > -0.2, fall < 1.6 else { continue }
                let note = chart.notes[index]
                let rect = layout.noteRect(lane: note.lane, fall: fall)
                let shape = Path(roundedRect: rect, cornerRadius: layout.noteCorner)
                if state == .missed {
                    let age = model.time - (model.judgedAt[index] ?? model.time)
                    notes.fill(shape, with: .color(Theme.failure.opacity(max(0, 0.8 - age * 2))))
                } else if note.isGold {
                    notes.fill(shape, with: .color(Theme.warning))
                    let label = Text("+\(Int(BeatTapModel.bonusSeconds))")
                        .font(.system(size: rect.height * 0.55, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    notes.draw(label, at: CGPoint(x: rect.midX, y: rect.midY))
                } else {
                    notes.fill(shape, with: .color(Theme.accent))
                }
            }
        }
    }
}

/// Where the lanes, notes and pads sit in the play area.
private struct BeatTapLayout {
    let size: CGSize

    static let inset: CGFloat = 8
    static let gap: CGFloat = 6

    var bounds: CGRect { CGRect(origin: .zero, size: size) }
    var laneWidth: CGFloat {
        (size.width - Self.inset * 2 - Self.gap * CGFloat(BeatTapChart.laneCount - 1)) / CGFloat(BeatTapChart.laneCount)
    }
    var padHeight: CGFloat { min(84, size.height * 0.17) }
    var padTop: CGFloat { size.height - Self.inset - padHeight }
    var noteHeight: CGFloat { min(laneWidth * 0.7, 56) }
    var noteCorner: CGFloat { noteHeight * 0.3 }
    /// Bottom of the lanes, just above the pads.
    var lanesBottom: CGFloat { padTop - Self.gap }
    var lanesArea: CGRect { CGRect(x: 0, y: Self.inset, width: size.width, height: lanesBottom - Self.inset) }
    /// Where a note's centre is when it should be tapped.
    var hitY: CGFloat { lanesBottom - noteHeight / 2 - 8 }

    func laneX(_ lane: Int) -> CGFloat { Self.inset + CGFloat(lane) * (laneWidth + Self.gap) }

    func laneRect(_ lane: Int) -> CGRect {
        CGRect(x: laneX(lane), y: Self.inset, width: laneWidth, height: lanesBottom - Self.inset)
    }

    func padRect(_ lane: Int) -> CGRect {
        CGRect(x: laneX(lane), y: padTop, width: laneWidth, height: padHeight)
    }

    /// A note `fall` of the way down: 0 just above the lane's top, 1 centred on the hit line.
    func noteRect(lane: Int, fall: Double) -> CGRect {
        let top = Self.inset - noteHeight / 2
        let y = top + CGFloat(fall) * (hitY - top)
        return CGRect(x: laneX(lane) + 5, y: y - noteHeight / 2, width: laneWidth - 10, height: noteHeight)
    }

    /// The lane under `x`; touches in a gap go to the nearer lane.
    func lane(atX x: CGFloat) -> Int {
        let pitch = laneWidth + Self.gap
        let index = Int(((x - Self.inset + Self.gap / 2) / pitch).rounded(.down))
        return min(BeatTapChart.laneCount - 1, max(0, index))
    }
}

/// A transparent view that reports every finger's landing point immediately, several at once.
private struct BeatTapTouchSurface: UIViewRepresentable {
    let onDown: (CGPoint) -> Void

    func makeUIView(context: Context) -> TouchView {
        let view = TouchView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        return view
    }

    func updateUIView(_ view: TouchView, context: Context) {
        view.onDown = onDown
    }

    final class TouchView: UIView {
        var onDown: (CGPoint) -> Void = { _ in }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            for touch in touches {
                onDown(touch.location(in: self))
            }
        }
    }
}
