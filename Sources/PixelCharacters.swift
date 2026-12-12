import AppKit

enum PetKind: String, CaseIterable, Identifiable {
    case codex = "Codex"
    case claude = "Claude"
    case antigravity = "Antigravity"

    var id: String { rawValue }
}

/// A plain sRGB triple that is cheap to blend per pixel.
struct RGB {
    var r: CGFloat, g: CGFloat, b: CGFloat

    init(_ hex: UInt32) {
        r = CGFloat((hex >> 16) & 255) / 255
        g = CGFloat((hex >> 8) & 255) / 255
        b = CGFloat(hex & 255) / 255
    }

    init(r: CGFloat, g: CGFloat, b: CGFloat) { self.r = r; self.g = g; self.b = b }

    func mix(_ other: RGB, _ t: CGFloat) -> RGB {
        let t = min(1, max(0, t))
        return RGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }

    func cg(_ alpha: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: alpha) }

    static let white = RGB(0xFFFFFF)

    /// Samples evenly spaced colour stops at `t` in 0...1.
    static func ramp(_ stops: [UInt32], _ t: CGFloat) -> RGB {
        let t = min(1, max(0, t)) * CGFloat(stops.count - 1)
        let index = min(stops.count - 2, Int(t))
        return RGB(stops[index]).mix(RGB(stops[index + 1]), t - CGFloat(index))
    }
}

/// A silhouette on an integer grid. Shading and outlines are derived from it,
/// so every mascot gets the same lit-from-the-top-left pixel-art treatment.
private struct Sprite {
    let cells: [[Bool]]
    let width: Int
    let height: Int

    init(_ art: [String]) {
        cells = art.map { $0.map { $0 == "#" } }
        height = art.count
        width = art.map(\.count).max() ?? 0
    }

    func filled(_ column: Int, _ row: Int) -> Bool {
        row >= 0 && row < height && column >= 0 && column < cells[row].count && cells[row][column]
    }
}

private struct Face {
    let column: Int
    let row: Int
    let art: [String]
}

enum PixelCharacters {
    // MARK: Mascot silhouettes

    /// Claude: the terracotta block with stubby arms and four little legs.
    private static let claudeBody = Sprite([
        "..##########################..",
        "..##########################..",
        "..##########################..",
        "..##########################..",
        "..##########################..",
        "##############################",
        "##############################",
        "##############################",
        "##############################",
        "..##########################..",
        "..##########################..",
        "..##########################..",
        "..##########################..",
        "....###..###......###..###....",
        "....###..###......###..###....",
        "....###..###......###..###....",
        "....###..###......###..###...."
    ])

    /// Codex: a soft jelly blob with a stepped dome on top, short drips
    /// underneath and a big white `> <` face. No dark outline, like the original pet.
    private static let codexBody = Sprite([
        "........##############........",
        ".....####################.....",
        "...########################...",
        "..##########################..",
        ".############################.",
        "##############################",
        "##############################",
        "##############################",
        "##############################",
        "##############################",
        "##############################",
        "##############################",
        "##############################",
        "##############################",
        "##############################",
        ".############################.",
        ".###.####.####.####.####.###..",
        "..##..###..###..####..###.##..",
        "..#....#...##....##....#......"
    ])

    /// Antigravity: a floating arch, like a rounded capital A.
    private static let antigravityBody = Sprite([
        "...........########...........",
        ".........############.........",
        ".......################.......",
        "......##################......",
        ".....####################.....",
        "....######################....",
        "....######################....",
        "...########################...",
        "...########################...",
        "..##########################..",
        "..##########......##########..",
        "..#########........#########..",
        ".#########..........#########.",
        ".########............########.",
        ".########............########.",
        "########..............########",
        "########..............########",
        "#######................#######"
    ])

    private struct Style {
        let sprite: Sprite
        let pixel: CGFloat
        let outline: RGB
        var outlined = true
        let glints: [(Int, Int)]
        let body: (Int, Int) -> RGB
    }

