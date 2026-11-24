// Draws the app icon: a burst with game shapes thrown out around it, on the paper background.
// Usage: swift scripts/make_app_icon.swift LoopingGame/Assets.xcassets/AppIcon.appiconset/AppIcon.png [dark]
// "dark" draws it on the ink background, with paper and amber shapes.
import AppKit

let size = 1024
let unit = CGFloat(size) / 132  // the design is laid out on a 132-point square
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let isDark = CommandLine.arguments.count > 2 && CommandLine.arguments[2] == "dark"

func color(_ hex: UInt32) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
// Theme.background, ink, warning (amber) and highlight (vermillion), light values.
let paper = color(0xF6F1E7), ink = color(0x1D1B16), amber = color(0xE69F00), vermillion = color(0xD55E00)

let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
// Top-left origin, in design points.
ctx.translateBy(x: 0, y: CGFloat(size))
ctx.scaleBy(x: unit, y: -unit)

ctx.setFillColor(isDark ? ink : paper)
ctx.fill(CGRect(x: 0, y: 0, width: 132, height: 132))

let centre = CGPoint(x: 66, y: 66)

func rotated(_ degrees: CGFloat, about p: CGPoint, _ draw: () -> Void) {
    ctx.saveGState()
    ctx.translateBy(x: p.x, y: p.y)
    ctx.rotate(by: degrees * .pi / 180)
    ctx.translateBy(x: -p.x, y: -p.y)
    draw()
    ctx.restoreGState()
}

// Eight shapes in a ring: circle, square, triangle, repeating.
let ringColors = isDark
    ? [paper, amber, paper, amber, paper, amber, paper, amber]
    : [ink, amber, vermillion, ink, amber, vermillion, ink, amber]
let s: CGFloat = 17
for k in 0..<8 {
    let angle = CGFloat(k) * .pi / 4 + 0.3
    let p = CGPoint(x: centre.x + 46 * cos(angle), y: centre.y + 46 * sin(angle))
    ctx.setFillColor(ringColors[k])
    switch k % 3 {
    case 0:
        ctx.fillEllipse(in: CGRect(x: p.x - s * 0.55, y: p.y - s * 0.55, width: s * 1.1, height: s * 1.1))
    case 1:
        rotated(CGFloat(k) * 17, about: p) {
            let rect = CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: s * 0.24, cornerHeight: s * 0.24, transform: nil))
            ctx.fillPath()
        }
    default:
        let t = s * 1.1
        rotated(CGFloat(k) * 29, about: p) {
            ctx.move(to: CGPoint(x: p.x, y: p.y - t * 0.62))
            ctx.addLine(to: CGPoint(x: p.x + t * 0.6, y: p.y + t * 0.45))
            ctx.addLine(to: CGPoint(x: p.x - t * 0.6, y: p.y + t * 0.45))
            ctx.closePath()
            ctx.fillPath()
        }
    }
}

// The burst: a ten-point star, with a paper dot in the middle.
ctx.setFillColor(vermillion)
for i in 0..<20 {
    let r: CGFloat = i % 2 == 0 ? 31 : 17
    let a = CGFloat.pi * CGFloat(i) / 10 - .pi / 2
    let p = CGPoint(x: centre.x + r * cos(a), y: centre.y + r * sin(a))
    if i == 0 { ctx.move(to: p) } else { ctx.addLine(to: p) }
}
ctx.closePath()
ctx.fillPath()
ctx.setFillColor(paper)
ctx.fillEllipse(in: CGRect(x: centre.x - 8.5, y: centre.y - 8.5, width: 17, height: 17))

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Wrote \(out)")
