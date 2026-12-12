import AVFoundation
import Foundation

enum MicrophoneState: Equatable {
    case off, requesting, listening, denied, unavailable

    var label: String {
        switch self {
        case .off: "Mic off"
        case .requesting: "Waiting for permission"
        case .listening: "Listening for claps"
        case .denied: "Microphone access is off"
        case .unavailable: "Microphone unavailable"
        }
    }
}

final class Microphone {
    var onState: (MicrophoneState) -> Void = { _ in }
    var onClap: () -> Void = {}
    var onLevel: (Double) -> Void = { _ in }
    private let sensitivity = Sensitivity()
    private var engine: AVAudioEngine?
    private var configurationObserver: NSObjectProtocol?
    private var generation = 0

    func setSensitivity(_ value: Double) {
        sensitivity.set(Float(value))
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
        let sensitivity = sensitivity
        input.installTap(onBus: 0, bufferSize: 256, format: nil) { [weak self] buffer, _ in
            guard let channel = buffer.floatChannelData?.pointee, buffer.frameLength > 0 else { return }
            let pcm = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
            let claps = analysis.detector.ingest(pcm, sensitivity: sensitivity.value)
            analysis.peak = max(analysis.peak, pcm.reduce(0) { max($0, abs($1)) })
            analysis.samples += pcm.count
            let level: Double? = analysis.samples >= analysis.meterInterval
                ? Double(analysis.peak) : nil
            if level != nil {
                analysis.samples = 0
                analysis.peak = 0
            }
            guard claps > 0 || level != nil else { return }
            DispatchQueue.main.async {
                guard let self, self.generation == request, self.engine != nil else { return }
                if let level { self.onLevel(level) }
                for _ in 0..<claps { self.onClap() }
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
    var detector: ClapDetector
    var samples = 0
    var peak: Float = 0
    let meterInterval: Int

    init(sampleRate: Double) {
        detector = ClapDetector(sampleRate: sampleRate)
        meterInterval = max(1, Int(sampleRate / 14))
    }
}

private final class Sensitivity: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Float = 0.62

    var value: Float {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func set(_ value: Float) {
        lock.lock()
        current = value
        lock.unlock()
    }
}
