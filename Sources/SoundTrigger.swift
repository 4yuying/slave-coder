import Accelerate
import Foundation

struct SoundSignature: Codable {
    let spectrum: [Float]
    let tone: Float
    let duration: Float
    let energyLength: Float
    let level: Float

    var isValid: Bool {
        spectrum.count == SoundSpectrum.bandCount && spectrum.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 }
            && tone.isFinite && tone >= 0 && tone <= 1
            && [duration, energyLength, level].allSatisfy { $0.isFinite && $0 > 0 }
    }

    func distance(to other: Self) -> Float {
        let spectrumDifference = zip(spectrum, other.spectrum).reduce(Float(0)) { total, bands in
            let difference = sqrt(bands.0) - sqrt(bands.1)
            return total + difference * difference / 2
        }
        let tonalDifference = min(1, abs(tone - other.tone) / 0.30)
        let durationDifference = min(1, abs(log(duration / other.duration)) / 1.7)
        let energyDifference = min(1, abs(log(energyLength / other.energyLength)) / 1.3)
        return sqrt(0.57 * spectrumDifference + 0.19 * tonalDifference * tonalDifference
                    + 0.10 * durationDifference * durationDifference + 0.14 * energyDifference * energyDifference)
    }
}

struct SoundProfile: Codable {
    static let exampleCount = 3
    private static let trainingDistance: Float = 0.44
    private let examples: [SoundSignature]

    init?(examples: [SoundSignature]) {
        guard examples.count == Self.exampleCount else { return nil }
        self.examples = examples
        guard isValid else { return nil }
    }

    var isValid: Bool {
        examples.count == Self.exampleCount && examples.allSatisfy(\.isValid)
            && examples.indices.allSatisfy { Self.canAdd(examples[$0], to: examples.prefix($0)) }
    }

    static func canAdd(_ example: SoundSignature, to examples: ArraySlice<SoundSignature>) -> Bool {
        example.isValid && examples.allSatisfy { $0.distance(to: example) <= trainingDistance }
    }

    var referenceLevel: Float {
        examples.lazy.map(\.level).min() ?? 0
    }

    func matches(_ sound: SoundSignature, sensitivity: Float) -> Bool {
        let variation = max(examples[0].distance(to: examples[1]), examples[0].distance(to: examples[2]),
                            examples[1].distance(to: examples[2]))
        let tolerance = 0.12 + 0.075 * sensitivity + min(0.055, variation * 0.20)
        return examples.contains { example in
            let quietAllowance = sound.level < example.level * 0.5 ? sensitivity * 0.025 : 0
            return example.distance(to: sound) <= tolerance + quietAllowance
        }
    }
}

/// Finds individual short sounds and describes their spectrum and envelope.
final class SoundTriggerDetector {
    private struct Burst {
        var frames = 0
        var quietFrames = 0
        var loudest: Float = 0
        var energy: Float = 0
        var tonalEnergy: Float = 0
        var spectrum = [Float](repeating: 0, count: SoundSpectrum.bandCount)
    }

    private let spectrum: SoundSpectrum
    private var waveform: [Float]
    private var samples = 0
    private var energy: Float = 0
    private var peak: Float = 0
    private var floor: Float = 0.0012
    private var previousLevel: Float = 0
    private var warmupFrames = 50
    private var cooldown = 0
    private var waitingForQuiet = false
    private var burst: Burst?

    init(sampleRate: Double) {
        let frameSize = max(2, Int((sampleRate * 0.005).rounded()))
        waveform = [Float](repeating: 0, count: frameSize)
        spectrum = SoundSpectrum(frameSize: frameSize, sampleRate: sampleRate)
    }

    func reset() {
        samples = 0
        energy = 0
        peak = 0
        floor = 0.0012
        previousLevel = 0
        warmupFrames = 50
        cooldown = 0
        waitingForQuiet = false
        burst = nil
    }

    func ingest(_ pcm: UnsafeBufferPointer<Float>, sensitivity: Float, profile: SoundProfile?,
                onSound: (SoundSignature) -> Void) {
        let referenceLevel = profile?.referenceLevel ?? 0
        for sample in pcm {
            waveform[samples] = sample
            samples += 1
            energy += sample * sample
            peak = max(peak, abs(sample))
            if samples == waveform.count {
                let rms = sqrt(energy / Float(samples))
                if let sound = evaluate(rms: rms, sensitivity: sensitivity, referenceLevel: referenceLevel) {
                    cooldown = profile == nil ? 24 : 3
                    onSound(sound)
                }
                samples = 0
                energy = 0
                peak = 0
            }
        }
    }

