import AppKit

enum PetKind: String, CaseIterable, Identifiable {
    case codex = "Codex"
    case claude = "Claude"
    case antigravity = "Antigravity"

    var id: String { rawValue }

    var colors: (top: UInt32, bottom: UInt32, highlight: UInt32, edge: UInt32, feet: UInt32) {
        switch self {
        case .codex: (0x06D1FC, 0x4114EB, 0xA5F6FF, 0x2679D9, 0x2612B1)
        case .claude: (0xFFB17E, 0xBA472B, 0xFFE0BF, 0xB05337, 0x813326)
        case .antigravity: (0x5667B0, 0x21234B, 0xC2AFFF, 0x4E4F98, 0x24203C)
        }
    }
}

/// Raster-style art drawn on an integer grid so it stays sharp over the desktop.
enum PixelCharacters {
    private static let codexShape = [
        "..........aaaattaaaa............",
        ".......aaattttttttttaaa.........",
        ".....aatsstttttttttssta.........",
        "....atsttttttttttttttttaa.......",
        "...atttttttttttttttttttttaa.....",
        "..atttttttttttttttttttttttta....",
        ".abbbbbbbbbbbbbbbbbbbbbbbbbba...",
        ".abbbbbbbbbbbbbbbbbbbbbbbbbba...",
        ".abbbbbbbbbbbbbbbbbbbbbbbbbba...",
        ".abbbbbbbbbbbbbbbbbbbbbbbbbba...",
        ".abbbbbbbbbbbbbbbbbbbbbbbbbba...",
        ".avvvvvvvvvvvvvvvvvvvvvvvvvva...",
        "..avvvvvvvvvvvvvvvvvvvvvvvva....",
        "...avvvvvvvvvvvvvvvvvvvvvva.....",
        "....ddddddddddddddddddddd.......",
        ".....ddd..ddd..ddd..ddd.........",
        ".....ddd..ddd..ddd..ddd.........",
        ".....ddd.......ddd.............."
    ]
    private static let codexIdle = [
        "..w.............w..",
        "...w...........w...",
        "....w.........w....",
        "...w...........w...",
        "..w.............w.."
    ]
    private static let codexHurt = [
        "ww...............ww",
        ".ww.............ww.",
        "..ww...........ww..",
        ".ww.............ww.",
        "ww...............ww"
    ]
    private static let codexBlink = [
        "...................",
        "...................",
        "...................",
        "wwww...........wwww",
        "..................."
    ]
    private static let character = [
        "......pppppppp.....",
        "......pbbbbbbp.....",
        "......pbbbbbbp.....",
        "......pbbbbbbp.....",
        "......prrrrryp.....",
        ".....pppppppppp....",
        ".....wwwwwwwww.....",
        ".....wwwwwwwww.....",
        ".....wwkwwwkww.....",
        ".....wwkwwwkww.....",
        ".....wwkwwwkww.....",
        ".....wwwwwwwww.....",
        "......wwwwwww......",
        ".....rrrrrrrrr.....",
        "....rrrrrrrrrrr....",
        "....rrrrrrrrrrr....",
        "....rrryyrrrrrr....",
        "....wrryyrrrrrw....",
        "....wrrrrrrrrrw....",
        ".....wrrrrrrrw.....",
        "......wwpwwp.......",
        "......pp.ppp.......",
        "......pp.ppp.......",
        ".....yyy.yyy......."
    ]

    private static let personPalette: [Character: NSColor] = [
        "k": NSColor(hex: 0x352238),
        "p": NSColor(hex: 0x3D4783),
        "b": NSColor(hex: 0x5864AD),
        "y": NSColor(hex: 0xFFD34A),
        "w": NSColor(hex: 0xFCFFFF),
        "s": NSColor(hex: 0xFFD1A2),
        "o": NSColor(hex: 0xFF9829),
        "r": NSColor(hex: 0xF03337)
    ]

