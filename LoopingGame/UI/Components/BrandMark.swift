import SwiftUI

/// The logo: two thumbs up facing each other, each with a cuff and sparks over the thumb. It is the app
/// icon's drawing without its background (`scripts/make_app_icon.swift` draws the same shapes).
/// In light mode the hands are ink and the cuffs and sparks vermillion; in dark mode the hands are
/// vermillion, the cuffs light and the sparks amber.
///
/// The logo is drawn centred in whatever frame it is given. With `animatesEntrance`, the hands fly in
/// from the sides of that frame, slam together and throw the sparks, once per launch; a tap plays it
/// again. Give it the full width of the screen so the hands start off screen.
///
/// The run's result card uses it too (`thumbsDown`, `replays`): after every game the hands fly in, thumbs
/// up for a win, or turned upside down for a loss.
struct BrandMark: View {
    var animatesEntrance = false
    /// Turns the hands upside down, sparks and all.
    var thumbsDown = false
    /// Plays the entrance every time the view appears, not just once per launch, quicker and with no thud.
    var replays = false

    @Environment(\.colorScheme) private var colorScheme
    @State private var entrance: Entrance

    private enum Entrance: Equatable {
        /// Hidden until the view appears, so the hands never flash in place first.
        case waiting
        case running(since: Date)
        case done
    }

    /// Where the hands and sparks are at one moment.
    private struct Pose {
        /// 1 with the hands off the sides of the frame, 0 with them home.
        var away: Double
        /// How far each hand sits outward from home, in design points. Negative pushes the fists together.
        var nudge: Double
        /// The sparks' length as a share of their full length. 0 hides them.
        var spark: Double

        static let rest = Pose(away: 0, nudge: 0, spark: 1)
    }

    private static var hasPlayedEntrance = false

    /// Two hands 102 points wide with a gap between the fists, and room for the sparks above them.
    private static let designSize = CGSize(width: 211, height: 140)
    /// How far the sparks reach above a hand's own origin.
    private static let sparkRoom: CGFloat = 27.5
    /// Half the gap between the fists: how far each hand travels past home to hit the other.
    private static let reach: Double = 3.5

    // The entrance's timing, in seconds.
    private static let lead = 0.3, flight = 0.4, settle = 0.6
    private static let impact = lead + flight

    /// The result card's entrance runs much faster: the fists meet about 0.15s in and settle by 0.35s.
    private var speed: Double { replays ? 2.8 : 1 }

    init(animatesEntrance: Bool = false, thumbsDown: Bool = false, replays: Bool = false) {
        self.animatesEntrance = animatesEntrance
        self.thumbsDown = thumbsDown
        self.replays = replays
        let plays = animatesEntrance && (replays || !Self.hasPlayedEntrance) && !UIAccessibility.isReduceMotionEnabled
        _entrance = State(initialValue: plays ? .waiting : .done)
    }