    private static func style(_ kind: PetKind) -> Style {
        switch kind {
        case .claude:
            let sprite = claudeBody
            return Style(sprite: sprite, pixel: 3, outline: RGB(0x4A1D10), glints: []) { _, row in
                RGB.ramp([0xEE9070, 0xD97757, 0xC2603F], CGFloat(row) / CGFloat(sprite.height - 1))
            }
        case .codex:
            let sprite = codexBody
            return Style(sprite: sprite, pixel: 3, outline: RGB(0x1C3CC8), outlined: false,
                         glints: [(9, 0), (10, 0), (6, 1), (4, 2), (2, 4), (1, 5), (1, 6)]) { _, row in
                RGB.ramp([0xE4FAFF, 0x9FE2FF, 0x4FB0FF, 0x2A78FF, 0x1E45F0, 0x2622D8, 0x2A10C0],
                         CGFloat(row) / CGFloat(sprite.height - 1))
            }
        case .antigravity:
            let sprite = antigravityBody
            return Style(sprite: sprite, pixel: 3, outline: RGB(0x161236),
                         glints: [(12, 1), (13, 1), (9, 2)]) { column, row in
                let across = CGFloat(column) / CGFloat(sprite.width - 1)
                let base = RGB.ramp([0x3F7BFF, 0x7A5CFF, 0xE0479E, 0xFF7A45, 0xFFC531], across)
                return base.mix(RGB(0x161236), CGFloat(row) / CGFloat(sprite.height) * 0.28)
            }
        }
    }

    private static func face(_ kind: PetKind, hurt: Bool, blinking: Bool, time: TimeInterval) -> [Face] {
        let right = ["..ww", ".ww.", "ww..", ".ww.", "..ww"]
        let left = ["ww..", ".ww.", "..ww", ".ww.", "ww.."]
        switch kind {
        case .claude:
            let kRight = right.map { $0.replacingOccurrences(of: "w", with: "k") }
            let kLeft = left.map { $0.replacingOccurrences(of: "w", with: "k") }
            if hurt { return [Face(column: 7, row: 2, art: kLeft), Face(column: 19, row: 2, art: kRight)] }
            let eye = blinking ? ["...", "...", "...", "kkk"] : ["kkk", "kkk", "kkk", "kkk"]
            return [Face(column: 8, row: 3, art: eye), Face(column: 19, row: 3, art: eye)]
        case .codex:
            let right = ["www....", ".www...", "..www..", "...wwww", "..www..", ".www...", "www...."]
            let left = right.map { String($0.reversed()) }
            if blinking && !hurt {
                let shut = [".......", ".......", ".......", "wwwwwww", ".......", ".......", "......."]
                return [Face(column: 6, row: 7, art: shut), Face(column: 17, row: 7, art: shut)]
            }
            // A hit squeezes the chevrons tighter together.
            let inset = hurt ? 1 : 0
            return [Face(column: 6 + inset, row: 7, art: right), Face(column: 17 - inset, row: 7, art: left)]
        case .antigravity:
            if hurt { return [Face(column: 8, row: 4, art: left), Face(column: 18, row: 4, art: right)] }
            let eye = blinking ? ["....", "....", "wwww", "...."] : [".ww.", "wwkk", "wwkk", ".ww."]
            return [Face(column: 9, row: 5, art: eye), Face(column: 17, row: 5, art: eye),
                    Face(column: 7, row: 9, art: ["cc"]), Face(column: 21, row: 9, art: ["cc"])]
        }
    }

