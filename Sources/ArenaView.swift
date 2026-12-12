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
    private let comicPaths: [String: CGPath]

    init() {
        let headlines = ["MORE TOKENS.", "CRACK!", "WHAM!", "BONK!"]
        comicPaths = Dictionary(uniqueKeysWithValues: headlines.map { ($0, Self.comicPath($0)) })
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
        let recoil: CGFloat = !reducedMotion && impactAge < 0.45
            ? -11 * exp(-impactAge * 10) * cos(impactAge * 23) : 0
        let lift: CGFloat = !reducedMotion && impactAge < 0.34 ? sin(impactAge / 0.34 * .pi) * 8 : 0
        let blinking = !reducedMotion && Int(now * 6) % 24 == 19

        drawShadow(context, x: 119, y: 229, width: 94)
        drawShadow(context, x: 406, y: 229, width: 35)
        PixelCharacters.mascot(pet, in: context, center: CGPoint(x: 119 + recoil, y: 230 - lift),
                              hurt: impactAge < 0.61, blinking: blinking)
        drawWhip(context, pose: pose, age: swingAge, impactAge: impactAge)
        PixelCharacters.person(in: context, center: CGPoint(x: 406, y: 229), hand: pose.hand)
        drawHandle(context, pose: pose)

        if impact {
            if !reducedMotion { drawBurst(context, age: impactAge) }
            drawReaction(context, age: impactAge)
        }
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

    private func drawShadow(_ context: CGContext, x: CGFloat, y: CGFloat, width: CGFloat) {
        context.setFillColor(NSColor.black.withAlphaComponent(0.23).cgColor)
        context.fillEllipse(in: CGRect(x: x - width / 2, y: y - 5, width: width, height: 9))
    }

    private func drawWhip(_ context: CGContext, pose: WhipPose, age: TimeInterval, impactAge: TimeInterval) {
        let isActive = age <= ArenaScore.impactDelay + 0.51
        let leather = NSColor(hex: isActive ? 0xE89939 : 0xD38A42)
        let highlight = NSColor(hex: 0xFFE1A8)
        let path = pose.path()

        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)

        let windup = age / ArenaScore.impactDelay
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

        if isActive {
            context.setShadow(offset: .zero, blur: 8, color: gold.withAlphaComponent(0.62).cgColor)
        }
        line(context, path, color: NSColor(hex: 0x3C201B, alpha: 0.8), width: 4.5)
        context.setShadow(offset: .zero, blur: 0, color: nil)
        line(context, path, color: leather, width: isActive ? 2.8 : 2)
        let tip = CGMutablePath()
        let approach = CGPoint(x: pose.tip.x + (pose.tipControl2.x - pose.tip.x) * 0.14,
                               y: pose.tip.y + (pose.tipControl2.y - pose.tip.y) * 0.14)
        tip.move(to: approach)
        tip.addLine(to: pose.tip)
        line(context, tip, color: isActive ? ice : highlight, width: isActive ? 2.4 : 1.4)
        context.restoreGState()
    }

    private func drawHandle(_ context: CGContext, pose: WhipPose) {
        let grip = CGMutablePath()
        let angle = atan2(pose.rootControl.y - pose.hand.y, pose.rootControl.x - pose.hand.x)
        grip.move(to: CGPoint(x: pose.hand.x - cos(angle) * 4, y: pose.hand.y - sin(angle) * 4))
        grip.addLine(to: CGPoint(x: pose.hand.x + cos(angle) * 9, y: pose.hand.y + sin(angle) * 9))
        context.saveGState()
        context.setLineCap(.square)
        line(context, grip, color: NSColor(hex: 0x3D2427), width: 4)
        line(context, grip, color: NSColor(hex: 0xB96533), width: 2)
        context.restoreGState()
    }

    private func drawBurst(_ context: CGContext, age: TimeInterval) {
        guard age < 0.88 else { return }
        let origin = WhipPose.contact.tip
        let progress = powerOut(unit(age / 0.64), power: 2.5)
        let opacity = 1 - unit((age - 0.14) / 0.74)
        let palette = [gold, ice, cyan, NSColor(hex: 0x6A70FF), coral]

        if age < 0.32 {
            let ringAlpha = 1 - unit(age / 0.32)
            let ring = 14 + progress * 70
            context.setStrokeColor(gold.withAlphaComponent(ringAlpha * 0.7).cgColor)
            context.setLineWidth(2)
            context.strokeEllipse(in: CGRect(x: origin.x - ring, y: origin.y - ring, width: ring * 2, height: ring * 2))
            let flash = CGMutablePath()
            for point in 0..<16 {
                let angle = CGFloat(point) * .pi / 8 - .pi / 2
                let radius: CGFloat = point.isMultiple(of: 2) ? 27 : 6
                let vertex = CGPoint(x: origin.x + cos(angle) * radius, y: origin.y + sin(angle) * radius)
                if point == 0 { flash.move(to: vertex) } else { flash.addLine(to: vertex) }
            }
            flash.closeSubpath()
            if age < 0.19 {
                context.setFillColor(ice.withAlphaComponent(1 - unit(age / 0.19)).cgColor)
                context.addPath(flash)
                context.fillPath()
                rect(context, origin.x - 3, origin.y - 3, 6, 6, gold)
            }
            for ray in 0..<9 {
                let angle = CGFloat(ray) * .pi * 2 / 9 + 0.2
                let start = 11 + progress * 39
                let end = start + (ray.isMultiple(of: 2) ? 34 : 18) * ringAlpha
                let path = CGMutablePath()
                path.move(to: CGPoint(x: origin.x + cos(angle) * start, y: origin.y + sin(angle) * start))
                path.addLine(to: CGPoint(x: origin.x + cos(angle) * end, y: origin.y + sin(angle) * end))
                line(context, path, color: palette[ray % 3].withAlphaComponent(ringAlpha), width: ray.isMultiple(of: 2) ? 2.5 : 1.5)
            }
        }

        for particle in 0..<28 {
            let angle = CGFloat(particle) * 2.39996 + CGFloat(score.hits % 6) * 0.11
            let range = CGFloat(22 + (particle * 31) % 109)
            let x = origin.x + cos(angle) * range * progress
            let y = origin.y + sin(angle) * range * progress + progress * progress * 27
            let size = CGFloat(2 + (particle * 3) % 5)
            let color = palette[particle % palette.count].withAlphaComponent(opacity)
            rect(context, x.rounded(), y.rounded(), size, size, color)
            if particle.isMultiple(of: 6) {
                rect(context, x.rounded() - size, y.rounded() + size, size * 3, 1, color)
                rect(context, x.rounded() + 1, y.rounded() - size, 1, size * 3, color)
            }
        }
        if age < 0.10 {
            rect(context, origin.x - 4, origin.y - 4, 9, 9, ice.withAlphaComponent(1 - unit(age / 0.10)))
        }
    }

    private func drawReaction(_ context: CGContext, age: TimeInterval) {
        if age < 1.28 {
            let alpha = 1 - unit((age - 0.84) / 0.44)
            let enter = reducedMotion ? 1 : 0.84 + powerOut(unit(age / 0.14), power: 3) * 0.16
            let drift = reducedMotion ? 0 : (1 - enter) * 35
            lettering(context, "MORE TOKENS.", x: 231, y: 75 + drift, size: 43 * enter,
                      angle: -0.081, fill: ice, keyline: coral, alpha: alpha)
        }
        if age < 0.83 {
            let alpha = 1 - unit((age - 0.51) / 0.32)
            let word = score.combo >= 3 ? "WHAM!" : (score.hits.isMultiple(of: 4) ? "BONK!" : "CRACK!")
            let enter = reducedMotion ? 1 : 0.78 + powerOut(unit(age / 0.095), power: 3) * 0.22
            lettering(context, word, x: 272, y: 154, size: 44 * enter,
                      angle: -0.20, fill: gold, keyline: NSColor(hex: 0x4A3200), alpha: alpha)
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
            let x: CGFloat = 27
            let y: CGFloat = 125
            context.saveGState()
            context.setAlpha(alpha)
            context.setShadow(offset: CGSize(width: 0, height: 2), blur: 9, color: NSColor.black.withAlphaComponent(0.55).cgColor)
            rounded(context, CGRect(x: x, y: y, width: width, height: 25), radius: 4, fill: ice)
            context.setShadow(offset: .zero, blur: 0, color: nil)
            let tail = CGMutablePath()
            let tailX = min(x + width - 17, 120)
            tail.move(to: CGPoint(x: tailX - 9, y: y + 23))
            tail.addLine(to: CGPoint(x: tailX + 4, y: y + 23))
            tail.addLine(to: CGPoint(x: tailX + 5, y: y + 32))
            tail.closeSubpath()
            context.setFillColor(ice.cgColor)
            context.addPath(tail)
            context.fillPath()
            label.draw(at: NSPoint(x: x + 10, y: y + 5))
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

    private func lettering(_ context: CGContext, _ text: String, x: CGFloat, y: CGFloat,
                           size: CGFloat, angle: CGFloat, fill: NSColor, keyline: NSColor, alpha: CGFloat) {
        guard let path = comicPaths[text] else { return }
        let width = path.boundingBoxOfPath.width
        context.saveGState()
        context.setAlpha(alpha)
        context.translateBy(x: x, y: y)
        context.rotate(by: angle)
        context.scaleBy(x: size / 48, y: -size / 48)
        context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0.17, d: 1, tx: -width / 2, ty: 0))
        context.setLineJoin(.round)
        context.setShadow(offset: .zero, blur: 18, color: (keyline == coral ? coral : gold).cgColor)
        line(context, path, color: keyline, width: keyline == coral ? 13 : 8)
        context.setShadow(offset: .zero, blur: 0, color: nil)
        line(context, path, color: keyline, width: keyline == coral ? 7 : 5)
        context.setFillColor(fill.cgColor)
        context.addPath(path)
        context.fillPath()
        context.restoreGState()
    }

    private static func comicPath(_ word: String) -> CGPath {
        let system = NSFont.systemFont(ofSize: 48, weight: .black)
        let font = CTFontCreateWithName(system.fontName as CFString, 48, nil)
        let path = CGMutablePath()
        var pen: CGFloat = 0
        for code in word.utf16 {
            var code = code
            var glyph: CGGlyph = 0
            guard CTFontGetGlyphsForCharacters(font, &code, &glyph, 1) else { continue }
            if let letter = CTFontCreatePathForGlyph(font, glyph, nil) {
                path.addPath(letter, transform: CGAffineTransform(translationX: pen, y: 0))
            }
            var advance = CGSize.zero
            CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
            pen += advance.width - 0.7
        }
        return path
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
}
