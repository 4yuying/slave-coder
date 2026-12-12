import CoreGraphics
import Foundation

/// The lash stays anchored to the on-screen handle while its tip follows an animated arc.
struct WhipPose {
    let hand: CGPoint
    let rootControl: CGPoint
    let bendControl: CGPoint
    let bend: CGPoint
    let tipControl1: CGPoint
    let tipControl2: CGPoint
    let tip: CGPoint

    private static let ready = WhipPose(
        hand: CGPoint(x: 384, y: 193),
        rootControl: CGPoint(x: 373, y: 209),
        bendControl: CGPoint(x: 363, y: 219),
        bend: CGPoint(x: 346, y: 223),
        tipControl1: CGPoint(x: 334, y: 227),
        tipControl2: CGPoint(x: 320, y: 224),
        tip: CGPoint(x: 325, y: 218)
    )
    private static let windup = WhipPose(
        hand: CGPoint(x: 398, y: 163),
        rootControl: CGPoint(x: 414, y: 131),
        bendControl: CGPoint(x: 442, y: 112),
        bend: CGPoint(x: 432, y: 91),
        tipControl1: CGPoint(x: 424, y: 71),
        tipControl2: CGPoint(x: 408, y: 82),
        tip: CGPoint(x: 417, y: 111)
    )
    private static let overhand = WhipPose(
        hand: CGPoint(x: 386, y: 163),
        rootControl: CGPoint(x: 367, y: 115),
        bendControl: CGPoint(x: 343, y: 80),
        bend: CGPoint(x: 299, y: 89),
        tipControl1: CGPoint(x: 280, y: 91),
        tipControl2: CGPoint(x: 268, y: 111),
        tip: CGPoint(x: 286, y: 113)
    )
    static let contact = WhipPose(
        hand: CGPoint(x: 376, y: 190),
        rootControl: CGPoint(x: 347, y: 138),
        bendControl: CGPoint(x: 310, y: 103),
        bend: CGPoint(x: 271, y: 111),
        tipControl1: CGPoint(x: 231, y: 116),
        tipControl2: CGPoint(x: 182, y: 147),
        tip: CGPoint(x: 166, y: 184)
    )
    private static let followThrough = WhipPose(
        hand: CGPoint(x: 375, y: 208),
        rootControl: CGPoint(x: 345, y: 235),
        bendControl: CGPoint(x: 301, y: 237),
        bend: CGPoint(x: 252, y: 231),
        tipControl1: CGPoint(x: 218, y: 228),
        tipControl2: CGPoint(x: 179, y: 217),
        tip: CGPoint(x: 157, y: 206)
    )

    static func at(age: TimeInterval, contactDelay: TimeInterval, reducedMotion: Bool) -> WhipPose {
        if reducedMotion {
            return age >= contactDelay && age < contactDelay + 0.43 ? contact : ready
        }
        let windupEnd = contactDelay * 0.48
        let overhandEnd = contactDelay * 0.72
        if age <= windupEnd { return ready.blend(to: windup, progress: age / windupEnd) }
        if age <= overhandEnd {
            return windup.blend(to: overhand, progress: (age - windupEnd) / (overhandEnd - windupEnd))
        }
        if age <= contactDelay {
            return overhand.blend(to: contact, progress: (age - overhandEnd) / (contactDelay - overhandEnd))
        }
        let afterContact = age - contactDelay
        if afterContact <= 0.08 { return contact }
        if afterContact <= 0.21 {
            return contact.blend(to: followThrough, progress: (afterContact - 0.08) / 0.13)
        }
        return followThrough.blend(to: ready, progress: (afterContact - 0.21) / 0.30)
    }

    func path() -> CGPath {
        let path = CGMutablePath()
        path.move(to: hand)
        path.addCurve(to: bend, control1: rootControl, control2: bendControl)
        path.addCurve(to: tip, control1: tipControl1, control2: tipControl2)
        return path
    }

    /// Points along the lash from the hand to the tip, for tapered drawing.
    func samples(perCurve count: Int = 22) -> [CGPoint] {
        func cubic(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, _ t: CGFloat) -> CGPoint {
            let u = 1 - t
            let x = u * u * u * a.x + 3 * u * u * t * b.x + 3 * u * t * t * c.x + t * t * t * d.x
            let y = u * u * u * a.y + 3 * u * u * t * b.y + 3 * u * t * t * c.y + t * t * t * d.y
            return CGPoint(x: x, y: y)
        }
        var points: [CGPoint] = []
        for index in 0...count {
            points.append(cubic(hand, rootControl, bendControl, bend, CGFloat(index) / CGFloat(count)))
        }
        for index in 1...count {
            points.append(cubic(bend, tipControl1, tipControl2, tip, CGFloat(index) / CGFloat(count)))
        }
        return points
    }

    private func blend(to other: WhipPose, progress: CGFloat) -> WhipPose {
        let t = min(1, max(0, progress))
        let eased = t * t * (3 - 2 * t)
        func point(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * eased, y: a.y + (b.y - a.y) * eased)
        }
        return WhipPose(
            hand: point(hand, other.hand),
            rootControl: point(rootControl, other.rootControl),
            bendControl: point(bendControl, other.bendControl),
            bend: point(bend, other.bend),
            tipControl1: point(tipControl1, other.tipControl1),
            tipControl2: point(tipControl2, other.tipControl2),
            tip: point(tip, other.tip)
        )
    }
}
