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

private func captureSounds(_ samples: [Float], at rate: Double, profile: SoundProfile? = nil) -> [SoundSignature] {
    let detector = SoundTriggerDetector(sampleRate: rate)
    var sounds: [SoundSignature] = []
    samples.withUnsafeBufferPointer { pointer in
        for start in stride(from: 0, to: pointer.count, by: 257) {
            let end = min(start + 257, pointer.count)
            let pcm = UnsafeBufferPointer(rebasing: pointer[start..<end])
            detector.ingest(pcm, sensitivity: 1, profile: profile) { sounds.append($0) }
        }
    }
    return sounds
}

require(ClapDetector.isTyping(keyDownAge: 0.02, keyUpAge: 1, inputLag: 0.01), "recent key press suppresses a false hit")
require(ClapDetector.isTyping(keyDownAge: 0.4, keyUpAge: 0.07, inputLag: 0.02), "recent key release suppresses a false hit")
require(!ClapDetector.isTyping(keyDownAge: 0.22, keyUpAge: 0.20, inputLag: 0.04), "a clap after typing can register")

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
    let keyboard = (0..<Int(rate * 1.3)).map { index -> Float in
        let time = Double(index) / rate
        guard time >= 0.15 else { return noise.next() * 0.001 }
        let stroke = (time - 0.15).truncatingRemainder(dividingBy: 0.088)
        // A short broadband click followed by ringing and a lower return thud.
        let click = Float(exp(-stroke / 0.0009)) * noise.next() * 0.65
        let ring = exp(-stroke / 0.0042) * (0.18 * sin(stroke * 2 * .pi * 2450)
                                               + 0.12 * sin(stroke * 2 * .pi * 710))
        let release = stroke - 0.027
        let thud = release >= 0 ? 0.08 * exp(-release / 0.004) * sin(release * 2 * .pi * 370) : 0
        return click + Float(ring + thud) + noise.next() * 0.001
    }
    require(detect(keyboard, at: rate, sensitivity: 1) == 0, "nearby typing at maximum sensitivity")

    var filtered: Float = 0
    let distantClap = (0..<Int(rate * 0.45)).map { index -> Float in
        let time = Double(index) / rate - 0.173
        filtered += (noise.next() - filtered) * 0.42
        let envelope = time >= 0 ? Float(exp(-time / 0.011)) : 0
        return filtered * envelope * 0.014 + noise.next() * 0.0008
    }
    require(detect(distantClap, at: rate, sensitivity: 1) == 1, "quiet, muffled distant clap")
    let quietBurst = Array(distantClap[Int(rate * 0.16)..<Int(rate * 0.245)])
    require(detect(Array(repeating: quietBurst, count: 5).flatMap { $0 }, at: rate, sensitivity: 1) == 5,
            "five quiet distant claps remain separate")
    require(detect(keyboard + distantClap + keyboard, at: rate, sensitivity: 1) == 1,
            "a distant clap still registers after nearby typing")
    let soft = singleClap.map { $0 * 0.20 }
    require(detect(soft, at: rate, sensitivity: 0) == 0, "lower sensitivity rejects a soft clap")
    require(detect(soft, at: rate, sensitivity: 1) == 1, "higher sensitivity accepts a soft clap")

    let warmup = [Float](repeating: 0, count: Int(rate * 0.30))
    let clapExamples = captureSounds(warmup + singleClap + soft + singleClap, at: rate)
    require(clapExamples.count == SoundProfile.exampleCount, "training captures three claps at \(rate) Hz")
    guard let clapProfile = SoundProfile(examples: clapExamples) else { fatalError("Cannot learn the example claps") }
    let customClaps = captureSounds(warmup + keyboard + soft + keyboard + soft, at: rate, profile: clapProfile)
    require(customClaps.filter { clapProfile.matches($0, sensitivity: 1) }.count == 2,
            "a learned clap accepts soft matches without responding to simulated keyboard noise")

    func whistle(frequency: Double, gain: Double, duration: Double = 0.12) -> [Float] {
        (0..<Int(rate * 0.45)).map { index in
            let time = Double(index) / rate - 0.10
            guard time > 0, time < duration else { return 0 }
            let envelope = min(1, time / 0.02, (duration - time) / 0.02)
            return Float(gain * envelope * sin(time * 2 * .pi * frequency))
        }
    }
    let tone = whistle(frequency: 1_420, gain: 0.12)
    let whistleExamples = captureSounds(warmup + tone + whistle(frequency: 1_460, gain: 0.09)
                                       + whistle(frequency: 1_410, gain: 0.08), at: rate)
    guard let whistleProfile = SoundProfile(examples: whistleExamples) else { fatalError("Cannot learn a short tone") }
    require(!SoundProfile.canAdd(clapExamples[0], to: whistleExamples[0..<1]),
            "training asks for another sample if the sound changes")
    let savedProfile = try JSONEncoder().encode(whistleProfile)
    let loadedProfile = try JSONDecoder().decode(SoundProfile.self, from: savedProfile)
    require(loadedProfile.isValid, "the learned profile survives a settings round trip")
    let audition = warmup + singleClap + keyboard + whistle(frequency: 2_700, gain: 0.12)
        + whistle(frequency: 1_450, gain: 0.025, duration: 0.10)
    let played = captureSounds(audition, at: rate, profile: loadedProfile)
    require(played.filter { loadedProfile.matches($0, sensitivity: 1) }.count == 1,
            "the custom trigger recognizes a quieter tone and rejects a different tone, claps and typing")
    let faint = captureSounds(warmup + whistle(frequency: 1_450, gain: 0.0045), at: rate, profile: loadedProfile)
    require(faint.filter { loadedProfile.matches($0, sensitivity: 1) }.count == 1,
            "maximum sensitivity still recognizes a very quiet learned sound")
}

