import Foundation

/// Detects short, broadband bursts above the recent room noise.
struct ClapDetector {
    static func isTyping(keyDownAge: TimeInterval, keyUpAge: TimeInterval, inputLag: TimeInterval) -> Bool {
        let age = min(keyDownAge, keyUpAge)
        return age >= 0 && age <= 0.085 + min(0.080, max(0, inputLag))
    }

    private struct Burst {
        var age = 0
        var loudest: Float
        var quietWindows = 0
        var broadbandWindows = 0
        var signalEnergy: Float = 0
        var strongestWindow: Float = 0
    }

    private let windowSize: Int
    private let lowCoefficient: Float
    private let midCoefficient: Float
    private let correlationLags: [Int]
    private var waveform: [Float]
    private var samples = 0
    private var sum: Float = 0
    private var midSum: Float = 0
    private var highSum: Float = 0
    private var peak: Float = 0
    private var lowPass: Float = 0
    private var midPass: Float = 0
    private var floor: Float = 0.0012
    private var lastLevel: Float = 0
    private var burst: Burst?
    private var cooldown = 0

    init(sampleRate: Double) {
        windowSize = max(1, Int((sampleRate * 0.005).rounded()))
        waveform = Array(repeating: 0, count: windowSize)
        let firstLag = max(1, Int(sampleRate * 0.00019))
        let lastLag = min(windowSize - 1, Int(sampleRate * 0.0014))
        correlationLags = firstLag <= lastLag ? Array(stride(from: firstLag, through: lastLag, by: 2)) : []
        lowCoefficient = Float(1 - exp(-2 * .pi * 450 / sampleRate))
        midCoefficient = Float(1 - exp(-2 * .pi * 2400 / sampleRate))
    }

    mutating func ingest(_ pcm: UnsafeBufferPointer<Float>, sensitivity: Float) -> Int {
        var claps = 0
        for sample in pcm {
            lowPass += (sample - lowPass) * lowCoefficient
            midPass += (sample - midPass) * midCoefficient
            let middle = midPass - lowPass
            let high = sample - midPass
            sum += sample * sample
            midSum += middle * middle
            highSum += high * high
            peak = max(peak, abs(sample))
            waveform[samples] = sample - lowPass
            samples += 1
            if samples == windowSize {
                let rms = sqrt(sum / Float(windowSize))
                let midShare = midSum / max(sum, 1e-12)
                let highShare = highSum / max(sum, 1e-12)
                // Reject low thuds, narrow rattles, and sparse digital or key clicks.
                let crest = peak / max(rms, 1e-8)
                let hasSpread = highShare > 0.10 && midShare > 0.027 && crest > 1.7 && crest < 7.5
                let broadband = hasSpread && rms > floor * 1.3 && !isRinging()
                if evaluate(rms: rms, broadband: broadband, sensitivity: sensitivity) {
                    claps += 1
                }
                sum = 0
                midSum = 0
                highSum = 0
                peak = 0
                samples = 0
            }
        }
        return claps
    }

    /// Key mechanisms and desk surfaces can ring for several milliseconds.
    /// A high normalized autocorrelation reveals that repeating waveform even as it decays.
    private func isRinging() -> Bool {
        for lag in correlationLags {
            var cross: Float = 0
            var before: Float = 0
            var after: Float = 0
            for index in lag..<windowSize {
                let a = waveform[index - lag]
                let b = waveform[index]
                cross += a * b
                before += a * a
                after += b * b
            }
            if cross * cross > 0.55 * before * after { return true }
        }
        return false
    }

    private mutating func evaluate(rms: Float, broadband: Bool, sensitivity: Float) -> Bool {
        defer { lastLevel = rms }
        let sensitivity = min(1, max(0, sensitivity))
        let threshold = max(0.047 - sensitivity * 0.046525, floor * (5.4 - sensitivity * 4.05))
        if cooldown > 0 {
            cooldown -= 1
            return false
        }

        if var candidate = burst {
            candidate.age += 1
            candidate.loudest = max(candidate.loudest, rms)
            accumulate(rms: rms, broadband: broadband, threshold: threshold, in: &candidate)
            let quiet = rms < max(threshold, candidate.loudest * 0.46)
            candidate.quietWindows = quiet ? candidate.quietWindows + 1 : 0
            if candidate.age >= 3 && candidate.quietWindows >= 2 {
                burst = nil
                // A clap spreads energy over multiple windows. A key click often puts
                // almost all its broadband energy in a single window, then rings.
                let minimumWindows = candidate.loudest < 0.009 && sensitivity >= 0.80 ? 2 : 3
                if candidate.broadbandWindows >= minimumWindows,
                   candidate.signalEnergy >= candidate.strongestWindow * 1.20 {
                    cooldown = 4
                    return true
                }
                return false
            }
            burst = candidate.age < 11 ? candidate : nil
            return false
        }

        if rms >= threshold && rms > lastLevel * 1.40 && broadband {
            var candidate = Burst(loudest: rms)
            accumulate(rms: rms, broadband: broadband, threshold: threshold, in: &candidate)
            burst = candidate
        } else {
            // Learn quiet background quickly enough to hear soft claps, without
            // letting individual transients raise the threshold for the next clap.
            floor += (min(rms, floor * 2.5) - floor) * (rms < floor ? 0.055 : 0.018)
            floor = max(0.00032, floor)
        }
        return false
    }

    private func accumulate(rms: Float, broadband: Bool, threshold: Float, in candidate: inout Burst) {
        guard broadband, rms > max(threshold * 0.68, candidate.loudest * 0.18) else { return }
        let energy = max(0, rms * rms - floor * floor)
        candidate.broadbandWindows += 1
        candidate.signalEnergy += energy
        candidate.strongestWindow = max(candidate.strongestWindow, energy)
    }
}