    var body: some View {
        Group {
            switch entrance {
            case .waiting:
                drawing(Pose(away: 1, nudge: 0, spark: 0))
            case .running(let start):
                TimelineView(.animation) { timeline in
                    drawing(Self.pose(at: timeline.date.timeIntervalSince(start) * speed))
                }
            case .done:
                drawing(.rest)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if animatesEntrance, !UIAccessibility.isReduceMotionEnabled { entrance = .running(since: .now) }
        }
        .onAppear {
            if entrance == .waiting {
                if replays {
                    // Skip most of the wait before the hands set off: the card is only up for a moment.
                    entrance = .running(since: .now.addingTimeInterval(-Self.lead / speed))
                } else {
                    Self.hasPlayedEntrance = true
                    entrance = .running(since: .now)
                }
            }
        }
        .task(id: entrance) {
            guard case .running(let start) = entrance else { return }
            try? await Task.sleep(for: .seconds(max(0, Self.impact / speed - Date.now.timeIntervalSince(start))))
            guard !Task.isCancelled else { return }
            if !replays { Haptics.thud() }
            try? await Task.sleep(for: .seconds(Self.settle / speed))
            if !Task.isCancelled, entrance == .running(since: start) { entrance = .done }
        }
        .accessibilityElement()
        .accessibilityLabel(thumbsDown ? "Two Thumbs Down" : "Two Thumbs Up")
        .accessibilityAddTraits([.isHeader, .isImage])
    }

    /// The entrance `t` seconds in: a short wait, the hands speeding in until the fists meet, then a
    /// bounce apart that dies away while the sparks shoot out.
    private static func pose(at t: Double) -> Pose {
        if t < lead { return Pose(away: 1, nudge: 0, spark: 0) }
        if t < impact {
            let u = (t - lead) / flight
            let eased = u * u * u
            return Pose(away: 1 - eased, nudge: -reach * eased, spark: 0)
        }
        let since = t - impact
        let swing = 2 * Double.pi * since / 0.26
        let nudge = exp(-since / 0.09) * (-reach * cos(swing) + 12 * sin(swing))
        // The sparks overshoot a little, then pull back to length.
        let p = min(1, since / 0.18) - 1
        let spark = 1 + 2.70158 * p * p * p + 1.70158 * p * p
        return Pose(away: 0, nudge: since < settle ? nudge : 0, spark: spark)
    }

    /// The logo's colours: the hand, its cuff and the sparks. Jumper's runner uses them too.
    static func colors(dark: Bool) -> (hand: Color, cuff: Color, spark: Color) {
        (dark ? Theme.highlight : Theme.ink, dark ? Theme.ink : Theme.highlight, dark ? Theme.warning : Theme.highlight)
    }

    private func drawing(_ pose: Pose) -> some View {
        let (handColor, cuffColor, sparkColor) = Self.colors(dark: colorScheme == .dark)
        return Canvas { context, size in
            let scale = min(size.width / Self.designSize.width, size.height / Self.designSize.height)
            guard scale > 0 else { return }
            // Far enough out that a whole hand is past the side of the frame.
            let offFrame = size.width / scale / 2 + 10
            let outward = pose.away * offFrame + pose.nudge
            context.translateBy(x: (size.width - Self.designSize.width * scale) / 2,
                                y: (size.height - Self.designSize.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            if thumbsDown {
                // Flip about the middle of the design frame, so the fists still sit in the same place.
                context.translateBy(x: 0, y: Self.designSize.height)
                context.scaleBy(x: 1, y: -1)
            }
            context.translateBy(x: 0, y: Self.sparkRoom)
            for mirrored in [false, true] {
                var hand = context
                if mirrored {
                    hand.translateBy(x: Self.designSize.width, y: 0)
                    hand.scaleBy(x: -1, y: 1)
                }
                hand.translateBy(x: -outward, y: 0)
                hand.fill(Self.hand, with: .color(handColor))
                hand.fill(Self.cuff, with: .color(cuffColor))
                if pose.spark > 0 {
                    hand.stroke(Self.sparks(length: pose.spark), with: .color(sparkColor),
                                style: StrokeStyle(lineWidth: 5.2, lineCap: .round))
                }
            }
        }
    }

    /// A thumbs-up hand about 110 points tall: the wrist on the left, the thumb up and four curled
    /// fingers on the right, divided by gaps that run out to the front of the fist. Jumper's runner is
    /// this hand on two legs.
    static let hand: Path = {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        let p = CGMutablePath()
        // Wrist, then up the back of the thumb, over its tip and down to the fist.
        p.move(to: pt(18, 70))
        p.addCurve(to: pt(30, 62), control1: pt(25, 70), control2: pt(27, 65))
        p.addCurve(to: pt(45, 32), control1: pt(36, 54), control2: pt(43, 46))
        p.addCurve(to: pt(59, 7), control1: pt(46, 22), control2: pt(47, 7))
        p.addCurve(to: pt(72, 26), control1: pt(70, 7), control2: pt(73, 16))
        p.addCurve(to: pt(69, 45), control1: pt(71, 34), control2: pt(68, 38))

        // Four fingers down the front, the middle finger furthest out.
        let fronts: [CGFloat] = [100, 102, 98, 92]
        let weights: [CGFloat] = [15.5, 14, 13.5, 11.5]
        let gap: CGFloat = 4, gapStart: CGFloat = 66, top: CGFloat = 45, bottom: CGFloat = 110
        let room = (bottom - top) - 3 * gap
        var y = top
        for i in 0..<4 {
            let height = weights[i] / weights.reduce(0, +) * room
            let radius = height / 2
            let cx = fronts[i] - radius
            p.addLine(to: pt(cx, y))
            p.addArc(center: pt(cx, y + radius), radius: radius, startAngle: -.pi / 2, endAngle: .pi / 2,
                     clockwise: false)
            y += height
            if i < 3 {
                p.addLine(to: pt(gapStart, y))
                p.addArc(center: pt(gapStart, y + gap / 2), radius: gap / 2, startAngle: -.pi / 2, endAngle: .pi / 2,
                         clockwise: true)
                y += gap
            }
        }

        // Along the bottom and back up to the wrist.
        p.addLine(to: pt(46, 110))
        p.addCurve(to: pt(18, 104), control1: pt(36, 110), control2: pt(30, 104))
        p.closeSubpath()
        return Path(p)
    }()

    /// The cuff the wrist comes out of.
    static let cuff = Path(roundedRect: CGRect(x: 0, y: 62, width: 24, height: 50), cornerRadius: 5)

    /// Five sparks fanned over the thumb's tip, at (59, 7), each drawn from its near end out to `length`
    /// of its full length.
    static func sparks(length: Double) -> Path {
        let lines: [(CGPoint, CGPoint)] = [
            (CGPoint(x: 59, y: -6), CGPoint(x: 59, y: -24)),
            (CGPoint(x: 51.5, y: -3.6), CGPoint(x: 41.2, y: -18.4)),
            (CGPoint(x: 66.5, y: -3.6), CGPoint(x: 76.8, y: -18.4)),
            (CGPoint(x: 46.8, y: 2.6), CGPoint(x: 35.5, y: -1.6)),
            (CGPoint(x: 71.2, y: 2.6), CGPoint(x: 82.5, y: -1.6)),
        ]
        var p = Path()
        for (from, to) in lines {
            p.move(to: from)
            p.addLine(to: CGPoint(x: from.x + (to.x - from.x) * length, y: from.y + (to.y - from.y) * length))
        }
        return p
    }
}