    private func evaluate(rms: Float, sensitivity: Float, referenceLevel: Float) -> SoundSignature? {
        defer { previousLevel = rms }
        if warmupFrames > 0 {
            warmupFrames -= 1
            updateFloor(rms, speed: 0.12)
            return nil
        }

        let quietBoost = referenceLevel > 0 ? sensitivity * sensitivity : 0
        let threshold = max(0.002 - 0.0014 * quietBoost, floor * (4.0 - 1.3 * sensitivity - 0.55 * quietBoost),
                            referenceLevel * (0.36 - 0.27 * sensitivity - 0.0675 * quietBoost))
        if cooldown > 0 {
            cooldown -= 1
            updateFloor(rms)
            return nil
        }
        if waitingForQuiet {
            waitingForQuiet = rms >= threshold
            updateFloor(rms)
            return nil
        }

        if var candidate = burst {
            burst = nil
            // Release after 15 ms of quiet, including for gradual fades and room echo.
            if rms < max(0.0006, floor * 1.9, candidate.loudest * 0.12) {
                candidate.quietFrames += 1
                if candidate.quietFrames == 3 {
                    let totalPower = candidate.spectrum.reduce(0, +)
                    guard totalPower > 0 else { return nil }
                    return SoundSignature(spectrum: candidate.spectrum.map { $0 / totalPower },
                                          tone: candidate.tonalEnergy / candidate.energy,
                                          duration: Float(candidate.frames),
                                          energyLength: candidate.energy / (candidate.loudest * candidate.loudest),
                                          level: candidate.loudest)
                }
            } else {
                // A clear onset can arrive while a much quieter noise is still being tracked.
                if rms > candidate.loudest * 4 { candidate = Burst() }
                candidate.frames += candidate.quietFrames
                candidate.quietFrames = 0
                addFrame(rms: rms, to: &candidate)
            }
            if candidate.frames >= 100 {
                waitingForQuiet = true
            } else {
                burst = candidate
            }
        } else if rms >= threshold, (previousLevel < threshold || rms > previousLevel * 1.4), peak < rms * 10 {
            var candidate = Burst()
            addFrame(rms: rms, to: &candidate)
            burst = candidate
        } else {
            updateFloor(rms)
        }
        return nil
    }

    private func addFrame(rms: Float, to candidate: inout Burst) {
        let power = rms * rms
        candidate.frames += 1
        candidate.loudest = max(rms, candidate.loudest)
        candidate.energy += power
        candidate.tonalEnergy += power * spectrum.measure(waveform, power: power, into: &candidate.spectrum)
    }

    private func updateFloor(_ rms: Float, speed: Float = 0.035) {
        floor = max(0.0003, floor + (min(rms, floor * 2.5) - floor) * speed)
    }
}

private final class SoundSpectrum {
    private static let bandEdges: [Double] = [260, 550, 1_100, 2_200, 4_400, 8_800]
    static let bandCount = bandEdges.count + 1

    private let size: Int
    private let logSize: vDSP_Length
    private let setup: FFTSetup
    private let window: [Float]
    private let bandsByBin: [Int]
    private var real: [Float]
    private var imaginary: [Float]
    private var powers = [Float](repeating: 0, count: bandCount)

    init(frameSize: Int, sampleRate: Double) {
        let logSize = Int(ceil(log2(Double(frameSize))))
        let size = 1 << logSize
        self.size = size
        self.logSize = vDSP_Length(logSize)
        setup = vDSP_create_fftsetup(vDSP_Length(logSize), FFTRadix(kFFTRadix2))!
        window = (0..<frameSize).map { index in
            Float(0.54 - 0.46 * cos(2 * .pi * Double(index) / Double(frameSize - 1)))
        }
        bandsByBin = (0..<(size / 2)).map { bin in
            let frequency = Double(bin) * sampleRate / Double(size)
            return Self.bandEdges.firstIndex { frequency < $0 } ?? Self.bandEdges.count
        }
        real = [Float](repeating: 0, count: size)
        imaginary = real
    }

    deinit { vDSP_destroy_fftsetup(setup) }

    func measure(_ waveform: [Float], power: Float, into bands: inout [Float]) -> Float {
        real.withUnsafeMutableBufferPointer { realBuffer in
            imaginary.withUnsafeMutableBufferPointer { imaginaryBuffer in
                for index in 0..<size {
                    realBuffer[index] = index < waveform.count ? waveform[index] * window[index] : 0
                    imaginaryBuffer[index] = 0
                }
                var split = DSPSplitComplex(realp: realBuffer.baseAddress!, imagp: imaginaryBuffer.baseAddress!)
                vDSP_fft_zip(setup, &split, 1, logSize, FFTDirection(FFT_FORWARD))
            }
        }

        for index in powers.indices { powers[index] = 0 }
        var total: Float = 0
        var strongest: Float = 0
        var previous: Float = 0
        var beforePrevious: Float = 0
        for bin in 1..<bandsByBin.count {
            let value = real[bin] * real[bin] + imaginary[bin] * imaginary[bin]
            powers[bandsByBin[bin]] += value
            total += value
            strongest = max(strongest, beforePrevious + previous + value)
            beforePrevious = previous
            previous = value
        }
        guard total > 0 else { return 0 }
        for index in powers.indices { bands[index] += (powers[index] / total) * power }
        return min(1, strongest / total)
    }
}
