import AppKit

_ = NSApplication.shared
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let stage = ArenaView.stage
let columns = 6
let viewsPerSheet = 24
let rate = 30.0

for pet in PetKind.allCases {
    for (name, count) in [("idle", 24), ("hit", 72), ("reduced", 72)] {
        let view = ArenaView()
        view.pet = pet
        view.showsTicker = false
        view.reducedMotion = name == "reduced"

        for start in stride(from: 0, to: count, by: viewsPerSheet) {
            let rows = (min(viewsPerSheet, count - start) + columns - 1) / columns
            let size = CGSize(width: stage.width * CGFloat(columns), height: stage.height * CGFloat(rows))
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0
            )!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            let context = NSGraphicsContext.current!.cgContext
            for index in start..<min(count, start + viewsPerSheet) {
                let age = Double(index) / (name == "idle" ? 6 : rate)
                view.previewTime = 24 + age
                if name != "idle" {
                    view.swing = 24
                    if age >= ArenaScore.impactDelay, view.score.hits == 0 {
                        view.score.hit(at: 24 + ArenaScore.impactDelay)
                    }
                }
                let frame = NSImage(size: stage)
                frame.lockFocusFlipped(true)
                view.draw(view.bounds)
                frame.unlockFocus()
                let image = NSBitmapImageRep(data: frame.tiffRepresentation!)!.cgImage!
                let offset = index - start
                context.draw(image, in: CGRect(x: CGFloat(offset % columns) * stage.width,
                                               y: size.height - CGFloat(offset / columns + 1) * stage.height,
                                               width: stage.width, height: stage.height))
            }
            NSGraphicsContext.restoreGraphicsState()
            let filename = "\(pet.rawValue)-\(name)-\(start / viewsPerSheet).png"
            try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent(filename))
        }
    }
}
