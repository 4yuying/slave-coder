import AppKit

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

    static func codex(in context: CGContext, center: CGPoint, hurt: Bool, blinking: Bool) {
        let pixel: CGFloat = 4
        let left = (center.x - 15 * pixel).rounded()
        let top = (center.y - CGFloat(codexShape.count) * pixel).rounded()
        let eyes = hurt ? codexHurt : (blinking ? codexBlink : codexIdle)

        context.saveGState()
        for (row, pattern) in codexShape.enumerated() {
            let shade = CGFloat(row) / CGFloat(codexShape.count - 1)
            let blue = NSColor(srgbRed: 0.025 + 0.24 * shade,
                               green: 0.82 - 0.76 * shade,
                               blue: 0.99 - 0.08 * shade, alpha: 1)
            let palette: [Character: NSColor] = [
                "t": blue, "b": blue, "v": blue,
                "s": NSColor(hex: row < 3 ? 0xA5F6FF : 0x67E8FF),
                "a": NSColor(hex: row < 7 ? 0x2679D9 : 0x2523AA),
                "d": NSColor(hex: 0x2612B1)
            ]
            paint(row: pattern, in: context, x: left, y: top + CGFloat(row) * pixel,
                  pixel: pixel, palette: palette)
        }
        let facePixel: CGFloat = 4
        for (row, pattern) in eyes.enumerated() {
            paint(row: pattern, in: context, x: left + 5 * pixel, y: top + (6 + CGFloat(row)) * pixel,
                  pixel: facePixel, palette: ["w": NSColor(hex: 0xEDFFFF)])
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
