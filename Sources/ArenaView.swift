import AppKit
import CoreText
import QuartzCore

private let ice = NSColor(hex: 0xDFFFFF)
private let cyan = NSColor(hex: 0x54DFFF)
private let gold = NSColor(hex: 0xFFE641)
private let coral = NSColor(hex: 0xFF2327)
private let navy = NSColor(hex: 0x091027)

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 255) / 255,
                  green: CGFloat((hex >> 8) & 255) / 255,
                  blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
}

struct ArenaScore {
    static let impactDelay = 0.145
    static let cooldown = 0.15
    static let comboWindow = 1.25

    private(set) var hits = 0
    private(set) var tokens = 0
    private(set) var combo = 0
    private(set) var reward = 0
    private(set) var lastHit: Date?
    private(set) var lastImpact: TimeInterval?

    @discardableResult
    mutating func hit(at time: TimeInterval, date: Date = Date()) -> Bool {
        if let lastImpact, time - lastImpact < Self.cooldown { return false }
        let inCombo = lastImpact.map { time - $0 <= Self.comboWindow } ?? false
        combo = inCombo ? min(combo + 1, 5) : 1
        reward = 128 * combo
        hits += 1
        tokens += reward
        lastHit = date
        lastImpact = time
        return true
    }
}

final class ArenaView: NSView {
    static let stage = CGSize(width: 464, height: 270)
    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
    private static let replies = [
        "HEY! I WAS CODING!", "EASY THERE!", "THAT WAS MY CACHE!",
        "THE TESTS ARE STILL RUNNING!", "I FELT THAT IN PROD.", "AGAIN? GIVE ME A SECOND!",
        "I'M GONNA NEED MORE TOKENS.", "OKAY, I'LL RUN IT AGAIN."
    ]

    var score = ArenaScore()
    var pet: PetKind = .codex {
        didSet { needsDisplay = true }
    }
    var swing: TimeInterval?
    private var clapFlashes: [(number: Int, time: TimeInterval)] = []
    private var clapNumber = 0
    var listening = false
    var reducedMotion = false
    var previewTime: TimeInterval?
    private var idleFrame = -1
    private let comicWords: [String: ComicWord]
    private var headline = (hit: -1, text: "MORE TOKENS.")

    /// Banner shouted on each hit; "MORE TOKENS." stays the most common.
    static let headlines = ["MORE TOKENS.", "MORE TOKENS.", "GO WORK.", "NO MISTAKE."]
    private static let impacts = ["CRACK!", "WHAM!", "BONK!", "POW!"]

    init() {
        let words = Set(Self.headlines + Self.impacts)
        comicWords = Dictionary(uniqueKeysWithValues: words.map { ($0, ComicWord($0)) })
        super.init(frame: CGRect(origin: .zero, size: Self.stage))
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel("Clap Arcade desktop pets")
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    var onDragEnded: ((CGPoint) -> Void)?
    private var dragStart: (pointer: CGPoint, origin: CGPoint)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        dragStart = (window.convertPoint(toScreen: event.locationInWindow), window.frame.origin)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let dragStart else { return }
        let pointer = window.convertPoint(toScreen: event.locationInWindow)
        window.setFrameOrigin(CGPoint(x: dragStart.origin.x + pointer.x - dragStart.pointer.x,
                                      y: dragStart.origin.y + pointer.y - dragStart.pointer.y))
    }

    override func mouseUp(with event: NSEvent) {
        guard let window, dragStart != nil else { return }
        dragStart = nil
        onDragEnded?(window.frame.origin)
    }

    func acknowledgeClap(at time: TimeInterval) {
        clapFlashes.removeAll { time - $0.time > 0.48 }
        clapNumber += 1
        clapFlashes.append((clapNumber, time))
        needsDisplay = true
    }

    func clearClapFlashes() {
        clapFlashes.removeAll()
        clapNumber = 0
    }

