import Foundation

/// What the iPhone's microphone picked up during a night: loud moments, snoring and coughs.
/// Built from recorded epochs; nothing here comes from stored audio (none is kept).
public struct SoundReport: Sendable, Hashable {
    public struct Period: Sendable, Hashable, Identifiable {
        public let start: Date
        public let end: Date
        public var id: Date { start }
        public var duration: TimeInterval { end.timeIntervalSince(start) }
    }

    /// Recording span the report covers.
    public let window: DateInterval
    /// Median sound level of the night (dBFS), the "quiet" reference.
    public let quietLevel: Double?
    /// Moments at least 15 dB louder than the quiet level.
    public let loudEvents: [Date]
    /// Snoring periods: runs of epochs with ≥ 5 s of snoring, joined across gaps ≤ 2 min.
    public let snoringPeriods: [Period]
    public let snoringTime: TimeInterval
    public let coughs: Int
    /// False when sound recognition was not running (only loudness was measured), so snoring is unknown.
    public let snoringAnalysed: Bool
    /// Per-epoch level for charting: (time, dBFS).
    public let levels: [MotionEpoch]

    public static func make(epochs raw: [MotionEpoch]) -> SoundReport? {
        let epochs = raw.sorted { $0.start < $1.start }.filter { $0.soundLevel != nil }
        guard let first = epochs.first, let last = epochs.last else { return nil }
        let window = DateInterval(start: first.start, end: last.start.addingTimeInterval(MotionSleepEstimator.epochLength))
        let analysed = epochs.contains { $0.snoreSeconds != nil }

        var periods: [Period] = []
        let snoring = epochs.filter { ($0.snoreSeconds ?? 0) >= 5 }
        for epoch in snoring {
            let end = epoch.start.addingTimeInterval(MotionSleepEstimator.epochLength)
            if let lastPeriod = periods.last, epoch.start.timeIntervalSince(lastPeriod.end) <= 120 {
                periods[periods.count - 1] = Period(start: lastPeriod.start, end: end)
            } else {
                periods.append(Period(start: epoch.start, end: end))
            }
        }
        return SoundReport(
            window: window,
            quietLevel: Statistics.median(epochs.compactMap(\.soundLevel)),
            loudEvents: MotionSleepEstimator.soundEvents(epochs),
            snoringPeriods: periods,
            snoringTime: epochs.reduce(0) { $0 + ($1.snoreSeconds ?? 0) },
            coughs: epochs.reduce(0) { $0 + ($1.coughCount ?? 0) },
            snoringAnalysed: analysed,
            levels: epochs
        )
    }

    /// Share of the night's asleep time with snoring, when a sleep record overlaps.
    public func snoringShare(of night: SleepNight) -> Double? {
        guard snoringAnalysed, night.totalSleep > 0 else { return nil }
        let asleep = night.segments.filter { $0.stage.isAsleep }.map { DateInterval(start: $0.start, end: $0.end) }
        var overlap: TimeInterval = 0
        for p in snoringPeriods {
            let pi = DateInterval(start: p.start, end: p.end)
            for a in asleep { overlap += IntervalMath.overlap(pi, a) }
        }
        return min(1, overlap / night.totalSleep)
    }
}

/// Decides when a smart alarm should ring: inside the wake window, as soon as the phone senses movement
/// (a sign of lighter sleep or waking), and at the end of the window at the latest.
public struct SmartAlarmPolicy: Sendable, Hashable {
    public var windowEnd: Date
    public var windowLength: TimeInterval
    /// Recent epochs considered (2 = the last minute).
    public var lookbackEpochs: Int = 2

    public init(windowEnd: Date, windowLength: TimeInterval) {
        self.windowEnd = windowEnd
        self.windowLength = windowLength
    }

    public var windowStart: Date { windowEnd.addingTimeInterval(-windowLength) }

    public enum Decision: Equatable, Sendable {
        case wait
        case wakeOnMovement
        case wakeAtWindowEnd
    }

    /// - Parameter epochs: the session's epochs so far, oldest first.
    public func decide(now: Date, epochs: [MotionEpoch], estimator: MotionSleepEstimator = MotionSleepEstimator()) -> Decision {
        if now >= windowEnd { return .wakeAtWindowEnd }
        guard now >= windowStart, !epochs.isEmpty else { return .wait }
        let threshold = estimator.activityThreshold(epochs)
        let recent = epochs.suffix(lookbackEpochs).filter { $0.start >= windowStart.addingTimeInterval(-MotionSleepEstimator.epochLength) }
        return recent.contains { $0.isActive(threshold: threshold, peakThreshold: estimator.peakThreshold) } ? .wakeOnMovement : .wait
    }
}
