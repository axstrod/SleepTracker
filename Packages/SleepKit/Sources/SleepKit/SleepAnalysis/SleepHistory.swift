import Foundation

/// One night with everything derived from it.
public struct NightRecord: Sendable, Hashable, Identifiable {
    public let night: SleepNight
    public let vitals: NightVitals
    public let score: SleepScore?
    public let adherence: ScheduleAdherence?
    public let goal: TimeInterval
    /// App-computed wrist-temperature baseline from earlier nights (°C), when at least 5 exist.
    public let wristTemperatureBaseline: Double?
    /// App-computed typical ranges from earlier nights, per metric.
    public let typicalRanges: [MetricKind: TypicalRange]

    public var id: NightID { night.id }
    public var metGoal: Bool { night.totalSleep >= goal }

    public var wristTemperatureDeviation: Double? {
        guard let value = vitals[.wristTemperature]?.average, let wristTemperatureBaseline else { return nil }
        return value - wristTemperatureBaseline
    }

    /// True when a metric is outside the personal typical range.
    public func isOutlier(_ kind: MetricKind) -> Bool {
        guard let range = typicalRanges[kind], let value = vitals[kind]?.average else { return false }
        return !range.contains(value)
    }
}

/// Builds the full history: nights → vitals → scores → schedule adherence → baselines.
public struct SleepHistoryBuilder: Sendable {
    public var analysis: SleepAnalysisEngine
    public var scoring: SleepScoreEngine

    public init(configuration: AnalysisConfiguration = AnalysisConfiguration(), scoring: ScoringParameters = ScoringParameters()) {
        self.analysis = SleepAnalysisEngine(configuration: configuration)
        self.scoring = SleepScoreEngine(parameters: scoring, calendar: configuration.calendar)
    }

    /// - Returns: records oldest first.
    public func build(sleepSamples: [SleepSample], metricSamples: [MetricSample], schedule: SleepSchedule) -> [NightRecord] {
        let calendar = analysis.configuration.calendar
        let nights = analysis.nights(from: sleepSamples)
        let metrics = metricSamples.sorted { $0.start < $1.start }

        var records: [NightRecord] = []
        records.reserveCapacity(nights.count)
        var previousValues: [MetricKind: [Double]] = [:]
        for (index, night) in nights.enumerated() {
            let vitals = VitalsAnalyzer.vitals(for: night, metrics: metrics)
            let earlier = Array(nights[max(0, index - 20)..<index])
            let score = scoring.score(night: night, previousNights: earlier, schedule: schedule)

            var ranges: [MetricKind: TypicalRange] = [:]
            for kind in MetricKind.allCases {
                if let range = VitalsAnalyzer.typicalRange(previous: previousValues[kind] ?? []) { ranges[kind] = range }
            }
            let baseline = VitalsAnalyzer.baseline(previous: previousValues[.wristTemperature] ?? [])

            records.append(NightRecord(
                night: night,
                vitals: vitals,
                score: score,
                adherence: ScheduleAdherence.evaluate(night: night, schedule: schedule, calendar: calendar),
                goal: schedule.sleepGoal,
                wristTemperatureBaseline: baseline,
                typicalRanges: ranges
            ))
            for (kind, summary) in vitals.summaries { previousValues[kind, default: []].append(summary.average) }
        }
        return records
    }
}
