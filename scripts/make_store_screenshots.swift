// Composes the captioned App Store screenshots (1320×2868, the 6.9-inch iPhone size) from raw
// simulator screenshots: a headline on the paper background over the screenshot in a rounded frame.
// Usage: swift scripts/make_store_screenshots.swift AppStore/raw AppStore/screenshots
import AppKit

let args = CommandLine.arguments
let rawDir = args.count > 1 ? args[1] : "AppStore/raw"
let outDir = args.count > 2 ? args[2] : "AppStore/screenshots"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

let shots: [(file: String, caption: String)] = [
    ("01-home.png", "Tiny games.\nOne clock."),
    ("07-roadCrossing.png", "Win a game,\nwin back time."),
    ("03-pathfinder.png", "Puzzles\none moment."),
    ("05-ski.png", "Reflexes\nthe next."),
    ("04-spotDifference.png", "29 tiny games\nto master."),
    ("06-islandGolf.png", "How long\ncan you last?"),
]

let W = 1320, H = 2868
func color(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
let ink = color(0x1D1B16), vermillion = color(0xD55E00), paperDeep = color(0xE7E0D0)

func roundedHeavy(_ size: CGFloat) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: .heavy)
    guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
    return NSFont(descriptor: descriptor, size: size) ?? base
}

for (index, shot) in shots.enumerated() {
    guard let image = NSImage(contentsOfFile: "\(rawDir)/\(shot.file)") else {
        print("Missing \(shot.file)"); continue
    }
    // No alpha channel: App Store Connect rejects screenshots that have one.
    let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)

    // The background is a shade deeper than the app's paper, so the screenshot stands out on it.
    paperDeep.setFill()
    NSRect(x: 0, y: 0, width: W, height: H).fill()

    // Headline, top left, with the logo's bar under it.
    let style = NSMutableParagraphStyle()
    style.lineHeightMultiple = 0.86
    let text = NSAttributedString(string: shot.caption, attributes: [
        .font: roundedHeavy(150), .foregroundColor: ink, .paragraphStyle: style, .kern: -3,
    ])
    let textRect = NSRect(x: 96, y: H - 150 - 330, width: W - 192, height: 330)
    text.draw(with: textRect, options: [.usesLineFragmentOrigin])
    let track = NSBezierPath(roundedRect: NSRect(x: 96, y: H - 560, width: 420, height: 30), xRadius: 15, yRadius: 15)
    color(0xD3CAB6).setFill(); track.fill()
    let fill = NSBezierPath(roundedRect: NSRect(x: 96, y: H - 560, width: 260, height: 30), xRadius: 15, yRadius: 15)
    vermillion.setFill(); fill.fill()

    // The screenshot, in a rounded frame that runs off the bottom edge.
    let shotW: CGFloat = 1080
    let shotH = shotW * image.size.height / image.size.width
    let top = CGFloat(H) - 660
    let frame = NSRect(x: (CGFloat(W) - shotW) / 2, y: top - shotH, width: shotW, height: shotH)
    let bezel = NSBezierPath(roundedRect: frame.insetBy(dx: -18, dy: -18), xRadius: 150, yRadius: 150)
    ink.setFill(); bezel.fill()
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: frame, xRadius: 132, yRadius: 132).addClip()
    image.draw(in: frame)
    NSGraphicsContext.restoreGraphicsState()

    let name = String(format: "%02d", index + 1) + "-" + String(shot.file.dropFirst(3))
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
    print("Wrote \(outDir)/\(name)")
}
