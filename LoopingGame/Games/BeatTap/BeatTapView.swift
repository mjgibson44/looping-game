import SwiftUI
import UIKit

struct BeatTapView: View {
    let ctx: MiniGameContext
    @State private var model: BeatTapModel
    @State private var reported = false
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
                    Canvas { context, _ in drawLanes(in: &context, layout: layout) }
                        .overlay(
                            // The moving tiles and grid, and the touches on them.
                            BeatTapField(model: model, running: isPlaying && !isPaused) { lane, songTime in
                                handleTap(lane: lane, at: songTime)
                            }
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

    private func handleTap(lane: Int, at songTime: Double) {
        guard !isPaused else { return }
        switch model.tap(lane: lane, at: songTime) {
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

    /// The board and lanes, behind the moving tiles. A stray tap flashes its lane red.
    private func drawLanes(in context: inout GraphicsContext, layout: BeatTapLayout) {
        context.fill(Path(roundedRect: layout.bounds, cornerRadius: Theme.cornerRadius), with: .color(Theme.surface))
        for lane in 0..<BeatTapChart.laneCount {
            let rect = Path(roundedRect: layout.laneRect(lane), cornerRadius: 8)
            context.fill(rect, with: .color(Theme.surfaceStrong))
            if let tap = model.lastTaps[lane], !tap.hit {
                let flash = max(0, 1 - (model.time - tap.time) / Self.flashTime)
                if flash > 0 { context.fill(rect, with: .color(Theme.failure.opacity(0.35 * flash))) }
            }
        }
    }
}

/// The scrolling tiles and grid, drawn with Core Animation from a display link of their own. Each
/// frame is positioned at the song time it will be on screen (`targetTimestamp`), and the layers
/// are updated inside the display link's callback, so they land in that very frame: the scroll
/// moves exactly one frame's distance every frame, whatever SwiftUI is doing. The song time follows
/// the model's clock and snaps back to it after a pause or a long hitch.
private struct BeatTapField: UIViewRepresentable {
    let model: BeatTapModel
    let running: Bool
    let onTap: (_ lane: Int, _ songTime: Double) -> Void

    func makeUIView(context: Context) -> BeatTapFieldView { BeatTapFieldView() }

    func updateUIView(_ view: BeatTapFieldView, context: Context) {
        view.model = model
        view.running = running
        view.onTap = onTap
    }
}

private final class BeatTapFieldView: UIView {
    var model: BeatTapModel?
    var running = false
    var onTap: (Int, Double) -> Void = { _, _ in }

    private var link: CADisplayLink?
    private var anchor: (song: Double, time: CFTimeInterval)?
    private let content = CALayer()
    private let clip = CALayer()
    private let grid = CAShapeLayer()
    private let tiles = CAShapeLayer()
    private let hits = CAShapeLayer()
    private let misses = CAShapeLayer()
    private let gold = CAShapeLayer()
    private let goldLabel = CATextLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        clip.backgroundColor = UIColor.black.cgColor
        content.mask = clip
        layer.addSublayer(content)
        grid.lineWidth = 1
        grid.fillColor = nil
        hits.opacity = 0.3
        misses.opacity = 0.7
        goldLabel.alignmentMode = .center
        for sublayer in [grid, tiles, hits, misses, gold, goldLabel] { content.addSublayer(sublayer) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate()
        link = nil
        guard window != nil else { return }
        let link = CADisplayLink(target: WeakTarget(self), selector: #selector(WeakTarget.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        render(at: songTime(at: CACurrentMediaTime()))
    }

    fileprivate func tick(_ link: CADisplayLink) {
        render(at: songTime(at: link.targetTimestamp))
    }

    /// The song time on screen at host time `time`.
    private func songTime(at time: CFTimeInterval) -> Double {
        guard let model else { return 0 }
        guard running else {
            anchor = nil
            return model.time
        }
        if let anchor {
            let song = anchor.song + (time - anchor.time)
            if abs(song - model.time) < 0.05 { return song }
        }
        anchor = (model.time, time)
        return model.time
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let model else { return }
        let layout = BeatTapLayout(size: bounds.size)
        let now = songTime(at: CACurrentMediaTime())
        for touch in touches {
            let point = touch.location(in: self)
            let song = now + Double((layout.lanesBottom - point.y) / layout.lanesHeight) * model.chart.lookAhead
            onTap(layout.lane(atX: point.x), song)
        }
    }

    private func render(at now: Double) {
        guard let model, bounds.width > 0 else { return }
        let chart = model.chart
        let layout = BeatTapLayout(size: bounds.size)
        func y(_ t: Double) -> CGFloat {
            layout.lanesBottom - CGFloat((t - now) / chart.lookAhead) * layout.lanesHeight
        }
        func tileRect(_ note: BeatTapNote) -> CGRect {
            layout.tileRect(lane: note.lane, top: y(note.time + chart.tileLength / 2), bottom: y(note.time - chart.tileLength / 2))
        }
        func addTile(_ rect: CGRect, to path: CGMutablePath) {
            let corner = min(layout.tileCorner, rect.width / 2, rect.height / 2)
            path.addRoundedRect(in: rect, cornerWidth: corner, cornerHeight: corner)
        }

        let gridPath = CGMutablePath()
        let first = Int(((now - chart.firstBeat) / chart.beat).rounded(.down)) - 1
        let last = Int(((now + chart.lookAhead - chart.firstBeat) / chart.beat).rounded(.up)) + 1
        for beat in first...max(first, last) {
            let lineY = y(chart.firstBeat + (Double(beat) + 0.5) * chart.beat)
            gridPath.move(to: CGPoint(x: 0, y: lineY))
            gridPath.addLine(to: CGPoint(x: bounds.width, y: lineY))
        }

        let pending = CGMutablePath(), hit = CGMutablePath(), missed = CGMutablePath(), goldPath = CGMutablePath()
        var goldRect: CGRect?
        for (index, note) in chart.notes.enumerated() {
            let rect = tileRect(note)
            guard rect.maxY > layout.lanesTop, rect.minY < layout.lanesBottom + 1 else { continue }
            switch model.states[index] {
            case .hit:
                addTile(rect, to: hit)
            case .missed:
                if model.time - (model.judgedAt[index] ?? model.time) < 0.4 { addTile(rect, to: missed) }
            case .pending where note.isGold:
                addTile(rect, to: goldPath)
                goldRect = rect
            case .pending:
                addTile(rect, to: pending)
            }
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        content.frame = bounds
        clip.frame = layout.lanesArea
        for shape in [grid, tiles, hits, misses, gold] { shape.frame = bounds }
        let traits = traitCollection
        func cg(_ color: Color) -> CGColor { UIColor(color).resolvedColor(with: traits).cgColor }
        grid.strokeColor = cg(Theme.mutedInk.opacity(0.3))
        tiles.fillColor = cg(Theme.accent)
        hits.fillColor = cg(Theme.accent)
        misses.fillColor = cg(Theme.failure)
        gold.fillColor = cg(Theme.warning)
        grid.path = gridPath
        tiles.path = pending
        hits.path = hit
        misses.path = missed
        gold.path = goldPath
        if let goldRect {
            let size = min(goldRect.width, goldRect.height) * 0.4
            let base = UIFont.systemFont(ofSize: size, weight: .heavy)
            let font = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
            goldLabel.string = NSAttributedString(string: "+\(Int(BeatTapModel.bonusSeconds))",
                                                  attributes: [.font: font, .foregroundColor: UIColor.white])
            goldLabel.contentsScale = traits.displayScale
            goldLabel.frame = CGRect(x: goldRect.minX, y: goldRect.midY - font.lineHeight / 2,
                                     width: goldRect.width, height: font.lineHeight)
            goldLabel.isHidden = false
        } else {
            goldLabel.isHidden = true
        }
        CATransaction.commit()
    }
}

/// Lets the display link call the view without keeping it alive.
private final class WeakTarget: NSObject {
    weak var view: BeatTapFieldView?
    init(_ view: BeatTapFieldView) { self.view = view }
    @objc func tick(_ link: CADisplayLink) {
        guard let view else { return link.invalidate() }
        view.tick(link)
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
