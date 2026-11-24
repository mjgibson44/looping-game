// Draws the app icon: two thumbs up facing each other, a sleeve coming in from each side and sparks over each thumb.
// Usage: swift scripts/make_app_icon.swift LoopingGame/Assets.xcassets/AppIcon.appiconset/AppIcon.png [paper]
// "paper" draws it on the paper background, with ink hands and vermillion sleeves and sparks.
import AppKit

let size = 1024
let unit = CGFloat(size) / 180  // the design is laid out on a 180-point square
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let onPaper = CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "paper"

func color(_ hex: UInt32) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
// Theme.background and ink, light values. The hands and sparks use the icon's own red and yellow, which are
// brighter than Theme.highlight and Theme.warning so the two stay apart at home-screen size.
let paper = color(0xF6F1E7), ink = color(0x1D1B16), amber = color(0xF2B33D), vermillion = color(0xE4572E)

let background = onPaper ? paper : ink
let handColor = onPaper ? ink : vermillion
let sleeveColor = onPaper ? vermillion : paper
let sparkColor = onPaper ? vermillion : amber

let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
// Top-left origin, in design points.
ctx.translateBy(x: 0, y: CGFloat(size))
ctx.scaleBy(x: unit, y: -unit)

ctx.setFillColor(background)
ctx.fill(CGRect(x: 0, y: 0, width: 180, height: 180))

func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

/// A thumbs-up hand in its own coordinates (about 110 points tall): the wrist on the left, the thumb up
/// and four curled fingers on the right, divided by gaps that run out to the front of the fist.
func handPath() -> CGPath {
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
        p.addArc(center: pt(cx, y + radius), radius: radius, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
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
    return p
}

/// A hand with its sleeve and the sparks over its thumb.
func drawHand() {
    ctx.setFillColor(handColor)
    ctx.addPath(handPath())
    ctx.fillPath()

    // The sleeve runs off the side of the icon.
    ctx.setFillColor(sleeveColor)
    ctx.addPath(CGPath(roundedRect: CGRect(x: -40, y: 62, width: 64, height: 50), cornerWidth: 5, cornerHeight: 5,
                       transform: nil))
    ctx.fillPath()

    // Five sparks fanned over the thumb's tip, at (59, 7).
    let sparks: [(CGPoint, CGPoint)] = [
        (pt(59, -6), pt(59, -24)),
        (pt(51.5, -3.6), pt(41.2, -18.4)), (pt(66.5, -3.6), pt(76.8, -18.4)),
        (pt(46.8, 2.6), pt(35.5, -1.6)), (pt(71.2, 2.6), pt(82.5, -1.6)),
    ]
    ctx.setStrokeColor(sparkColor)
    ctx.setLineWidth(5.2)
    ctx.setLineCap(.round)
    for (from, to) in sparks {
        ctx.move(to: from)
        ctx.addLine(to: to)
    }
    ctx.strokePath()
}

// The left hand, then its mirror image on the right.
ctx.saveGState()
ctx.translateBy(x: -4.8, y: 50)
ctx.scaleBy(x: 0.9, y: 0.9)
drawHand()
ctx.restoreGState()

ctx.saveGState()
ctx.translateBy(x: 184.8, y: 50)
ctx.scaleBy(x: -0.9, y: 0.9)
drawHand()
ctx.restoreGState()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Wrote \(out)")
