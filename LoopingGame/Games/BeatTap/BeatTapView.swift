import SwiftUI
import UIKit

struct BeatTapView: View {
    let ctx: MiniGameContext
    @State private var model: BeatTapModel
    @State private var reported = false
    /// The song time the tiles are drawn at, read from the display's frame clock.
    @State private var clock = BeatTapClock()
    @Environment(\.gameLoopPaused) private var isPaused

    init(ctx: MiniGameContext) {
        self.ctx = ctx
        var rng = ctx.makeRNG()
        _model = State(initialValue: BeatTapModel(chart: BeatTapGenerator.make(difficulty: ctx.difficulty, rng: &rng)))
    }

    private var isPlaying: Bool { model.outcome == .playing }

    var body: some View {
        MiniGameScaffold(headline: "Tap the tiles") {
            VStack(spacing: 12) {
                statusRow
                GeometryReader { proxy in
                    let layout = BeatTapLayout(size: proxy.size)
                    // Redrawn on every display frame and positioned from that frame's own time, so the
                        // scroll moves the same distance every frame.
                    TimelineView(.animation(paused: !isPlaying || isPaused)) { timeline in
                        let now = clock.songTime(at: timeline.date, model: model.time, running: isPlaying && !isPaused)
                        Canvas { context, _ in draw(in: &context, layout: layout, now: now) }
                    }
                        .overlay(
                            // Raw UIKit touches, one per finger, so chords and fast tiles land on time.
                            BeatTapTouchSurface { point in handleTap(at: point, layout: layout) }
                                .allowsHitTesting(isPlaying)
                                .accessibilityHidden(true)
                        )
                }
            }
        }
        .gameLoop(running: isPlaying) { dt in model.step(dt: dt) }
        .onAppear { Sound.prepareTones(BeatTapChart.laneNotes) }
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

    /// The song time scrolling past height `y` right now: the bottom of the lanes is now.
    private func songTime(atY y: CGFloat, layout: BeatTapLayout) -> Double {
        let now = clock.songTime(at: .now, model: model.time, running: isPlaying && !isPaused)
        return now + Double((layout.lanesBottom - y) / layout.lanesHeight) * model.chart.lookAhead
    }

    private func handleTap(at point: CGPoint, layout: BeatTapLayout) {
        guard !isPaused else { return }
        switch model.tap(lane: layout.lane(atX: point.x), at: songTime(atY: point.y, layout: layout)) {
        case let .hit(index):
            let note = model.chart.notes[index]
            Sound.tone(midi: BeatTapChart.laneNotes[note.lane])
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

    /// Seconds a lane flashes after a stray tap.
    private static let flashTime = 0.2

    private func draw(in context: inout GraphicsContext, layout: BeatTapLayout, now: Double) {
        let chart = model.chart
        /// Height in the lanes that song time `t` is scrolling past.
        func y(_ t: Double) -> CGFloat {
            layout.lanesBottom - CGFloat((t - now) / chart.lookAhead) * layout.lanesHeight
        }
        context.fill(Path(roundedRect: layout.bounds, cornerRadius: Theme.cornerRadius), with: .color(Theme.surface))

        for lane in 0..<BeatTapChart.laneCount {
            let rect = layout.laneRect(lane)
            context.fill(Path(roundedRect: rect, cornerRadius: 8), with: .color(Theme.surfaceStrong))
            // A stray tap flashes the lane red.
            if let tap = model.lastTaps[lane], !tap.hit {
                let flash = max(0, 1 - (model.time - tap.time) / Self.flashTime)
                if flash > 0 {
                    context.fill(Path(roundedRect: rect, cornerRadius: 8), with: .color(Theme.failure.opacity(0.35 * flash)))
                }
            }
        }

        // Tiles and the grid, clipped to the lanes so they stream in at the top and out at the bottom.
        context.drawLayer { layer in
            layer.clip(to: Path(layout.lanesArea))

            // Light grid lines between the beat rows, scrolling with the tiles.
            let first = Int(((now - chart.firstBeat) / chart.beat).rounded(.down)) - 1
            let last = Int(((now + chart.lookAhead - chart.firstBeat) / chart.beat).rounded(.up)) + 1
            for beat in first...max(first, last) {
                let lineY = y(chart.firstBeat + (Double(beat) + 0.5) * chart.beat)
                var line = Path()
                line.move(to: CGPoint(x: 0, y: lineY))
                line.addLine(to: CGPoint(x: layout.size.width, y: lineY))
                layer.stroke(line, with: .color(Theme.mutedInk.opacity(0.3)), lineWidth: 1)
            }

            for (index, note) in chart.notes.enumerated() {
                let top = y(note.time + chart.tileLength / 2)
                let bottom = y(note.time - chart.tileLength / 2)
                guard bottom > layout.lanesArea.minY, top < layout.lanesBottom + 1 else { continue }
                let rect = layout.tileRect(lane: note.lane, top: top, bottom: bottom)
                let shape = Path(roundedRect: rect, cornerRadius: layout.tileCorner)
                switch model.states[index] {
                case .hit:
                    // Tapped: fades out as it scrolls on.
                    let age = model.time - (model.judgedAt[index] ?? model.time)
                    layer.fill(shape, with: .color(Theme.accent.opacity(max(0.12, 0.45 - age * 1.5))))
                case .missed:
                    let age = model.time - (model.judgedAt[index] ?? model.time)
                    layer.fill(shape, with: .color(Theme.failure.opacity(max(0, 0.8 - age * 2))))
                case .pending where note.isGold:
                    layer.fill(shape, with: .color(Theme.warning))
                    let label = Text("+\(Int(BeatTapModel.bonusSeconds))")
                        .font(.system(size: min(rect.height, rect.width) * 0.4, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    layer.draw(label, at: CGPoint(x: rect.midX, y: rect.midY))
                case .pending:
                    layer.fill(shape, with: .color(Theme.accent))
                }
            }
        }
    }
}

/// The song time to draw, from the display's frame clock rather than the game loop's fixed steps,
/// so it advances by exactly one frame's time each frame. It follows the model's clock and snaps
/// back to it after a pause or a long hitch.
private final class BeatTapClock {
    private var anchor: (song: Double, date: Date)?

    func songTime(at date: Date, model: Double, running: Bool) -> Double {
        guard running else {
            anchor = nil
            return model
        }
        if let anchor {
            let time = anchor.song + date.timeIntervalSince(anchor.date)
            if abs(time - model) < 0.05 { return time }
        }
        anchor = (model, date)
        return model
    }
}

/// Where the lanes and tiles sit in the play area. The lanes run the full height: there's no hit
/// line, a tile is tapped wherever it is.
private struct BeatTapLayout {
    let size: CGSize

    static let inset: CGFloat = 8
    static let gap: CGFloat = 6

    var bounds: CGRect { CGRect(origin: .zero, size: size) }
    var laneWidth: CGFloat {
        (size.width - Self.inset * 2 - Self.gap * CGFloat(BeatTapChart.laneCount - 1)) / CGFloat(BeatTapChart.laneCount)
    }
    var lanesTop: CGFloat { Self.inset }
    var lanesBottom: CGFloat { size.height - Self.inset }
    var lanesHeight: CGFloat { lanesBottom - lanesTop }
    var lanesArea: CGRect { CGRect(x: 0, y: lanesTop, width: size.width, height: lanesHeight) }
    var tileCorner: CGFloat { 10 }

    func laneX(_ lane: Int) -> CGFloat { Self.inset + CGFloat(lane) * (laneWidth + Self.gap) }

    func laneRect(_ lane: Int) -> CGRect {
        CGRect(x: laneX(lane), y: lanesTop, width: laneWidth, height: lanesHeight)
    }

    func tileRect(lane: Int, top: CGFloat, bottom: CGFloat) -> CGRect {
        CGRect(x: laneX(lane) + 3, y: top, width: laneWidth - 6, height: bottom - top)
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
