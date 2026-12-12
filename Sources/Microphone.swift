import AVFoundation
import CoreGraphics
import Foundation

enum MicrophoneState: Equatable {
    case off, requesting, listening, denied, unavailable

    var label: String {
        switch self {
        case .off: "Mic off"
        case .requesting: "Waiting for permission"
        case .listening: "Listening"
        case .denied: "Microphone access is off"
        case .unavailable: "Microphone unavailable"
        }
    }
}

enum SoundInputMode {
    case clap, custom(SoundProfile), training
}

final class Microphone {
    var onState: (MicrophoneState) -> Void = { _ in }
    var onTrigger: () -> Void = {}
    var onExample: (SoundSignature) -> Void = { _ in }
    var onLevel: (Double) -> Void = { _ in }
    private let configuration = InputConfiguration()
    private var engine: AVAudioEngine?
    private var configurationObserver: NSObjectProtocol?
    private var generation = 0

    func setSensitivity(_ value: Double) {
        configuration.setSensitivity(Float(min(1, max(0, value))))
    }

    func setMode(_ mode: SoundInputMode) {
        configuration.setMode(mode)
    }

    func start() {
        generation += 1
        let request = generation
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            openInput()
        case .notDetermined:
            onState(.requesting)
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] allowed in
                DispatchQueue.main.async {
                    guard let self, self.generation == request else { return }
                    if allowed { self.openInput() } else { self.onState(.denied) }
                }
            }
        default:
            onState(.denied)
        }
    }

    func stop() {
        generation += 1
        closeInput()
        onState(.off)
    }

    private func openInput() {
        closeInput()
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0,
              format.commonFormat == .pcmFormatFloat32, !format.isInterleaved else {
            onState(.unavailable)
            return
        }
        let request = generation
        let analysis = InputAnalysis(sampleRate: format.sampleRate)
        let configuration = configuration
        input.installTap(onBus: 0, bufferSize: 256, format: nil) { [weak self] buffer, _ in
            guard let channel = buffer.floatChannelData?.pointee, buffer.frameLength > 0 else { return }
            let pcm = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
            let inputSettings = configuration.snapshot
            analysis.prepare(for: inputSettings)
            var hits = 0
            var examples: [SoundSignature] = []
            switch inputSettings.mode {
            case .clap:
                hits = analysis.clapDetector.ingest(pcm, sensitivity: inputSettings.sensitivity)
                if hits > 0 {
                    // Read only the elapsed time since keyboard activity.
                    let down = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
                    let up = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyUp)
                    let inputLag = Double(buffer.frameLength) / buffer.format.sampleRate
                    if ClapDetector.isTyping(keyDownAge: down, keyUpAge: up, inputLag: inputLag) { hits = 0 }
                }
            case .custom(let profile):
                analysis.soundDetector.ingest(pcm, sensitivity: inputSettings.sensitivity, profile: profile) { sound in
                    if profile.matches(sound, sensitivity: inputSettings.sensitivity) { hits += 1 }
                }
            case .training:
                analysis.soundDetector.ingest(pcm, sensitivity: 1, profile: nil) { examples.append($0) }
            }
            analysis.peak = max(analysis.peak, pcm.reduce(0) { max($0, abs($1)) })
            analysis.samples += pcm.count
            let level: Double? = analysis.samples >= analysis.meterInterval
                ? Double(analysis.peak) : nil
            if level != nil {
                analysis.samples = 0
                analysis.peak = 0
            }
            guard hits > 0 || !examples.isEmpty || level != nil else { return }
            DispatchQueue.main.async { [hits, examples] in
                guard let self, self.generation == request, self.engine != nil else { return }
                if let level { self.onLevel(level) }
                guard configuration.snapshot.revision == inputSettings.revision else { return }
                for _ in 0..<hits { self.onTrigger() }
                for example in examples {
                    guard configuration.snapshot.revision == inputSettings.revision else { break }
                    self.onExample(example)
                }
            }
        }
        do {
            try engine.start()
            self.engine = engine
            configurationObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
            ) { [weak self, weak engine] _ in
                guard let self, self.engine === engine, self.generation == request else { return }
                self.generation += 1
                self.openInput()
            }
            onState(.listening)
        } catch {
            input.removeTap(onBus: 0)
            onState(.unavailable)
        }
    }

    private func closeInput() {
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
            self.configurationObserver = nil
        }
        if let engine {
            self.engine = nil
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        onLevel(0)
    }
}

private final class InputAnalysis {
    var clapDetector: ClapDetector
    let soundDetector: SoundTriggerDetector
    var samples = 0
    var peak: Float = 0
    let meterInterval: Int
    private let sampleRate: Double
    private var revision: Int?

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        clapDetector = ClapDetector(sampleRate: sampleRate)
        soundDetector = SoundTriggerDetector(sampleRate: sampleRate)
        meterInterval = max(1, Int(sampleRate / 14))
    }

    func prepare(for settings: InputSettings) {
        guard revision != settings.revision else { return }
        revision = settings.revision
        switch settings.mode {
        case .clap:
            clapDetector = ClapDetector(sampleRate: sampleRate)
        case .custom, .training:
            soundDetector.reset()
        }
    }
}

private struct InputSettings {
    var sensitivity: Float = 0.62
    var mode: SoundInputMode = .clap
    var revision = 0
}

private final class InputConfiguration: @unchecked Sendable {
    private let lock = NSLock()
    private var current = InputSettings()

    var snapshot: InputSettings {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func setSensitivity(_ value: Float) {
        lock.lock()
        current.sensitivity = value
        lock.unlock()
    }

    func setMode(_ mode: SoundInputMode) {
        lock.lock()
        current.mode = mode
        current.revision += 1
        lock.unlock()
    }
}
