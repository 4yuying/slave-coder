import Foundation

/// Consumes mono PCM in 5 ms windows. Rejects sustained sounds by waiting for
/// the short burst to decay before reporting a clap.
struct ClapDetector {
    private struct Burst {
        var age = 0
        var loudest: Float
        var quietWindows = 0
        var sharpWindows = 1
    }

    private let windowSize: Int
    private var samples = 0
    private var sum: Float = 0
    private var detail: Float = 0
    private var peak: Float = 0
    private var previous: Float = 0
    private var floor: Float = 0.0018
    private var lastLevel: Float = 0
    private var burst: Burst?
    private var cooldown = 0

    init(sampleRate: Double) {
        windowSize = max(1, Int((sampleRate * 0.005).rounded()))
    }

    mutating func ingest(_ pcm: UnsafeBufferPointer<Float>, sensitivity: Float) -> Int {
        var claps = 0
        for sample in pcm {
            let derivative = sample - previous
            previous = sample
            sum += sample * sample
            detail += derivative * derivative
            peak = max(peak, abs(sample))
            samples += 1
            if samples == windowSize {
                let rms = sqrt(sum / Float(windowSize))
                let brightness = sqrt(detail / max(sum, 0.000000001))
                if evaluate(rms: rms, brightness: brightness, sensitivity: sensitivity) {
                    claps += 1
                }
                sum = 0
                detail = 0
                peak = 0
                samples = 0
            }
        }
        return claps
    }

    private mutating func evaluate(rms: Float, brightness: Float, sensitivity: Float) -> Bool {
        defer { lastLevel = rms }
        let sensitivity = min(1, max(0, sensitivity))
        let threshold = max(0.061 - sensitivity * 0.058, floor * (6.8 - sensitivity * 4.7))
        let isSharp = brightness > 0.47 && peak > rms * 2.05
        if cooldown > 0 {
            cooldown -= 1
            return false
        }
        if var candidate = burst {
            candidate.age += 1
            candidate.loudest = max(candidate.loudest, rms)
            if isSharp && rms > threshold * 0.75 { candidate.sharpWindows += 1 }
            candidate.quietWindows = rms < candidate.loudest * 0.48 ? candidate.quietWindows + 1 : 0
            if candidate.age >= 3 && candidate.quietWindows >= 2 && candidate.sharpWindows >= 2 {
                burst = nil
                cooldown = 5
                return true
            }
            burst = candidate.age < 10 ? candidate : nil
            return false
        }
        if rms > threshold && rms > lastLevel * 1.7 && isSharp {
            burst = Burst(loudest: rms)
        } else {
            // Let the floor rise gradually so a loud transient cannot train it out.
            floor += (min(rms, floor * 3) - floor) * 0.035
            floor = max(0.0008, floor)
        }
        return false
    }
}
