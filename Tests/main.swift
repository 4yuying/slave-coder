import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

private func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        FileHandle.standardError.write(Data(("FAIL: " + message + "\n").utf8))
        exit(1)
    }
}

private struct Noise {
    var seed: UInt64 = 7

    mutating func next() -> Float {
        seed = seed &* 2_862_933_555_777_941_757 &+ 3_037_000_493
        return Float((seed >> 40) & 0xFF_FFFF) / Float(0x80_0000) - 1
    }
}

private func detect(_ samples: [Float], at rate: Double, sensitivity: Float = 0.62) -> Int {
    var detector = ClapDetector(sampleRate: rate)
    let blocks = [97, 512, 175, 256]
    var start = 0
    var count = 0
    var block = 0
    samples.withUnsafeBufferPointer { pointer in
        while start < pointer.count {
            let size = min(blocks[block % blocks.count], pointer.count - start)
            let pcm = UnsafeBufferPointer(rebasing: pointer[start..<(start + size)])
            count += detector.ingest(pcm, sensitivity: sensitivity)
            start += size
            block += 1
        }
    }
    return count
}

for rate in [44_100.0, 48_000.0] {
    var noise = Noise()
    let singleClap = (0..<Int(rate * 0.65)).map { index -> Float in
        let time = Double(index) / rate - 0.23
        let burst = time >= 0 ? Float(exp(-time / 0.008)) * 0.62 : 0
        return noise.next() * (burst + 0.003)
    }
    require(detect(singleClap, at: rate) == 1, "a clap counts once at \(rate) Hz")
    require(detect(singleClap + singleClap, at: rate) == 2, "separate claps both count")
    let quick = Array(singleClap[Int(rate * 0.21)..<Int(rate * 0.295)])
    let fiveQuickClaps = Array(repeating: quick, count: 5).flatMap { $0 }
    require(detect(fiveQuickClaps, at: rate, sensitivity: 1) == 5,
            "five claps 85 ms apart each count")
    require(detect(Array(repeating: 0, count: Int(rate)), at: rate) == 0, "silence")

    let transient = (0..<Int(rate / 2)).map { index -> Float in
        index == Int(rate / 5) ? 1 : 0
    }
    require(detect(transient, at: rate) == 0, "a one-sample spike is not a clap")
    let fan = (0..<Int(rate)).map { _ in noise.next() * 0.04 }
    require(detect(fan, at: rate) == 0, "sustained background noise")
    let voice = (0..<Int(rate)).map { index -> Float in
        let t = Double(index) / rate
        let envelope = pow(max(0, sin(t * 2 * .pi * 3)), 3)
        return Float(envelope * (0.19 * sin(t * 2 * .pi * 145) + 0.06 * sin(t * 2 * .pi * 440)))
    }
    require(detect(voice, at: rate) == 0, "voiced sound without a percussive attack")
    let soft = singleClap.map { $0 * 0.20 }
    require(detect(soft, at: rate, sensitivity: 0) == 0, "lower sensitivity rejects a soft clap")
    require(detect(soft, at: rate, sensitivity: 1) == 1, "higher sensitivity accepts a soft clap")
}

var score = ArenaScore()
require(score.hit(at: 10), "first hit registers")
require(score.hits == 1 && score.reward == 128 && score.tokens == 128, "first hit earns 128")
require(!score.hit(at: 10.1), "duplicate hits inside cooldown are rejected")
for index in 1...7 {
    require(score.hit(at: 10 + Double(index) * 0.4), "each clap outside cooldown counts")
}
require(score.hits == 8 && score.combo == 5 && score.reward == 640 && score.tokens == 3_840,
        "consecutive hits build a combo capped at five")
require(score.hit(at: 15), "next hit after the combo expires")
require(score.combo == 1 && score.reward == 128, "expired combo starts at one")

let delay = ArenaScore.impactDelay
let ready = WhipPose.at(age: 0, contactDelay: delay, reducedMotion: false)
let windup = WhipPose.at(age: delay * 0.48, contactDelay: delay, reducedMotion: false)
let contact = WhipPose.at(age: delay, contactDelay: delay, reducedMotion: false)
let restored = WhipPose.at(age: 2, contactDelay: delay, reducedMotion: false)
require(windup.tip.y < ready.tip.y - 100, "the whip raises overhead before the hit")
require(contact.tip == WhipPose.contact.tip && contact.tip.x < contact.hand.x - 200,
        "the whip tip reaches Codex while the person stays on the right")