    /// Draws a mascot standing on `center` (its bottom middle).
    /// `flash` whitens the body for the impact frame; `squash` flattens it on the hit.
    static func mascot(_ kind: PetKind, in context: CGContext, center: CGPoint, hurt: Bool, blinking: Bool,
                       time: TimeInterval, flash: CGFloat = 0, squash: CGFloat = 0, reducedMotion: Bool = false) {
        let style = style(kind)
        let sprite = style.sprite
        let pixel = style.pixel
        var bottom = center.y
        if kind == .antigravity {
            bottom -= 6 + (reducedMotion ? 0 : CGFloat(sin(time * 2.6)) * 2.5)
        } else if !reducedMotion && !hurt && Int(time * 3).isMultiple(of: 2) {
            bottom -= 1
        }
        let left = (center.x - CGFloat(sprite.width) * pixel / 2).rounded()
        let top = (bottom - CGFloat(sprite.height) * pixel).rounded()

        context.saveGState()
        context.translateBy(x: center.x, y: bottom)
        context.scaleBy(x: 1 + squash, y: 1 - squash)
        context.translateBy(x: -center.x, y: -bottom)

        func cell(_ column: Int, _ row: Int) -> CGRect {
            CGRect(x: left + CGFloat(column) * pixel, y: top + CGFloat(row) * pixel, width: pixel, height: pixel)
        }

        // Outline sits outside the silhouette so the mascot reads on any wallpaper.
        context.setFillColor(style.outline.cg(style.outlined ? 1 : 0))
        for row in -1...sprite.height where style.outlined {
            for column in -1...sprite.width where !sprite.filled(column, row) {
                let touches = sprite.filled(column - 1, row) || sprite.filled(column + 1, row)
                    || sprite.filled(column, row - 1) || sprite.filled(column, row + 1)
                if touches { context.fill(cell(column, row).insetBy(dx: -0.25, dy: -0.25)) }
            }
        }

        for row in 0..<sprite.height {
            for column in 0..<sprite.width where sprite.filled(column, row) {
                var color = style.body(column, row)
                if !sprite.filled(column, row - 1) { color = color.mix(.white, 0.38) }
                else if !sprite.filled(column, row - 2) { color = color.mix(.white, 0.14) }
                if !sprite.filled(column - 1, row) && row < sprite.height / 2 { color = color.mix(.white, 0.16) }
                if !sprite.filled(column, row + 1) { color = color.mix(style.outline, 0.34) }
                else if !sprite.filled(column + 1, row) { color = color.mix(style.outline, 0.22) }
                color = color.mix(.white, flash)
                context.setFillColor(color.cg())
                context.fill(cell(column, row).insetBy(dx: -0.25, dy: -0.25))
            }
        }

        context.setFillColor(RGB.white.cg(0.9 * (1 - flash)))
        for (column, row) in style.glints { context.fill(cell(column, row)) }

        let facePalette: [Character: CGColor] = [
            "k": RGB(0x1B0F0C).cg(),
            "w": RGB(0xF4FDFF).cg(),
            "c": RGB(0xFF8FB8).cg(0.75)
        ]
        let antigravityPupil = RGB(0x161236).cg()
        for part in face(kind, hurt: hurt, blinking: blinking, time: reducedMotion ? 0 : time) {
            for (row, pattern) in part.art.enumerated() {
                for (column, key) in pattern.enumerated() {
                    guard var color = facePalette[key] else { continue }
                    if kind == .antigravity && key == "k" { color = antigravityPupil }
                    context.setFillColor(color)
                    context.fill(cell(part.column + column, part.row + row))
                }
            }
        }

        if hurt {
            // A sweat drop pops off the top-right corner.
            let drop = ["..w.", ".wbw", "wbbb", ".bb."]
            let colors: [Character: CGColor] = ["w": RGB(0xE8FBFF).cg(), "b": RGB(0x5FC8FF).cg()]
            let origin = CGPoint(x: left + CGFloat(sprite.width) * pixel - 6, y: top - 14)
            for (row, pattern) in drop.enumerated() {
                for (column, key) in pattern.enumerated() {
                    guard let color = colors[key] else { continue }
                    context.setFillColor(color)
                    context.fill(CGRect(x: origin.x + CGFloat(column) * 3, y: origin.y + CGFloat(row) * 3,
                                        width: 3, height: 3))
                }
            }
        }
        context.restoreGState()
    }

    // MARK: Whip wrangler

    private static let wrangler = [
        "......KKKKKKK.......",
        ".....KHHHHHHHK......",
        ".....KHhhhhhhK......",
        ".....KbbbbbbbK......",
        "..KKKKhhhhhhhKKKK...",
        ".KHHHHHHHHHHHHHHHK..",
        "..KKKKKKKKKKKKKKK...",
        "....KsssssccccK.....",
        "...KKKssssscccK.....",
        "..KsseSsssSccK......",
        "..KsssssssSSSK......",
        "...KsmmsssSSK.......",
        "....KKssssKK........",
        "...KwwRrrrrrK.......",
        "..KlwwrrrrrRRK......",
        ".KslrrrrrrrRRK......",
        ".KsKlrryrrrRRK......",
        "..KKlrrrrrrRRK......",
        "...KyyyyYyyyyK......",
        "...KpppPppppPK......",
        "...KPppKKpppPK......",
        "...KppK..KppPK......",
        "..KoooK..KoooK......",
        ".KoOooK.KoOooK......",
        ".KKKKKK.KKKKKK......"
    ]