    static func mascot(_ kind: PetKind, in context: CGContext, center: CGPoint, hurt: Bool, blinking: Bool) {
        let pixel: CGFloat = 4
        let left = (center.x - 15 * pixel).rounded()
        let top = (center.y - CGFloat(codexShape.count) * pixel).rounded()
        let eyes = hurt ? codexHurt : (blinking ? codexBlink : codexIdle)

        let colors = kind.colors
        context.saveGState()
        for (row, pattern) in codexShape.enumerated() {
            let shade = CGFloat(row) / CGFloat(codexShape.count - 1)
            func channel(_ shift: UInt32) -> CGFloat {
                let start = CGFloat((colors.top >> shift) & 255)
                let end = CGFloat((colors.bottom >> shift) & 255)
                return (start + (end - start) * shade) / 255
            }
            let body = NSColor(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: 1)
            let palette: [Character: NSColor] = [
                "t": body, "b": body, "v": body,
                "s": NSColor(hex: colors.highlight),
                "a": NSColor(hex: row < 7 ? colors.edge : colors.feet),
                "d": NSColor(hex: colors.feet)
            ]
            paint(row: pattern, in: context, x: left, y: top + CGFloat(row) * pixel,
                  pixel: pixel, palette: palette)
        }
        let facePixel: CGFloat = 4
        for (row, pattern) in eyes.enumerated() {
            paint(row: pattern, in: context, x: left + 5 * pixel, y: top + (6 + CGFloat(row)) * pixel,
                  pixel: facePixel, palette: ["w": NSColor(hex: 0xEDFFFF)])
        }
        let emblem: [String]
        switch kind {
        case .codex: emblem = []
        case .claude:
            emblem = ["..x..x..", "...xx...", ".xxxxxx.", "...xx...", "..x..x.."]
        case .antigravity:
            emblem = ["...bb...", "..b..g..", ".r....g.", ".rrrrgg.", "y......g"]
        }
        let emblemColors: [Character: NSColor] = [
            "x": NSColor(hex: 0xFFF0D3), "b": NSColor(hex: 0x91B8FF),
            "g": NSColor(hex: 0xA1F6CA), "r": NSColor(hex: 0xFFA4BF), "y": NSColor(hex: 0xFFED9D)
        ]
        for (row, pattern) in emblem.enumerated() {
            paint(row: pattern, in: context, x: left + 12 * pixel, y: top + 4 * pixel + CGFloat(row) * 3,
                  pixel: 3, palette: emblemColors)
        }
        context.restoreGState()
    }

    static func person(in context: CGContext, center: CGPoint, hand: CGPoint) {
        let pixel: CGFloat = 3
        let left = (center.x - 9 * pixel).rounded()
        let top = (center.y - CGFloat(character.count) * pixel).rounded()
        for (row, pattern) in character.enumerated() {
            paint(row: pattern, in: context, x: left, y: top + CGFloat(row) * pixel,
                  pixel: pixel, palette: personPalette)
        }

        let shoulder = CGPoint(x: center.x - 12, y: top + 47)
        let elbow = CGPoint(x: (shoulder.x + hand.x) / 2 + 1, y: (shoulder.y + hand.y) / 2 + 3)
        strokeArm(context, from: shoulder, through: elbow, to: hand)
        paint(row: "ww", in: context, x: hand.x - 3, y: hand.y - 3, pixel: pixel, palette: personPalette)
        paint(row: "ws", in: context, x: hand.x - 3, y: hand.y, pixel: pixel, palette: personPalette)
    }

    private static func strokeArm(_ context: CGContext, from shoulder: CGPoint, through elbow: CGPoint, to hand: CGPoint) {
        // Small square clusters give the moving sleeve the same hard edges as the sprite.
        for (from, to) in [(shoulder, elbow), (elbow, hand)] {
            let steps = max(1, Int(hypot(to.x - from.x, to.y - from.y) / 2))
            for index in 0...steps {
                let t = CGFloat(index) / CGFloat(steps)
                let x = (from.x + (to.x - from.x) * t).rounded()
                let y = (from.y + (to.y - from.y) * t).rounded()
                context.setFillColor(NSColor(hex: 0xF03337).cgColor)
                context.fill(CGRect(x: x - 3, y: y - 3, width: 7, height: 7))
                context.setFillColor(NSColor(hex: 0xFA4A42).cgColor)
                context.fill(CGRect(x: x - 2, y: y - 2, width: 4, height: 3))
            }
        }
    }

    private static func paint(row: String, in context: CGContext, x: CGFloat, y: CGFloat,
                              pixel: CGFloat, palette: [Character: NSColor]) {
        for (column, key) in row.enumerated() {
            guard let color = palette[key] else { continue }
            context.setFillColor(color.cgColor)
            context.fill(CGRect(x: x + CGFloat(column) * pixel, y: y, width: pixel, height: pixel))
        }
    }
}
