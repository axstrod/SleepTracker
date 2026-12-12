import Foundation
import SleepKit

/// Collects motion and sound readings from sensor callback threads and turns them into 30-second epochs.
/// All state is protected by a lock, so it is safe to call from any thread.
final class MotionAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var motionSum = 0.0
    private var motionPeak = 0.0
    private var motionCount = 0
    private var soundSum = 0.0
    private var soundCount = 0
    private var soundPeak = -Double.infinity
    private var snoreSeconds = 0.0
    private var coughs = 0
    private var recognitionActive = false

    func addMotion(magnitude: Double) {
        lock.lock(); defer { lock.unlock() }
        motionSum += magnitude
        motionPeak = max(motionPeak, magnitude)
        motionCount += 1
    }

    func addSound(level: Double) {
        guard level.isFinite else { return }
        lock.lock(); defer { lock.unlock() }
        soundSum += level
        soundCount += 1
        soundPeak = max(soundPeak, level)
    }

    /// Marks that sound recognition is running, so epochs report snoring/cough counts (including zero).
    func setRecognitionActive(_ active: Bool) {
        lock.lock(); defer { lock.unlock() }
        recognitionActive = active
    }

    func addSnoring(seconds: Double) {
        lock.lock(); defer { lock.unlock() }
        snoreSeconds += seconds
    }

    func addCough() {
        lock.lock(); defer { lock.unlock() }
        coughs += 1
    }

    /// Returns the epoch that started at `start` and resets the counters.
    func flush(epochStart start: Date) -> MotionEpoch {
        lock.lock(); defer { lock.unlock() }
        let epoch = MotionEpoch(
            start: start,
            meanActivity: motionCount > 0 ? motionSum / Double(motionCount) : 0,
            peakActivity: motionPeak,
            sampleCount: motionCount,
            soundLevel: soundCount > 0 ? soundSum / Double(soundCount) : nil,
            soundPeak: soundCount > 0 ? soundPeak : nil,
            snoreSeconds: recognitionActive ? min(snoreSeconds, MotionSleepEstimator.epochLength) : nil,
            coughCount: recognitionActive ? coughs : nil
        )
        motionSum = 0; motionPeak = 0; motionCount = 0
        soundSum = 0; soundCount = 0; soundPeak = -.infinity
        snoreSeconds = 0; coughs = 0
        return epoch
    }
}