var score = ArenaScore()
require(score.hit(at: 10), "first hit registers")
require(score.hits == 1 && score.reward == 128 && score.tokens == 128, "first hit earns 128")
require(!score.hit(at: 10.04), "duplicate hits inside cooldown are rejected")
for index in 1...7 {
    require(score.hit(at: 10 + Double(index) * 0.4), "each clap outside cooldown counts")
}
require(score.hits == 8 && score.combo == 5 && score.reward == 640 && score.tokens == 3_840,
        "consecutive hits build a combo capped at five")
require(score.hit(at: 15), "next hit after the combo expires")
require(score.combo == 1 && score.reward == 128, "expired combo starts at one")
require(score.tokensPerSecond(at: 15) == 128, "the rate includes only the last second of rewards")
require(score.tokensPerSecond(at: 16) == 0, "the rate returns to zero when idle")

var fastScore = ArenaScore()
for index in 0..<10 {
    require(fastScore.hit(at: Double(index) * 0.10), "ten rapid hits register")
}
require(fastScore.tokensPerSecond(at: 0.91) == 5_120, "rapid hits keep contributing to the rate")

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
    let animated = destination.pathExtension.lowercased() == "gif"
    if animated { view.pet = .claude }
    var impacts = [10.0]
    if animated {
        impacts = [9.36, 9.62, 9.88, 10.14]
        impacts += (1...12).map { 10.21 + Double($0) * 0.35 }
        impacts += (1...25).map { 14.41 + Double($0) * 0.16 }
    }
    let demoDate = Date()

    func frame(at time: TimeInterval) -> NSBitmapImageRep {
        view.previewTime = time
        view.swing = impacts.last { time >= $0 - ArenaScore.impactDelay }.map { $0 - ArenaScore.impactDelay }
        var previewScore = ArenaScore()
        for impact in impacts where impact <= time { previewScore.hit(at: impact, date: demoDate.addingTimeInterval(impact - 10)) }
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

    let rep = frame(at: 10.16)
    require((rep.colorAt(x: 1, y: 1)?.alphaComponent ?? 1) < 0.05, "transparent overlay edges")
    require((rep.colorAt(x: 90 * rep.pixelsWide / 464, y: 247 * rep.pixelsHigh / 270)?.alphaComponent ?? 0) > 0.6,
            "overlay ticker is visible")
    if animated {
        let frameCount = 250
        guard let gif = CGImageDestinationCreateWithURL(destination as CFURL, UTType.gif.identifier as CFString,
                                                        frameCount, nil) else { fatalError("Cannot start GIF") }
        CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for index in 0..<frameCount {
            let time = 9 + Double(index) / 25
            let delay = 0.04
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
print("Clap detection, custom sound training, whip timing, scoring and drag checks passed.")
