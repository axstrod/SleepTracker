import Foundation

/// Movement (and optional sound) summary for one 30-second epoch recorded by the iPhone.
public struct MotionEpoch: Codable, Sendable, Hashable {
    public var start: Date
    /// Mean magnitude of user acceleration (gravity removed), in g.
    public var meanActivity: Double
    /// Largest single user-acceleration magnitude in the epoch, in g.
    public var peakActivity: Double
    /// Number of motion readings in the epoch. 0 means the app was not running.
    public var sampleCount: Int
    /// Average sound level in dBFS, when microphone monitoring was on.
    public var soundLevel: Double?
    /// Peak sound level in the epoch, in dBFS, when microphone monitoring was on.
    public var soundPeak: Double?

    /// Seconds of the epoch classified as snoring by on-device sound recognition (nil when not analysed).
    public var snoreSeconds: Double?
    /// Coughs detected in the epoch (nil when not analysed).
    public var coughCount: Int?

    public init(start: Date, meanActivity: Double, peakActivity: Double, sampleCount: Int, soundLevel: Double? = nil, soundPeak: Double? = nil, snoreSeconds: Double? = nil, coughCount: Int? = nil) {
        self.start = start
        self.meanActivity = meanActivity
        self.peakActivity = peakActivity
        self.sampleCount = sampleCount
        self.soundLevel = soundLevel
        self.soundPeak = soundPeak
        self.snoreSeconds = snoreSeconds
        self.coughCount = coughCount
    }

    /// True when this epoch shows movement above `threshold` (see `MotionSleepEstimator.activityThreshold`).
    public func isActive(threshold: Double, peakThreshold: Double = 0.05) -> Bool {
        sampleCount > 0 && (meanActivity > threshold || peakActivity > peakThreshold)
    }
}

/// Estimates asleep/awake periods from a phone lying on the mattress.
///
/// This is an actigraphy-style heuristic. It cannot detect REM, Core or Deep sleep and has not been
/// validated against polysomnography, so every output is labelled as an estimate.
/// Steps (docs/CALCULATIONS.md):
/// 1. An epoch is "active" when its mean movement exceeds max(0.003 g, 3 × the night's 25th percentile)
///    or its peak exceeds 0.05 g. Epochs with no readings are treated as active (unknown).
/// 2. An epoch is scored asleep when at most 1 epoch in the surrounding ±4 epochs (±2 min) is active.
/// 3. Sleep onset is the start of the first asleep run of ≥ 20 epochs (10 min); final wake is the end of
///    the last asleep run of ≥ 10 epochs (5 min).
/// 4. Between onset and final wake, asleep runs shorter than 3 epochs become awake and awake runs shorter
///    than 2 epochs become asleep.
public struct MotionSleepEstimator: Sendable {
    public static let epochLength: TimeInterval = 30

    public var minimumThreshold = 0.003
    public var percentileMultiplier = 3.0
    public var peakThreshold = 0.05
    public var windowRadius = 4
    public var onsetRunEpochs = 20
    public var finalRunEpochs = 10

    public init() {}

    public func activityThreshold(_ epochs: [MotionEpoch]) -> Double {
        let values = epochs.filter { $0.sampleCount > 0 }.map(\.meanActivity)
        let p25 = Statistics.percentile(values, 0.25) ?? 0
        return max(minimumThreshold, p25 * percentileMultiplier)
    }

    /// Per-epoch asleep (true) / awake (false) after steps 1–4.
    public func classify(_ epochs: [MotionEpoch]) -> [Bool] {
        guard !epochs.isEmpty else { return [] }
        let threshold = activityThreshold(epochs)
        let active = epochs.map { $0.sampleCount == 0 || $0.meanActivity > threshold || $0.peakActivity > peakThreshold }

        var asleep = active.indices.map { i -> Bool in
            let lo = max(0, i - windowRadius), hi = min(active.count - 1, i + windowRadius)
            return active[lo...hi].filter { $0 }.count <= 1
        }

        let runs = Self.runs(asleep)
        guard let onsetRun = runs.first(where: { $0.value && $0.length >= onsetRunEpochs }),
              let finalRun = runs.last(where: { $0.value && $0.length >= finalRunEpochs && $0.start >= onsetRun.start })
        else { return Array(repeating: false, count: epochs.count) }
        let onset = onsetRun.start
        let finalEnd = finalRun.start + finalRun.length

        for i in asleep.indices where i < onset || i >= finalEnd { asleep[i] = false }
        for run in Self.runs(asleep) where run.start >= onset && run.start + run.length <= finalEnd {
            if run.value && run.length < 3 {
                for i in run.start..<(run.start + run.length) { asleep[i] = false }
            }
        }
        for run in Self.runs(asleep) where run.start > onset && run.start + run.length < finalEnd {
            if !run.value && run.length < 2 {
                for i in run.start..<(run.start + run.length) { asleep[i] = true }
            }
        }
        return asleep
    }

    /// Converts a recorded session into sleep records: one in-bed record for the whole session and
    /// asleep/awake records for the estimate. Returns no asleep records when no sleep was detected.
    public func estimateSamples(sessionID: String, start: Date, end: Date, epochs: [MotionEpoch]) -> [SleepSample] {
        let source = SourceInfo.iPhoneEstimate
        var samples = [SleepSample(id: "\(sessionID)|inbed", start: start, end: end, stage: .inBed, source: source)]
        let sorted = epochs.sorted { $0.start < $1.start }
        let flags = classify(sorted)
        guard flags.contains(true) else { return samples }
        for run in Self.runs(flags) {
            let runStart = sorted[run.start].start
            let lastIndex = run.start + run.length - 1
            let runEnd = min(end, sorted[lastIndex].start.addingTimeInterval(Self.epochLength))
            guard runEnd > runStart else { continue }
            samples.append(SleepSample(
                id: "\(sessionID)|\(run.start)",
                start: runStart, end: runEnd,
                stage: run.value ? .asleepUnspecified : .awake,
                source: source
            ))
        }
        return samples
    }

    /// Counts loud moments: epochs whose peak is at least 15 dB above the night's median level.
    public static func soundEvents(_ epochs: [MotionEpoch]) -> [Date] {
        let levels = epochs.compactMap(\.soundLevel)
        guard let quiet = Statistics.median(levels) else { return [] }
        return epochs.filter { ($0.soundPeak ?? -.infinity) >= quiet + 15 }.map(\.start)
    }

    struct Run { let value: Bool; let start: Int; let length: Int }

    static func runs(_ flags: [Bool]) -> [Run] {
        var result: [Run] = []
        var i = 0
        while i < flags.count {
            var j = i
            while j < flags.count && flags[j] == flags[i] { j += 1 }
            result.append(Run(value: flags[i], start: i, length: j - i))
            i = j
        }
        return result
    }
}