    private static let wranglerPalette: [Character: CGColor] = [
        "K": RGB(0x1A1224).cg(),
        "H": RGB(0xB8743E).cg(),
        "h": RGB(0x8A5230).cg(),
        "b": RGB(0xF03A3F).cg(),
        "s": RGB(0xF7C58F).cg(),
        "S": RGB(0xD9915C).cg(),
        "e": RGB(0x1A1224).cg(),
        "m": RGB(0xB5543F).cg(),
        "w": RGB(0xFCFFFF).cg(),
        "r": RGB(0xE8333A).cg(),
        "R": RGB(0xA31C2C).cg(),
        "l": RGB(0xFF7A66).cg(),
        "y": RGB(0xFFD34A).cg(),
        "Y": RGB(0xFFF4B8).cg(),
        "p": RGB(0x2E3A7A).cg(),
        "P": RGB(0x4A5BB2).cg(),
        "o": RGB(0x5A3322).cg(),
        "O": RGB(0x8C5A3A).cg()
    ]

    private static let wranglerPixel: CGFloat = 4

    /// Where the throwing shoulder sits for a wrangler standing on `center`.
    static func shoulder(center: CGPoint, lean: CGFloat) -> CGPoint {
        let pixel = wranglerPixel
        let left = (center.x - 9 * pixel).rounded()
        let top = (center.y - CGFloat(wrangler.count) * pixel).rounded()
        let local = CGPoint(x: left + 10.5 * pixel, y: top + 14 * pixel)
        let dx = local.x - center.x
        let dy = local.y - center.y
        return CGPoint(x: center.x + dx * cos(lean) - dy * sin(lean),
                       y: center.y + dx * sin(lean) + dy * cos(lean))
    }

    /// Draws the wrangler's body and throwing arm. Call `fist` after the whip handle.
    static func person(in context: CGContext, center: CGPoint, hand: CGPoint, lean: CGFloat) {
        let pixel = wranglerPixel
        let left = (center.x - 9 * pixel).rounded()
        let top = (center.y - CGFloat(wrangler.count) * pixel).rounded()
        context.saveGState()
        context.translateBy(x: center.x, y: center.y)
        context.rotate(by: lean)
        context.translateBy(x: -center.x, y: -center.y)
        for (row, pattern) in wrangler.enumerated() {
            for (column, key) in pattern.enumerated() {
                guard let color = wranglerPalette[key] else { continue }
                context.setFillColor(color)
                context.fill(CGRect(x: left + CGFloat(column) * pixel, y: top + CGFloat(row) * pixel,
                                    width: pixel, height: pixel).insetBy(dx: -0.2, dy: -0.2))
            }
        }
        context.restoreGState()

        let shoulder = shoulder(center: center, lean: lean)
        let reach = hypot(hand.x - shoulder.x, hand.y - shoulder.y)
        let bend = max(0, 26 - reach) * 0.45 + 4
        let mid = CGPoint(x: (shoulder.x + hand.x) / 2, y: (shoulder.y + hand.y) / 2)
        let normal = reach > 0.1
            ? CGPoint(x: -(hand.y - shoulder.y) / reach, y: (hand.x - shoulder.x) / reach) : .zero
        let elbow = CGPoint(x: mid.x - normal.x * bend, y: mid.y - normal.y * bend)
        let arm = CGMutablePath()
        arm.move(to: shoulder)
        arm.addLine(to: elbow)
        arm.addLine(to: hand)
        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for (width, hex) in [(9.0, 0x1A1224), (6.5, 0xE8333A)] as [(CGFloat, UInt32)] {
            context.setStrokeColor(RGB(hex).cg())
            context.setLineWidth(width)
            context.addPath(arm)
            context.strokePath()
        }
        let shine = CGMutablePath()
        shine.move(to: CGPoint(x: shoulder.x - 1, y: shoulder.y - 2))
        shine.addLine(to: CGPoint(x: elbow.x - 1, y: elbow.y - 2))
        context.setStrokeColor(RGB(0xFF7A66).cg())
        context.setLineWidth(2)
        context.addPath(shine)
        context.strokePath()
        context.restoreGState()
    }

    static func fist(in context: CGContext, at hand: CGPoint) {
        let box = CGRect(x: hand.x - 4.5, y: hand.y - 4.5, width: 9, height: 9).integral
        context.setFillColor(RGB(0x1A1224).cg())
        context.fill(box.insetBy(dx: -1, dy: -1))
        context.setFillColor(RGB(0xF7C58F).cg())
        context.fill(box)
        context.setFillColor(RGB(0xD9915C).cg())
        context.fill(CGRect(x: box.minX, y: box.maxY - 3, width: box.width, height: 3))
        context.fill(CGRect(x: box.midX - 0.5, y: box.minY + 2, width: 1, height: 4))
    }
}
