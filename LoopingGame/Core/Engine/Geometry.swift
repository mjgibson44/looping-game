import CoreGraphics
import Foundation

extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CGPoint, s: CGFloat) -> CGPoint { CGPoint(x: a.x * s, y: a.y * s) }

    var length: CGFloat { hypot(x, y) }

    func distance(to other: CGPoint) -> CGFloat { (self - other).length }

    /// Unit vector for an angle in radians (0 = +x, counter-clockwise in math space).
    static func unit(angle: Double) -> CGPoint { CGPoint(x: cos(angle), y: sin(angle)) }
}
