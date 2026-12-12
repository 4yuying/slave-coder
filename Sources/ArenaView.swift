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
    static let impactDelay = 0.075
    static let cooldown = 0.085
    static let comboWindow = 1.25

    private(set) var hits = 0
    private(set) var tokens = 0
    private(set) var combo = 0
    private(set) var reward = 0
    private(set) var lastHit: Date?
    private(set) var lastImpact: TimeInterval?
    private var recentRewards: [(time: TimeInterval, tokens: Int)] = []

    func tokensPerSecond(at time: TimeInterval) -> Int {
        recentRewards.reversed().prefix { time - $0.time < 1 }.reduce(0) { $0 + $1.tokens }
    }

    @discardableResult
    mutating func hit(at time: TimeInterval, date: Date = Date()) -> Bool {
        if let lastImpact, time - lastImpact < Self.cooldown { return false }
        let inCombo = lastImpact.map { time - $0 <= Self.comboWindow } ?? false
        combo = inCombo ? min(combo + 1, 5) : 1
        reward = 128 * combo
        hits += 1
        tokens += reward
        recentRewards.removeAll { time - $0.time >= 1 }
        recentRewards.append((time, reward))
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
        "THE TESTS ARE STILL RUNNING!", "I FELT THAT IN PROD!", "AGAIN? GIVE ME A SECOND!",
        "I'M GONNA NEED MORE TOKENS!", "OKAY, I'LL RUN IT AGAIN!"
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
    var showsTicker = true
    private var idleFrame = -1
    private let comicWords: [String: ComicWord]
    private var headline = (hit: -1, text: "MORE TOKENS!")
    private var impact = (hit: -1, text: "CRACK!")

    /// Banner shouted on each hit; "MORE TOKENS!" stays the most common.
    static let headlines = ["MORE TOKENS!", "MORE TOKENS!", "GO WORK!", "NO MISTAKE!"]
    /// The overlay window is drawn this much larger than the stage's own coordinates.
    static let zoom: CGFloat = 1.3
    private static let impacts = ["CRACK!", "WHAM!", "BONK!", "POW!", "SMACK!", "ZAP!", "BAM!", "THWACK!"]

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
        drawShadow(context, x: 128, y: 229, width: pet == .antigravity ? 58 : 82)
        drawShadow(context, x: 402, y: 229, width: 50)
        PixelCharacters.mascot(pet, in: context, center: CGPoint(x: 128 + recoil, y: 230 - lift),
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
        if showsTicker { drawTicker(context, impactAge: impactAge, now: now) }
        for flash in clapFlashes {
            let age = now - flash.time
            guard age >= 0, age < 0.48 else { continue }
            drawClapSpark(context, number: flash.number, age: age)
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

    /// Each heard clap pops a small glowing four-point sparkle that drifts up and fades.
    private func drawClapSpark(_ context: CGContext, number: Int, age: TimeInterval) {
        let t = unit(age / 0.48)
        let index = CGFloat((number - 1) % 5)
        let colors = [gold, cyan, NSColor(hex: 0xFF7AD9), NSColor(hex: 0xA6FF6B), ice]
        let color = colors[(number - 1) % colors.count]
        let center = CGPoint(x: 330 + index * 17 + (index.truncatingRemainder(dividingBy: 2) == 0 ? 0 : 3),
                             y: reducedMotion ? 160 : 164 - powerOut(t, power: 2) * 30)
        let grow = reducedMotion ? 1 : (t < 0.25 ? backOut(t / 0.25) : 1 - (t - 0.25) / 0.75 * 0.4)
        let size = 7.5 * grow
        let alpha = 1 - unit((t - 0.4) / 0.6)
        let star = CGMutablePath()
        for point in 0..<8 {
            let angle = CGFloat(point) * .pi / 4 - .pi / 2 + (reducedMotion ? 0 : t * 0.8)
            let radius = point.isMultiple(of: 2) ? size : size * 0.32
            let vertex = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            if point == 0 { star.move(to: vertex) } else { star.addLine(to: vertex) }
        }
        star.closeSubpath()
        context.saveGState()
        context.setAlpha(alpha)
        context.setShadow(offset: .zero, blur: 8, color: color.cgColor)
        context.addPath(star)
        context.setFillColor(color.cgColor)
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.setFillColor(NSColor.white.cgColor)
        context.fillEllipse(in: CGRect(x: center.x - 1.5, y: center.y - 1.5, width: 3, height: 3))
        if !reducedMotion && t < 0.5 {
            let ring = 3 + t * 22
            context.setStrokeColor(color.withAlphaComponent(0.7 * (1 - t * 2)).cgColor)
            context.setLineWidth(1.2)
            context.strokeEllipse(in: CGRect(x: center.x - ring, y: center.y - ring, width: ring * 2, height: ring * 2))
        }
        context.restoreGState()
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
            headline = (score.hits, Self.headlines.randomElement() ?? "MORE TOKENS!")
            // Every hit shouts a different sound effect than the last one.
            let previous = impact.text
            impact = (score.hits, Self.impacts.filter { $0 != previous }.randomElement() ?? "CRACK!")
        }
        if age < 1.32 {
            let alpha = 1 - unit((age - 0.88) / 0.44)
            let enter = reducedMotion ? 1 : 0.9 + powerOut(unit(age / 0.16), power: 3) * 0.1
            let drift = reducedMotion ? 0 : (1 - powerOut(unit(age / 0.2), power: 3)) * 22
            // The keyline keeps cycling through the rainbow while the banner is up.
            let hue = (CGFloat(score.hits) * 0.23 + (reducedMotion ? 0 : CGFloat(age) * 0.9))
                .truncatingRemainder(dividingBy: 1)
            let key = NSColor(hue: hue, saturation: 0.86, brightness: 1, alpha: 1)
            lettering(context, headline.text, x: 226, y: 66 + drift, size: 43 * enter, angle: -0.081,
                      fill: ice, keyline: key, heavy: true, alpha: alpha)
        }
        if age < 0.86 {
            let alpha = 1 - unit((age - 0.53) / 0.33)
            let word = impact.text
            let enter = reducedMotion ? 1 : 0.8 + powerOut(unit(age / 0.1), power: 3) * 0.2
            impactWord(context, word, x: 266, y: 160, size: 42 * enter, age: age, alpha: alpha)
        }
        if age >= 0.06 {
            drawBubble(context, text: Self.replies[(score.hits - 1) % Self.replies.count], age: age)
        }
    }

    /// The pet's comeback: a rounded comic bubble that wraps long lines so it
    /// stays clear of the impact word.
    private func drawBubble(_ context: CGContext, text: String, age: TimeInterval) {
        let alpha = 1 - unit((age - 1.83) / 0.41)
        let base = NSFont.systemFont(ofSize: 11.5, weight: .black)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 11.5) } ?? base
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineSpacing = 0
        let label = NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: NSColor(hex: 0x16203A), .paragraphStyle: style, .kern: 0.4
        ])
        let textBox = label.boundingRect(with: CGSize(width: 140, height: 80),
                                         options: [.usesLineFragmentOrigin, .usesFontLeading])
        let width = ceil(textBox.width) + 24
        let height = ceil(textBox.height) + 14
        let pop = reducedMotion ? 1 : 0.8 + backOut(unit((age - 0.06) / 0.16)) * 0.2
        let tailTip = CGPoint(x: 112, y: 162)
        let bubble = CGRect(x: 22, y: tailTip.y - 12 - height, width: width, height: height)
        let shape = CGMutablePath()
        shape.addRoundedRect(in: bubble, cornerWidth: 9, cornerHeight: 9)
        let tail = CGMutablePath()
        let tailBase = min(bubble.maxX - 22, tailTip.x - 4)
        tail.move(to: CGPoint(x: tailBase - 8, y: bubble.maxY - 1))
        tail.addLine(to: CGPoint(x: tailBase + 7, y: bubble.maxY - 1))
        tail.addLine(to: tailTip)
        tail.closeSubpath()
        context.saveGState()
        context.setAlpha(alpha)
        context.translateBy(x: tailTip.x, y: tailTip.y)
        context.scaleBy(x: pop, y: pop)
        context.rotate(by: -0.03)
        context.translateBy(x: -tailTip.x, y: -tailTip.y)
        context.setShadow(offset: CGSize(width: 0, height: 4), blur: 10,
                          color: NSColor.black.withAlphaComponent(0.5).cgColor)
        context.setLineJoin(.round)
        for path in [shape, tail] as [CGPath] {
            context.addPath(path)
            context.setFillColor(navy.cgColor)
            context.setStrokeColor(navy.cgColor)
            context.setLineWidth(5)
            context.drawPath(using: .fillStroke)
        }
        context.setShadow(offset: .zero, blur: 0, color: nil)
        for path in [shape, tail] as [CGPath] {
            context.addPath(path)
            context.setFillColor(NSColor.white.cgColor)
            context.fillPath()
        }
        // Soft lower shade and a glossy top edge give the bubble some volume.
        context.saveGState()
        context.addPath(shape)
        context.clip()
        context.setFillColor(NSColor(hex: 0xD7ECFF).cgColor)
        context.fill(CGRect(x: bubble.minX, y: bubble.maxY - 5, width: bubble.width, height: 5))
        context.restoreGState()
        let gloss = CGMutablePath()
        gloss.move(to: CGPoint(x: bubble.minX + 9, y: bubble.minY + 3.5))
        gloss.addLine(to: CGPoint(x: bubble.minX + min(46, bubble.width * 0.4), y: bubble.minY + 3.5))
        context.setLineCap(.round)
        line(context, gloss, color: NSColor(hex: 0xBFE6FF), width: 2)
        label.draw(with: CGRect(x: bubble.minX + 12, y: bubble.minY + 6, width: bubble.width - 24, height: textBox.height + 4),
                   options: [.usesLineFragmentOrigin, .usesFontLeading])
        context.restoreGState()
    }

    private func drawTicker(_ context: CGContext, impactAge: TimeInterval, now: TimeInterval) {
        let x: CGFloat = 20
        let y: CGFloat = 239
        let backplate = CGRect(x: x, y: y, width: 424, height: 24)
        let isFresh = impactAge >= 0 && impactAge < 2.24
        rounded(context, backplate, radius: 5, fill: navy.withAlphaComponent(0.91),
                stroke: (isFresh ? cyan : ice).withAlphaComponent(isFresh ? 0.46 : 0.24))
        let led = listening ? cyan : NSColor(hex: 0x64738C)
        rect(context, x + 9, y + 10, 4, 4, led)
        let hits = score.hits.formatted(.number.notation(.compactName))
        let clock = score.lastHit.map(Self.clock.string(from:)) ?? "—"
        let rate = score.tokensPerSecond(at: now)
        let rateColor = NSColor(hex: rate >= 2_000 ? 0xFF747D : rate >= 1_000 ? 0xFFDC66 : 0x80EDAE)

        for divider: CGFloat in [86, 192, 298] {
            rect(context, x + divider, y + 6, 1, 12, ice.withAlphaComponent(0.20))
        }
        tickerLabel("\(hits) \(score.hits == 1 ? "HIT" : "HITS")", x: x + 20, y: y, width: 58, color: ice)
        let tokens = score.tokens >= 1_000
            ? score.tokens.formatted(.number.notation(.compactName).precision(.fractionLength(1)))
            : score.tokens.formatted()
        tickerLabel("\(tokens) TOKENS",
                    x: x + 96, y: y, width: 86, color: isFresh ? gold : ice)
        tickerLabel("LAST \(clock)", x: x + 202, y: y, width: 86,
                    color: ice.withAlphaComponent(0.67), weight: .medium)
        let showWarning = rate >= 1_000
        let warningX = x + 305
        if rate >= 2_000 {
            context.setFillColor(rateColor.cgColor)
            context.beginPath()
            context.move(to: CGPoint(x: warningX + 5, y: y + 6))
            context.addLine(to: CGPoint(x: warningX + 10, y: y + 17))
            context.addLine(to: CGPoint(x: warningX, y: y + 17))
            context.closePath()
            context.fillPath()
            rect(context, warningX + 4.5, y + 9, 1, 4, navy)
            rect(context, warningX + 4.5, y + 14, 1, 1, navy)
        } else if showWarning {
            let bolt = [CGPoint(x: 6, y: 5), CGPoint(x: 1, y: 12), CGPoint(x: 5, y: 12),
                        CGPoint(x: 4, y: 18), CGPoint(x: 10, y: 10), CGPoint(x: 6, y: 10)]
            context.setFillColor(rateColor.cgColor)
            context.beginPath()
            context.addLines(between: bolt.map { CGPoint(x: warningX + $0.x, y: y + $0.y) })
            context.closePath()
            context.fillPath()
        }
        let rateInset: CGFloat = showWarning ? 320 : 305
        tickerLabel("\(rate.formatted()) TOKENS/S", x: x + rateInset, y: y, width: 409 - rateInset,
                    color: rateColor, alignRight: true)
        guard isFresh else { return }
        let alpha = 1 - unit((impactAge - 1.62) / 0.62)
        let text = score.combo > 1 ? "+\(score.reward) ×\(score.combo)" : "+\(score.reward)"
        let chipWidth = labelWidth(text, size: 9, weight: .heavy) + 12
        let chipX = 236 - chipWidth / 2
        let chipY = (reducedMotion ? 211 : 220 - powerOut(unit(impactAge / 0.62), power: 2) * 22).rounded()
        context.saveGState()
        context.setAlpha(alpha)
        rounded(context, CGRect(x: chipX, y: chipY, width: chipWidth, height: 15), radius: 7.5,
                fill: navy.withAlphaComponent(0.92), stroke: gold.withAlphaComponent(0.55))
        label(text, at: CGPoint(x: chipX + 6, y: chipY + 2), size: 9, color: gold, weight: .heavy)
        context.restoreGState()
    }

    private func tickerLabel(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat, color: NSColor,
                             weight: NSFont.Weight = .heavy, alignRight: Bool = false) {
        let idealWidth = labelWidth(text, size: 10, weight: weight)
        let size = 10 * min(1, width / max(1, idealWidth))
        let inset = alignRight ? max(0, width - labelWidth(text, size: size, weight: weight)) : 0
        label(text, at: CGPoint(x: x + inset, y: y + (24 - size) / 2 - 1.5),
              size: size, color: color, weight: weight)
    }

    /// Comic lettering: every glyph pops in on its own beat with a glow,
    /// a chunky extruded keyline and a vertical gradient fill.
    /// The impact shout: a spiky red comic balloon with halftone dots, then
    /// chunky yellow-to-orange letters with a 3D drop and a glossy top.
    private func impactWord(_ context: CGContext, _ text: String, x: CGFloat, y: CGFloat,
                            size: CGFloat, age: TimeInterval, alpha: CGFloat) {
        guard let word = comicWords[text] else { return }
        let path = word.path
        let box = path.boundingBoxOfPath
        let shake: CGFloat = reducedMotion ? 0 : sin(age * 70) * 0.05 * (1 - unit(age / 0.18))
        context.saveGState()
        context.setAlpha(alpha)
        context.translateBy(x: x, y: y)
        context.rotate(by: -0.2 + shake)
        context.scaleBy(x: size / 48, y: -size / 48)
        context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0.17, d: 1, tx: -box.midX, ty: 0))

        // Spiky balloon behind the word.
        let center = CGPoint(x: box.midX, y: box.midY)
        let plateGrow = reducedMotion ? 1 : powerOut(unit(age / 0.08), power: 2)
        let plate = CGMutablePath()
        let spikes = 22
        for point in 0..<(spikes * 2) {
            let angle = CGFloat(point) * .pi / CGFloat(spikes) + 0.1
            let jitter = CGFloat((point * 37 + score.hits * 11) % 9) / 9
            let outer = point.isMultiple(of: 2)
            let rx = (box.width / 2 + (outer ? 16 + jitter * 10 : 7)) * plateGrow
            let ry = (box.height / 2 + (outer ? 18 + jitter * 10 : 8)) * plateGrow
            let vertex = CGPoint(x: center.x + cos(angle) * rx, y: center.y + sin(angle) * ry)
            if point == 0 { plate.move(to: vertex) } else { plate.addLine(to: vertex) }
        }
        plate.closeSubpath()
        context.setLineJoin(.miter)
        context.setShadow(offset: .zero, blur: 14, color: NSColor(hex: 0xFF5A1F, alpha: 0.8).cgColor)
        context.addPath(plate)
        context.setFillColor(NSColor(hex: 0xE8262B).cgColor)
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.saveGState()
        context.addPath(plate)
        context.clip()
        context.setFillColor(NSColor(hex: 0xB8141E).cgColor)
        var row = 0
        for dotY in stride(from: box.minY - 50, through: box.maxY + 50, by: 9) {
            let shift: CGFloat = row.isMultiple(of: 2) ? 0 : 4.5
            for dotX in stride(from: box.minX - 70 + shift, through: box.maxX + 70, by: 9) {
                let fall = unit((dotY - box.minY + 50) / (box.height + 100))
                let radius = 1 + 2.2 * (1 - fall)
                context.fillEllipse(in: CGRect(x: dotX - radius, y: dotY - radius, width: radius * 2, height: radius * 2))
            }
            row += 1
        }
        context.restoreGState()
        context.addPath(plate)
        context.setStrokeColor(NSColor(hex: 0x2A0608).cgColor)
        context.setLineWidth(4)
        context.strokePath()

        // Letters: 3D drop, thick keyline, gradient face, glossy top band.
        context.setLineJoin(.round)
        let drop = NSColor(hex: 0x5A1600).cgColor
        for step in stride(from: 6, through: 1, by: -1) {
            context.saveGState()
            context.translateBy(x: CGFloat(step) * 0.9, y: -CGFloat(step) * 1.1)
            context.addPath(path)
            context.setFillColor(drop)
            context.setStrokeColor(drop)
            context.setLineWidth(9)
            context.drawPath(using: .fillStroke)
            context.restoreGState()
        }
        context.addPath(path)
        context.setStrokeColor(NSColor(hex: 0x220900).cgColor)
        context.setLineWidth(9)
        context.strokePath()
        context.saveGState()
        context.addPath(path)
        context.clip()
        let colors = [RGB(0xFFFBC2).cg(), RGB(0xFFD728).cg(), RGB(0xFF9A0A).cg(), RGB(0xFF6A00).cg()] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors,
                                     locations: [0, 0.38, 0.75, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: box.maxY), end: CGPoint(x: 0, y: box.minY),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        context.setFillColor(NSColor.white.withAlphaComponent(0.55).cgColor)
        context.fill(CGRect(x: box.minX - 10, y: box.maxY - box.height * 0.2, width: box.width + 20, height: 3.5))
        context.restoreGState()
        context.restoreGState()
    }

    private func lettering(_ context: CGContext, _ text: String, x: CGFloat, y: CGFloat,
                           size: CGFloat, angle: CGFloat, fill: NSColor, keyline: NSColor, heavy: Bool, alpha: CGFloat) {
        guard let path = comicWords[text]?.path else { return }
        let headline = heavy
        let width = path.boundingBoxOfPath.width
        context.saveGState()
        context.setAlpha(alpha)
        context.translateBy(x: x, y: y)
        context.rotate(by: angle)
        context.scaleBy(x: size / 48, y: -size / 48)
        context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0.17, d: 1, tx: -width / 2, ty: 0))
        context.setLineJoin(.round)
        context.setShadow(offset: .zero, blur: 18, color: (headline ? keyline : gold).cgColor)
        line(context, path, color: keyline, width: headline ? 13 : 8)
        context.setShadow(offset: .zero, blur: 0, color: nil)
        line(context, path, color: keyline, width: headline ? 7 : 5)
        context.setFillColor(fill.cgColor)
        context.addPath(path)
        context.fillPath()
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

/// Glyph outlines for one comic word.
struct ComicWord {
    let letters: [(path: CGPath, x: CGFloat, width: CGFloat)]
    let path: CGPath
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
            pen += advance.width - 0.7
        }
        self.letters = letters
        let whole = CGMutablePath()
        for letter in letters { whole.addPath(letter.path, transform: CGAffineTransform(translationX: letter.x, y: 0)) }
        path = whole
        width = pen
        capHeight = CTFontGetCapHeight(font)
    }
}