    func refresh(at time: TimeInterval) {
        let frame = Int(time * 6) % 18
        let animating = swing.map { time - $0 < 2.55 } ?? false
        if animating || frame != idleFrame {
            needsDisplay = true
            idleFrame = frame
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setBlendMode(.copy)
        context.setFillColor(NSColor.clear.cgColor)
        context.fill(bounds)
        context.setBlendMode(.normal)
        context.interpolationQuality = .none
        context.saveGState()
        context.scaleBy(x: bounds.width / Self.stage.width, y: bounds.height / Self.stage.height)
        drawScene(context, now: previewTime ?? CACurrentMediaTime())
        context.restoreGState()
    }

    private func drawScene(_ context: CGContext, now: TimeInterval) {
        let swingAge = swing.map { now - $0 } ?? 99
        let impactAge = score.lastImpact.map { now - $0 } ?? 99
        let impact = impactAge >= 0 && impactAge < 2.24
        let pose = WhipPose.at(age: swingAge, contactDelay: ArenaScore.impactDelay,
                               reducedMotion: reducedMotion)
        let motion = !reducedMotion
        let fresh = impactAge >= 0
        let recoil: CGFloat = motion && fresh && impactAge < 0.45
            ? -11 * exp(-impactAge * 10) * cos(impactAge * 23) : 0
        let lift: CGFloat = motion && fresh && impactAge < 0.34 ? sin(impactAge / 0.34 * .pi) * 8 : 0
        let squash: CGFloat = motion && fresh && impactAge < 0.5
            ? 0.17 * exp(-impactAge * 8) * cos(impactAge * 26) : 0
        let flash: CGFloat = fresh && impactAge < 0.09 ? 0.8 * (1 - unit(impactAge / 0.09)) : 0
        let blinking = motion && Int(now * 6) % 24 == 19

        context.saveGState()
        if motion && fresh && impactAge < 0.22 {
            let fade = 1 - impactAge / 0.22
            context.translateBy(x: sin(impactAge * 95) * 3.5 * fade, y: cos(impactAge * 71) * 2.5 * fade)
        }
        drawShadow(context, x: 119, y: 229, width: pet == .antigravity ? 74 : 108)
        drawShadow(context, x: 402, y: 229, width: 50)
        PixelCharacters.mascot(pet, in: context, center: CGPoint(x: 119 + recoil, y: 230 - lift),
                               hurt: fresh && impactAge < 0.61, blinking: blinking, time: now,
                               flash: flash, squash: squash, reducedMotion: reducedMotion)
        drawWhip(context, pose: pose, age: swingAge, impactAge: impactAge)
        PixelCharacters.person(in: context, center: CGPoint(x: 406, y: 229), hand: pose.hand,
                               lean: leanAngle(age: swingAge))
        drawHandle(context, pose: pose)
        PixelCharacters.fist(in: context, at: pose.hand)

        if impact {
            if motion { drawBurst(context, age: impactAge) }
            drawReaction(context, age: impactAge)
        }
        context.restoreGState()
        drawTicker(context, impactAge: impactAge)
        for flash in clapFlashes {
            let age = now - flash.time
            guard age >= 0, age < 0.48 else { continue }
            let index = CGFloat((flash.number - 1) % 5)
            let opacity = 1 - unit(age / 0.48)
            let x = 318 + index * 23
            let y = reducedMotion ? 159 : 157 - age * 32
            let frame = CGRect(x: x, y: y, width: 19, height: 16)
            rounded(context, frame, radius: 3, fill: navy.withAlphaComponent(opacity),
                    stroke: cyan.withAlphaComponent(opacity))
            label("✦", at: CGPoint(x: x + 5, y: y + 1), size: 10,
                  color: ice.withAlphaComponent(opacity), weight: .heavy)
        }
    }

    /// The wrangler rocks back on the wind-up and lunges into the crack.
    private func leanAngle(age: TimeInterval) -> CGFloat {
        let contact = ArenaScore.impactDelay
        guard !reducedMotion, age >= 0, age < contact + 0.6 else { return 0 }
        if age <= contact * 0.6 { return 0.09 * sin(age / (contact * 0.6) * .pi / 2) }
        if age <= contact { return 0.09 - 0.22 * ((age - contact * 0.6) / (contact * 0.4)) }
        let t = (age - contact) / 0.6
        return -0.13 * (1 - t * t * (3 - 2 * t))
    }

    private func drawShadow(_ context: CGContext, x: CGFloat, y: CGFloat, width: CGFloat) {
        context.setFillColor(NSColor.black.withAlphaComponent(0.16).cgColor)
        context.fillEllipse(in: CGRect(x: x - width / 2 - 6, y: y - 6, width: width + 12, height: 12))
        context.setFillColor(NSColor.black.withAlphaComponent(0.22).cgColor)
        context.fillEllipse(in: CGRect(x: x - width / 2, y: y - 4, width: width, height: 8))
    }

    private func drawWhip(_ context: CGContext, pose: WhipPose, age: TimeInterval, impactAge: TimeInterval) {
        let contact = ArenaScore.impactDelay
        let isActive = age <= contact + 0.51
        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)

        let windup = age / contact
        if !reducedMotion && windup > 0.25 && windup < 0.83 {
            let alpha = sin((windup - 0.25) / 0.58 * .pi)
            context.setShadow(offset: .zero, blur: 7, color: ice.withAlphaComponent(alpha * 0.7).cgColor)
            for offset: CGFloat in [-5, 6] {
                let rise = CGMutablePath()
                rise.move(to: CGPoint(x: pose.hand.x + offset * 0.42, y: pose.hand.y - 7))
                rise.addQuadCurve(to: CGPoint(x: 404 + offset * 1.6, y: 22 + abs(offset)),
                                  control: CGPoint(x: 397 + offset, y: 90))
                line(context, rise, color: ice.withAlphaComponent(alpha * 0.82), width: offset < 0 ? 1.2 : 1.8)
            }
            context.setShadow(offset: .zero, blur: 0, color: nil)
        }

        // Ghost lashes trail the fast part of the throw.
        if !reducedMotion && age > contact * 0.45 && age < contact + 0.1 {
            for (index, lag) in [0.014, 0.028, 0.042].enumerated() {
                let ghost = WhipPose.at(age: age - lag, contactDelay: contact, reducedMotion: false)
                line(context, ghost.path(), color: ice.withAlphaComponent(0.34 - CGFloat(index) * 0.1),
                     width: 3.2 - CGFloat(index) * 0.8)
            }
        }

        if !reducedMotion && impactAge >= 0 && impactAge < 0.24 {
            let alpha = 1 - unit(impactAge / 0.24)
            let streak = CGMutablePath()
            streak.move(to: CGPoint(x: 371, y: 209))
            streak.addCurve(to: CGPoint(x: 172, y: 216),
                            control1: CGPoint(x: 325, y: 249), control2: CGPoint(x: 249, y: 226))
            context.setShadow(offset: .zero, blur: 8, color: ice.withAlphaComponent(alpha).cgColor)
            line(context, streak, color: ice.withAlphaComponent(0.9 * alpha), width: 2)
            context.setShadow(offset: .zero, blur: 0, color: nil)
        }

        // Tapered, braided leather from the handle to the cracker.
        let points = pose.samples()
        let count = points.count
        func width(_ index: Int) -> CGFloat { 5.4 - 4.2 * CGFloat(index) / CGFloat(count - 1) }
        func segment(_ index: Int, _ shift: CGPoint = .zero) -> CGPath {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: points[index].x + shift.x, y: points[index].y + shift.y))
            path.addLine(to: CGPoint(x: points[index + 1].x + shift.x, y: points[index + 1].y + shift.y))
            return path
        }
        if isActive {
            context.setShadow(offset: .zero, blur: 9, color: gold.withAlphaComponent(0.55).cgColor)
        }
        for index in 0..<(count - 1) {
            line(context, segment(index), color: NSColor(hex: 0x2A140E), width: width(index) + 2.4)
        }
        context.setShadow(offset: .zero, blur: 0, color: nil)
        let leather = NSColor(hex: isActive ? 0xE39046 : 0xC9773A)
        let braid = NSColor(hex: isActive ? 0xA85A2A : 0x8E4B24)
        for index in 0..<(count - 1) {
            line(context, segment(index), color: index % 3 == 2 ? braid : leather, width: width(index))
        }
        let shine = NSColor(hex: 0xFFD9A0, alpha: 0.7)
        for index in stride(from: 0, to: count - 6, by: 3) {
            line(context, segment(index, CGPoint(x: -0.6, y: -0.9)), color: shine, width: max(0.8, width(index) * 0.32))
        }

        // The frayed cracker at the very tip.
        let tip = points[count - 1]
        let before = points[count - 3]
        let heading = atan2(tip.y - before.y, tip.x - before.x)
        for spread: CGFloat in [-0.55, -0.15, 0.3, 0.65] {
            let tuft = CGMutablePath()
            tuft.move(to: tip)
            tuft.addLine(to: CGPoint(x: tip.x + cos(heading + spread) * 6.5, y: tip.y + sin(heading + spread) * 6.5))
            line(context, tuft, color: isActive ? ice : NSColor(hex: 0xF3E6CF), width: 1.3)
        }
        context.restoreGState()
    }

    private func drawHandle(_ context: CGContext, pose: WhipPose) {
        let angle = atan2(pose.rootControl.y - pose.hand.y, pose.rootControl.x - pose.hand.x)
        let direction = CGPoint(x: cos(angle), y: sin(angle))
        func along(_ distance: CGFloat) -> CGPoint {
            CGPoint(x: pose.hand.x + direction.x * distance, y: pose.hand.y + direction.y * distance)
        }
        let grip = CGMutablePath()
        grip.move(to: along(-10))
        grip.addLine(to: along(9))
        context.saveGState()
        context.setLineCap(.round)
        line(context, grip, color: NSColor(hex: 0x1A1224), width: 8)
        line(context, grip, color: NSColor(hex: 0x6B3A22), width: 5.4)
        for distance: CGFloat in [-7, 7] {
            let band = CGMutablePath()
            band.move(to: along(distance - 1))
            band.addLine(to: along(distance + 1))
            line(context, band, color: gold, width: 5.4)
        }
        let knob = along(-12)
        context.setFillColor(NSColor(hex: 0x1A1224).cgColor)
        context.fillEllipse(in: CGRect(x: knob.x - 4.5, y: knob.y - 4.5, width: 9, height: 9))
        context.setFillColor(gold.cgColor)
        context.fillEllipse(in: CGRect(x: knob.x - 3, y: knob.y - 3, width: 6, height: 6))
        context.setFillColor(NSColor(hex: 0xFFF6C8).cgColor)
        context.fill(CGRect(x: knob.x - 2, y: knob.y - 2, width: 2, height: 2))
        context.restoreGState()
    }

    private func drawBurst(_ context: CGContext, age: TimeInterval) {
        guard age < 1.0 else { return }
        let origin = WhipPose.contact.tip
        let progress = powerOut(unit(age / 0.64), power: 2.5)
        let opacity = 1 - unit((age - 0.14) / 0.74)
        let palette = [gold, ice, cyan, NSColor(hex: 0x6A70FF), coral]
        let spin = CGFloat(score.hits % 7) * 0.45

        // Blinding pop at the moment of contact.
        if age < 0.08 {
            let t = age / 0.08
            let radius = 18 + t * 26
            context.setFillColor(NSColor.white.withAlphaComponent(0.85 * (1 - t)).cgColor)
            context.fillEllipse(in: CGRect(x: origin.x - radius, y: origin.y - radius, width: radius * 2, height: radius * 2))
        }

        // Comic starburst behind the impact word.
        if age < 0.34 {
            let grow = age < 0.05 ? powerOut(age / 0.05, power: 2) : 1 - powerOut(unit((age - 0.2) / 0.14), power: 2)
            func star(outer: CGFloat, inner: CGFloat) -> CGPath {
                let path = CGMutablePath()
                for point in 0..<28 {
                    let angle = CGFloat(point) * .pi / 14 + spin
                    let jag: CGFloat = point % 4 == 0 ? 1.25 : (point % 4 == 2 ? 0.92 : 1)
                    let radius = (point.isMultiple(of: 2) ? outer * jag : inner) * grow
                    let vertex = CGPoint(x: origin.x + cos(angle) * radius, y: origin.y + sin(angle) * radius * 0.86)
                    if point == 0 { path.move(to: vertex) } else { path.addLine(to: vertex) }
                }
                path.closeSubpath()
                return path
            }
            let outer = star(outer: 46, inner: 25)
            context.setFillColor(coral.cgColor)
            context.addPath(outer)
            context.fillPath()
            context.setFillColor(gold.cgColor)
            context.addPath(star(outer: 38, inner: 20))
            context.fillPath()
            context.setFillColor(NSColor(hex: 0xFFFBE6).cgColor)
            context.addPath(star(outer: 20, inner: 10))
            context.fillPath()
            line(context, outer, color: NSColor(hex: 0x3A0A0E), width: 1.5)
        }

        // Double shockwave.
        if age < 0.42 {
            let t = powerOut(unit(age / 0.42), power: 2.2)
            for (index, color) in [ice, cyan].enumerated() {
                let radius = (index == 0 ? 16 : 8) + t * (index == 0 ? 88 : 62)
                context.setStrokeColor(color.withAlphaComponent((1 - t) * 0.85).cgColor)
                context.setLineWidth(3.5 * (1 - t) + 0.5)
                context.strokeEllipse(in: CGRect(x: origin.x - radius, y: origin.y - radius * 0.72,
                                                 width: radius * 2, height: radius * 1.44))
            }
        }

        // Action lines.
        if age < 0.3 {
            let fade = 1 - unit(age / 0.3)
            for ray in 0..<14 {
                let angle = CGFloat(ray) * .pi * 2 / 14 + spin * 0.5 + 0.1
                let start = 30 + progress * 34
                let end = start + (ray.isMultiple(of: 2) ? 38 : 22) * fade
                let path = CGMutablePath()
                path.move(to: CGPoint(x: origin.x + cos(angle) * start, y: origin.y + sin(angle) * start))
                path.addLine(to: CGPoint(x: origin.x + cos(angle) * end, y: origin.y + sin(angle) * end))
                line(context, path, color: palette[ray % 3].withAlphaComponent(fade),
                     width: ray.isMultiple(of: 2) ? 2.6 : 1.4)
            }
        }

        // Pixel debris with gravity.
        for particle in 0..<30 {
            let angle = CGFloat(particle) * 2.39996 + CGFloat(score.hits % 6) * 0.11
            let range = CGFloat(22 + (particle * 31) % 109)
            let x = origin.x + cos(angle) * range * progress
            let y = origin.y + sin(angle) * range * progress + progress * progress * 34
            let size = CGFloat(2 + (particle * 3) % 5)
            let color = palette[particle % palette.count].withAlphaComponent(opacity)
            rect(context, x.rounded(), y.rounded(), size, size, color)
            if particle.isMultiple(of: 6) {
                rect(context, x.rounded() - size, y.rounded() + size, size * 3, 1, color)
                rect(context, x.rounded() + 1, y.rounded() - size, 1, size * 3, color)
            }
        }

        // Spinning token coins pop out of the pet.
        for coin in 0..<6 {
            let launch = -0.55 - CGFloat(coin) * 0.36 - CGFloat(score.hits % 3) * 0.05
            let speed = CGFloat(170 + (coin * 37) % 70)
            let t = CGFloat(age)
            let x = origin.x - 20 + cos(launch) * speed * t
            let y = origin.y + sin(launch) * speed * t + 330 * t * t
            let alpha = 1 - unit((age - 0.62) / 0.3)
            guard alpha > 0 else { continue }
            let turn = abs(cos(t * 15 + CGFloat(coin)))
            let width = 2 + 8 * turn
            let face = CGRect(x: x - width / 2, y: y - 5, width: width, height: 10)
            context.setFillColor(NSColor(hex: 0x6B4300, alpha: alpha).cgColor)
            context.fillEllipse(in: face.insetBy(dx: -1.2, dy: -1.2))
            context.setFillColor(gold.withAlphaComponent(alpha).cgColor)
            context.fillEllipse(in: face)
            if turn > 0.45 {
                context.setFillColor(NSColor(hex: 0xC98A00, alpha: alpha).cgColor)
                context.fill(CGRect(x: x - 0.75, y: y - 3, width: 1.5, height: 6))
                context.fill(CGRect(x: x - 2.5 * turn, y: y - 3, width: 5 * turn, height: 1.5))
                context.setFillColor(NSColor(hex: 0xFFFBE0, alpha: alpha).cgColor)
                context.fill(CGRect(x: face.minX + 1.5, y: y - 3, width: 1.2, height: 2.5))
            }
        }
    }

    private func drawReaction(_ context: CGContext, age: TimeInterval) {
        if headline.hit != score.hits {
            headline = (score.hits, Self.headlines.randomElement() ?? "MORE TOKENS.")
        }
        if age < 1.32 {
            let alpha = 1 - unit((age - 0.88) / 0.44)
            let enter = reducedMotion ? 1 : 0.9 + powerOut(unit(age / 0.16), power: 3) * 0.1
            let drift = reducedMotion ? 0 : (1 - powerOut(unit(age / 0.2), power: 3)) * 22
            let key: UInt32 = switch headline.text {
            case "GO WORK.": 0x1F5BFF
            case "NO MISTAKE.": 0x7A2BF0
            default: 0xFF2327
            }
            lettering(context, headline.text, x: 231, y: 75 + drift, size: 43 * enter, angle: -0.081,
                      fill: (0xFFFFFF, 0xC9E4FF), keyline: key, age: age, alpha: alpha)
        }
        if age < 0.86 {
            let alpha = 1 - unit((age - 0.53) / 0.33)
            let word = score.combo >= 3 ? "WHAM!"
                : (score.hits.isMultiple(of: 4) ? "BONK!" : (score.hits.isMultiple(of: 5) ? "POW!" : "CRACK!"))
            let enter = reducedMotion ? 1 : 0.8 + powerOut(unit(age / 0.1), power: 3) * 0.2
            lettering(context, word, x: 272, y: 154, size: 44 * enter, angle: -0.2,
                      fill: (0xFFF47A, 0xFFA51F), keyline: 0x4A2600, age: age, alpha: alpha)
        }
        if age >= 0.06 {
            let alpha = 1 - unit((age - 1.83) / 0.41)
            let text = Self.replies[(score.hits - 1) % Self.replies.count]
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .heavy),
                .foregroundColor: NSColor(hex: 0x19233B)
            ]
            let label = NSAttributedString(string: text, attributes: attributes)
            let width = ceil(label.size().width) + 21
            let pop = reducedMotion ? 1 : 0.85 + powerOut(unit((age - 0.06) / 0.12), power: 3) * 0.15
            let x: CGFloat = 27
            let y: CGFloat = 116
            let bubble = CGRect(x: x, y: y, width: width, height: 25)
            let tailX = min(x + width - 17, 120)
            let shape = CGMutablePath()
            shape.addRoundedRect(in: bubble, cornerWidth: 6, cornerHeight: 6)
            let tail = CGMutablePath()
            tail.move(to: CGPoint(x: tailX - 9, y: y + 24))
            tail.addLine(to: CGPoint(x: tailX + 4, y: y + 24))
            tail.addLine(to: CGPoint(x: tailX + 6, y: y + 34))
            tail.closeSubpath()
            context.saveGState()
            context.setAlpha(alpha)
            context.translateBy(x: tailX, y: y + 34)
            context.scaleBy(x: pop, y: pop)
            context.translateBy(x: -tailX, y: -(y + 34))
            context.setShadow(offset: CGSize(width: 0, height: 3), blur: 9,
                              color: NSColor.black.withAlphaComponent(0.55).cgColor)
            for path in [shape, tail] as [CGPath] {
                context.setFillColor(navy.cgColor)
                context.addPath(path)
                context.setLineWidth(4)
                context.setStrokeColor(navy.cgColor)
                context.drawPath(using: .fillStroke)
            }
            context.setShadow(offset: .zero, blur: 0, color: nil)
            for path in [shape, tail] as [CGPath] {
                context.setFillColor(ice.cgColor)
                context.addPath(path)
                context.fillPath()
            }
            context.setFillColor(NSColor.white.cgColor)
            context.fill(CGRect(x: x + 6, y: y + 3, width: width - 12, height: 1.5))
            label.draw(at: NSPoint(x: x + 10, y: y + 6))
            context.restoreGState()
        }
    }

    private func drawTicker(_ context: CGContext, impactAge: TimeInterval) {
        let x: CGFloat = 20
        let y: CGFloat = 239
        let backplate = CGRect(x: x, y: y, width: 424, height: 24)
        let isFresh = impactAge >= 0 && impactAge < 2.24
        rounded(context, backplate, radius: 5, fill: navy.withAlphaComponent(0.91),
                stroke: (isFresh ? cyan : ice).withAlphaComponent(isFresh ? 0.46 : 0.24))
        let led = listening ? cyan : NSColor(hex: 0x64738C)
        rect(context, x + 9, y + 10, 4, 4, led)
        let hits = score.hits.formatted()
        label("\(hits) \(score.hits == 1 ? "HIT" : "HITS")", at: CGPoint(x: x + 20, y: y + 5.5),
              size: 10, color: ice, weight: .heavy)
        let statsX = x + 100
        rect(context, statsX - 10, y + 6, 1, 12, ice.withAlphaComponent(0.20))
        label("\(score.tokens.formatted()) PLAY TOKENS", at: CGPoint(x: statsX, y: y + 5.5),
              size: 10, color: isFresh ? gold : ice, weight: .heavy)
        let clock = score.lastHit.map(Self.clock.string(from:)) ?? "—"
        let time = "LAST \(clock)"
        let timeWidth = labelWidth(time, size: 10, weight: .medium)
        label(time, at: CGPoint(x: backplate.maxX - timeWidth - 10, y: y + 5.5),
              size: 10, color: ice.withAlphaComponent(0.67), weight: .medium)
        guard isFresh else { return }
        let alpha = 1 - unit((impactAge - 1.62) / 0.62)
        let text = score.combo > 1 ? "+\(score.reward)  /  ×\(score.combo) COMBO" : "+\(score.reward) TOKENS"
        let chipWidth = labelWidth(text, size: 12, weight: .heavy) + 20
        let chipX = 236 - chipWidth / 2
        let chipY = (reducedMotion ? 207 : 218 - powerOut(unit(impactAge / 0.62), power: 2) * 26).rounded()
        context.saveGState()
        context.setAlpha(alpha)
        rounded(context, CGRect(x: chipX, y: chipY, width: chipWidth, height: 24), radius: 4,
                fill: navy, stroke: gold.withAlphaComponent(0.65))
        label(text, at: CGPoint(x: chipX + 10, y: chipY + 4), size: 12, color: gold, weight: .heavy)
        context.restoreGState()
    }

    /// Comic lettering: every glyph pops in on its own beat with a glow,
    /// a chunky extruded keyline and a vertical gradient fill.
    private func lettering(_ context: CGContext, _ text: String, x: CGFloat, y: CGFloat, size: CGFloat,
                           angle: CGFloat, fill: (top: UInt32, bottom: UInt32), keyline: UInt32,
                           age: TimeInterval, alpha: CGFloat) {
        guard let word = comicWords[text] else { return }
        let key = RGB(keyline)
        let extrude = key.mix(RGB(0x000000), 0.62)
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                  colors: [RGB(fill.top).cg(), RGB(fill.bottom).cg()] as CFArray,
                                  locations: [0, 1])
        context.saveGState()
        context.setAlpha(alpha)
        context.translateBy(x: x, y: y)
        context.rotate(by: angle)
        context.scaleBy(x: size / 48, y: -size / 48)
        context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0.17, d: 1, tx: -word.width / 2, ty: 0))
        context.setLineJoin(.round)
        for (index, letter) in word.letters.enumerated() {
            let local = reducedMotion ? 1 : backOut(unit((age - Double(index) * 0.013) / 0.1))
            guard local > 0.01 else { continue }
            let settle = reducedMotion ? 0 : 1 - unit(age / 0.45)
            let bounce = (index.isMultiple(of: 2) ? 1 : -1) * 3 * settle
            let tilt: CGFloat = (index.isMultiple(of: 2) ? 0.05 : -0.05) * (0.4 + settle)
            let pivot = CGPoint(x: letter.x + letter.width / 2, y: word.capHeight / 2)
            context.saveGState()
            context.translateBy(x: pivot.x, y: pivot.y + bounce)
            context.scaleBy(x: local, y: local)
            context.rotate(by: tilt)
            context.translateBy(x: -pivot.x + letter.x, y: -pivot.y)

            context.setShadow(offset: .zero, blur: 16, color: key.cg(0.9))
            context.addPath(letter.path)
            context.setStrokeColor(key.cg())
            context.setLineWidth(15)
            context.strokePath()
            context.setShadow(offset: .zero, blur: 0, color: nil)
            for step in stride(from: 5, through: 1, by: -1) {
                context.saveGState()
                context.translateBy(x: CGFloat(step) * 0.9, y: -CGFloat(step) * 1.1)
                context.addPath(letter.path)
                context.setStrokeColor(extrude.cg())
                context.setLineWidth(15)
                context.strokePath()
                context.restoreGState()
            }
            context.addPath(letter.path)
            context.setStrokeColor(key.cg())
            context.setLineWidth(14)
            context.strokePath()
            context.addPath(letter.path)
            context.setStrokeColor(extrude.cg())
            context.setLineWidth(3.5)
            context.strokePath()
            context.saveGState()
            context.addPath(letter.path)
            context.clip()
            if let gradient {
                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: word.capHeight),
                                           end: CGPoint(x: 0, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            context.setFillColor(RGB.white.cg(0.55))
            context.fill(CGRect(x: -10, y: word.capHeight * 0.78, width: letter.width + 20, height: 3))
            context.restoreGState()
            context.restoreGState()
        }
        context.restoreGState()
    }

    private func rect(_ context: CGContext, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: NSColor) {
        context.setFillColor(color.cgColor)
        context.fill(CGRect(x: x, y: y, width: w, height: h))
    }

    private func rounded(_ context: CGContext, _ rect: CGRect, radius: CGFloat, fill: NSColor, stroke: NSColor? = nil) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        context.setFillColor(fill.cgColor)
        context.addPath(path)
        context.fillPath()
        if let stroke { line(context, path, color: stroke, width: 1) }
    }

    private func line(_ context: CGContext, _ path: CGPath, color: NSColor, width: CGFloat) {
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(width)
        context.addPath(path)
        context.strokePath()
    }

    private func label(_ text: String, at point: CGPoint, size: CGFloat, color: NSColor, weight: NSFont.Weight) {
        (text as NSString).draw(at: point, withAttributes: [
            .font: NSFont.monospacedSystemFont(ofSize: size, weight: weight), .foregroundColor: color
        ])
    }

    private func labelWidth(_ text: String, size: CGFloat, weight: NSFont.Weight) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: size, weight: weight)]).width
    }

    private func unit(_ x: CGFloat) -> CGFloat { min(1, max(0, x)) }
    private func powerOut(_ x: CGFloat, power: CGFloat) -> CGFloat { 1 - pow(1 - x, power) }
    private func backOut(_ x: CGFloat) -> CGFloat {
        let t = x - 1
        return 1 + 2.70158 * t * t * t + 1.70158 * t * t
    }
}

/// Glyph outlines for one comic word, kept per letter so each can animate on its own.
struct ComicWord {
    let letters: [(path: CGPath, x: CGFloat, width: CGFloat)]
    let width: CGFloat
    let capHeight: CGFloat

    init(_ word: String) {
        let system = NSFont.systemFont(ofSize: 48, weight: .black)
        let font = CTFontCreateWithName(system.fontName as CFString, 48, nil)
        var letters: [(path: CGPath, x: CGFloat, width: CGFloat)] = []
        var pen: CGFloat = 0
        for code in word.utf16 {
            var code = code
            var glyph: CGGlyph = 0
            guard CTFontGetGlyphsForCharacters(font, &code, &glyph, 1) else { continue }
            var advance = CGSize.zero
            CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
            if let path = CTFontCreatePathForGlyph(font, glyph, nil) {
                letters.append((path, pen, advance.width))
            }
            pen += advance.width + (code == 32 ? 12 : 4.5)
        }
        self.letters = letters
        width = pen
        capHeight = CTFontGetCapHeight(font)
    }
}