require(restored.tip == ready.tip && restored.hand == ready.hand, "the whip retracts to its ready position")
require(WhipPose.at(age: delay, contactDelay: delay, reducedMotion: true).tip == contact.tip,
        "Reduce Motion still shows the lash at contact")

_ = NSApplication.shared
let dragView = ArenaView()
let dragWindow = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 464, height: 270),
                          styleMask: [.borderless], backing: .buffered, defer: false)
dragWindow.contentView = dragView
let startingOrigin = dragWindow.frame.origin
var storedOrigin: CGPoint?
dragView.onDragEnded = { storedOrigin = $0 }
func dragEvent(_ kind: NSEvent.EventType, at point: CGPoint) -> NSEvent {
    NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: 0,
                       windowNumber: dragWindow.windowNumber, context: nil,
                       eventNumber: 1, clickCount: 1, pressure: 1)!
}
dragView.mouseDown(with: dragEvent(.leftMouseDown, at: CGPoint(x: 105, y: 68)))
dragView.mouseDragged(with: dragEvent(.leftMouseDragged, at: CGPoint(x: 160, y: 94)))
dragView.mouseUp(with: dragEvent(.leftMouseUp, at: CGPoint(x: 105, y: 68)))
let draggedOrigin = CGPoint(x: startingOrigin.x + 55, y: startingOrigin.y + 26)
require(dragWindow.frame.origin == draggedOrigin, "drag moves the whole overlay")
require(storedOrigin == draggedOrigin, "releasing the drag saves its new origin")

if CommandLine.arguments.count == 2 {
    let destination = URL(fileURLWithPath: CommandLine.arguments[1])
    let view = ArenaView()
    view.listening = true

    func frame(at time: TimeInterval) -> NSBitmapImageRep {
        view.previewTime = time
        view.swing = time >= 10 - ArenaScore.impactDelay ? 10 - ArenaScore.impactDelay : nil
        var previewScore = ArenaScore()
        if time >= 10 { previewScore.hit(at: 10, date: Date()) }
        view.score = previewScore
        let image = NSImage(size: ArenaView.stage)
        image.lockFocusFlipped(true)
        view.draw(view.bounds)
        image.unlockFocus()
        guard let rep = image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)) else {
            fatalError("Cannot render arena")
        }
        return rep
    }

    func composite(_ foreground: NSBitmapImageRep) -> NSBitmapImageRep {
        let backdrop = NSImage(size: ArenaView.stage)
        backdrop.lockFocusFlipped(true)
        NSColor(hex: 0x242F39).setFill()
        NSRect(origin: .zero, size: ArenaView.stage).fill()
        let layer = NSImage(size: ArenaView.stage)
        layer.addRepresentation(foreground)
        layer.draw(in: NSRect(origin: .zero, size: ArenaView.stage), from: .zero,
                   operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        backdrop.unlockFocus()
        guard let rep = backdrop.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)) else {
            fatalError("Cannot render preview backdrop")
        }
        return rep
    }

    let rep = frame(at: 10.074)
    require((rep.colorAt(x: 1, y: 1)?.alphaComponent ?? 1) < 0.05, "transparent overlay edges")
    require((rep.colorAt(x: 90 * rep.pixelsWide / 464, y: 247 * rep.pixelsHigh / 270)?.alphaComponent ?? 0) > 0.6,
            "overlay ticker is visible")
    if destination.pathExtension.lowercased() == "gif" {
        let frameCount = 74
        guard let gif = CGImageDestinationCreateWithURL(destination as CFURL, UTType.gif.identifier as CFString,
                                                        frameCount, nil) else { fatalError("Cannot start GIF") }
        CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for index in 0..<frameCount {
            let time = 9.70 + Double(index) / 25
            let delay = index == 0 ? 0.65 : (index == frameCount - 1 ? 0.7 : 0.04)
            guard let image = composite(frame(at: time)).cgImage else { fatalError("Cannot export GIF frame") }
            CGImageDestinationAddImage(gif, image, [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]
            ] as CFDictionary)
        }
        require(CGImageDestinationFinalize(gif), "write animated preview")
    } else {
        guard let png = composite(rep).representation(using: .png, properties: [:]) else {
            fatalError("Cannot export preview")
        }
        try png.write(to: destination)
    }
}
print("Clap detection, whip timing, scoring and drag checks passed.")
