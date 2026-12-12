import AVFoundation
import Foundation

/// Measures room loudness from the microphone. Only a level in dBFS per audio buffer is computed, on
/// the device; no audio is recorded, stored or sent anywhere.
/// Keeping the audio session active is also what lets iOS keep the app running overnight in the background.
@MainActor
final class SoundLevelMonitor {
    private let engine = AVAudioEngine()
    private var interruptionObserver: NSObjectProtocol?

    static func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    static var hasPermission: Bool {
        AVAudioApplication.shared.recordPermission == .granted
    }

    func start(accumulator: MotionAccumulator) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [])
        try session.setActive(true)
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: format, block: Self.makeTap(accumulator))
        engine.prepare()
        try engine.start()

        // Resume after a phone call or another interruption.
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: .main
        ) { [weak self] note in
            let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            MainActor.assumeIsolated {
                if typeValue == AVAudioSession.InterruptionType.ended.rawValue {
                    try? AVAudioSession.sharedInstance().setActive(true)
                    try? self?.engine.start()
                }
            }
        }
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        interruptionObserver = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Built outside the main actor: the tap runs on an audio thread.
    nonisolated private static func makeTap(_ accumulator: MotionAccumulator) -> AVAudioNodeTapBlock {
        { buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            var sum: Float = 0
            for i in 0..<count { sum += channel[i] * channel[i] }
            let rms = sqrt(sum / Float(count))
            accumulator.addSound(level: 20 * log10(Double(max(rms, 1e-7))))
        }
    }
}
