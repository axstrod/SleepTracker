import AVFoundation
import Foundation
import SoundAnalysis

/// Recognises snoring and coughing with Apple's built-in on-device sound classifier.
/// Audio buffers are analysed in memory and discarded; nothing is recorded or sent.
final class SoundRecognizer: @unchecked Sendable {
    // All mutable state is touched only on `queue`.
    private let queue = DispatchQueue(label: "sound-recognition")
    private var analyzer: SNAudioStreamAnalyzer?
    private var observer: Observer?

    static let snoring = "snoring"
    static let cough = "cough"

    /// True when the built-in classifier on this iOS version knows "snoring".
    static var canDetectSnoring: Bool {
        guard let request = try? SNClassifySoundRequest(classifierIdentifier: .version1) else { return false }
        return request.knownClassifications.contains(snoring)
    }

    /// Starts analysing. Returns false when the classifier isn't available.
    func start(format: AVAudioFormat, accumulator: MotionAccumulator) -> Bool {
        guard let request = try? SNClassifySoundRequest(classifierIdentifier: .version1),
              request.knownClassifications.contains(Self.snoring) else { return false }
        request.overlapFactor = 0.5
        let hop = request.windowDuration.seconds * (1 - request.overlapFactor)
        let analyzer = SNAudioStreamAnalyzer(format: format)
        let observer = Observer(accumulator: accumulator, hopSeconds: hop.isFinite && hop > 0 ? hop : 0.5,
                                hasCough: request.knownClassifications.contains(Self.cough))
        do { try analyzer.add(request, withObserver: observer) } catch { return false }
        queue.sync {
            self.analyzer = analyzer
            self.observer = observer
        }
        accumulator.setRecognitionActive(true)
        return true
    }

    func feed(_ buffer: AVAudioPCMBuffer, at position: AVAudioFramePosition) {
        let box = BufferBox(buffer)
        queue.async { [self] in
            analyzer?.analyze(box.buffer, atAudioFramePosition: position)
        }
    }

    func stop(accumulator: MotionAccumulator) {
        queue.sync {
            analyzer?.completeAnalysis()
            analyzer = nil
            observer = nil
        }
        accumulator.setRecognitionActive(false)
    }

    private final class BufferBox: @unchecked Sendable {
        let buffer: AVAudioPCMBuffer
        init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
    }

    private final class Observer: NSObject, SNResultsObserving, @unchecked Sendable {
        let accumulator: MotionAccumulator
        let hopSeconds: Double
        let hasCough: Bool
        private var coughing = false
        static let confidence = 0.6

        init(accumulator: MotionAccumulator, hopSeconds: Double, hasCough: Bool) {
            self.accumulator = accumulator
            self.hopSeconds = hopSeconds
            self.hasCough = hasCough
        }

        func request(_ request: SNRequest, didProduce result: SNResult) {
            guard let result = result as? SNClassificationResult else { return }
            if let snore = result.classification(forIdentifier: SoundRecognizer.snoring), snore.confidence >= Self.confidence {
                accumulator.addSnoring(seconds: hopSeconds)
            }
            if hasCough {
                let isCough = (result.classification(forIdentifier: SoundRecognizer.cough)?.confidence ?? 0) >= Self.confidence
                if isCough && !coughing { accumulator.addCough() }
                coughing = isCough
            }
        }

        func request(_ request: SNRequest, didFailWithError error: Error) {}
        func requestDidComplete(_ request: SNRequest) {}
    }
}
