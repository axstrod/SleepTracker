import Foundation

/// Values that can be charted over time.
public enum TrendMetric: String, Sendable, CaseIterable, Identifiable, Hashable {
    case totalSleep, score, bedtime, wakeTime, awakenings, awakeTime, rem, core, deep
    case heartRate, respiratoryRate, wristTemperature, oxygenSaturation, heartRateVariability

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .totalSleep: "Time Asleep"
        case .score: "Sleep Score"
        case .bedtime: "Sleep Onset"
        case .wakeTime: "Wake-up Time"
        case .awakenings: "Awakenings"
        case .awakeTime: "Time Awake"
        case .rem: "REM"
        case .core: "Core"
        case .deep: "Deep"
        case .heartRate: "Sleeping Heart Rate"
        case .respiratoryRate: "Respiratory Rate"
        case .wristTemperature: "Wrist Temperature (vs baseline)"
        case .oxygenSaturation: "Blood Oxygen"
        case .heartRateVariability: "Heart Rate Variability"
        }
    }

    /// Lower values are better for these metrics when phrasing comparisons.
    public var lowerIsBetter: Bool { [.awakenings, .awakeTime].contains(self) }

    public var isClockTime: Bool { self == .bedtime || self == .wakeTime }

    public var unitSymbol: String {
        switch self {
        case .totalSleep, .awakeTime, .rem, .core, .deep: "hr"
        case .score: "pts"
        case .bedtime, .wakeTime: ""
        case .awakenings: ""
        case .heartRate: "BPM"
        case .respiratoryRate: "br/min"
        case .wristTemperature: "°C"
        case .oxygenSaturation: "%"
        case .heartRateVariability: "ms"
        }
    }

    /// The value for one night. Durations are in hours; clock times are minutes after noon
    /// (bedtime) or after midnight (wake); stage metrics are nil when the night has no stages.
    public func value(for record: NightRecord, calendar: Calendar) -> Double? {
        let night = record.night
        switch self {
        case .totalSleep: return night.totalSleep / 3600
        case .score: return record.score.map { Double($0.total) }
        case .bedtime: return CircularTime.minutesSinceNoon(CircularTime.minutesOfDay(night.sleepOnset, calendar: calendar))
        case .wakeTime: return CircularTime.minutesOfDay(night.finalWake, calendar: calendar)
        case .awakenings: return Double(night.awakenings)
        case .awakeTime: return night.awakeDuringSleep / 3600
        case .rem: return night.hasStageData ? night.duration(of: .rem) / 3600 : nil
        case .core: return night.hasStageData ? night.duration(of: .core) / 3600 : nil
        case .deep: return night.hasStageData ? night.duration(of: .deep) / 3600 : nil
        case .heartRate: return record.vitals[.heartRate]?.average
        case .respiratoryRate: return record.vitals[.respiratoryRate]?.average
        case .wristTemperature: return record.wristTemperatureDeviation
        case .oxygenSaturation: return record.vitals[.oxygenSaturation]?.average
        case .heartRateVariability: return record.vitals[.heartRateVariability]?.average
        }
    }
}

public enum TrendRange: String, Sendable, CaseIterable, Identifiable {
    case week = "W", month = "M", sixMonths = "6M", year = "Y", all = "All"

    public var id: String { rawValue }

    public var days: Int? {
        switch self {
        case .week: 7
        case .month: 30
        case .sixMonths: 182
        case .year: 365
        case .all: nil
        }
    }

    /// Long ranges are averaged per week (6M) or per month (Y, All), like the Health app.
    public var bucket: Calendar.Component? {
        switch self {
        case .week, .month: nil
        case .sixMonths: .weekOfYear
        case .year, .all: .month
        }
    }
}

public struct TrendPoint: Sendable, Hashable, Identifiable {
    public let date: Date
    public let value: Double
    /// Number of nights averaged into this point.
    public let count: Int
    public var id: Date { date }
}

public struct PeriodComparison: Sendable, Hashable {
    public let metric: TrendMetric
    public let currentLabel: String
    public let previousLabel: String
    public let current: Double?
    public let previous: Double?
    public let currentCount: Int
    public let previousCount: Int

    public var delta: Double? {
        guard let current, let previous else { return nil }
        if metric.isClockTime { return CircularTime.signedDifference(current, previous) }
        return current - previous
    }
}

public struct TrendEngine: Sendable {
    public var calendar: Calendar

    public init(calendar: Calendar = .current) { self.calendar = calendar }

    /// Points for a chart, ending at `end` (the newest wake day shown).
    public func series(_ metric: TrendMetric, records: [NightRecord], range: TrendRange, endingAt end: Date) -> [TrendPoint] {
        let lastDay = calendar.startOfDay(for: end)
        let filtered = records.filter { record in
            guard record.id.wakeDay <= lastDay else { return false }
            guard let days = range.days, let first = calendar.date(byAdding: .day, value: -(days - 1), to: lastDay) else { return true }
            return record.id.wakeDay >= first
        }
        let daily: [(Date, Double)] = filtered.compactMap { r in metric.value(for: r, calendar: calendar).map { (r.id.wakeDay, $0) } }
        guard let component = range.bucket else {
            return daily.map { TrendPoint(date: $0.0, value: $0.1, count: 1) }
        }
        let grouped = Dictionary(grouping: daily) { calendar.dateInterval(of: component, for: $0.0)?.start ?? $0.0 }
        return grouped.map { key, values in
            TrendPoint(date: key, value: aggregate(metric, values.map(\.1)) ?? 0, count: values.count)
        }.sorted { $0.date < $1.date }
    }

    /// Average of a metric over the nights whose wake day lies in `interval` (end exclusive).
    public func average(_ metric: TrendMetric, records: [NightRecord], in interval: DateInterval) -> (value: Double?, count: Int) {
        let values = records
            .filter { $0.id.wakeDay >= interval.start && $0.id.wakeDay < interval.end }
            .compactMap { metric.value(for: $0, calendar: calendar) }
        return (aggregate(metric, values), values.count)
    }

    /// Circular mean for clock times, arithmetic mean otherwise.
    func aggregate(_ metric: TrendMetric, _ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        if metric.isClockTime {
            guard let mean = CircularTime.mean(values) else { return nil }
            return mean
        }
        return Statistics.mean(values)
    }

    /// Standard deviation of sleep onset or wake time (minutes) over the interval: the consistency measure.
    public func clockVariability(_ metric: TrendMetric, records: [NightRecord], in interval: DateInterval) -> Double? {
        precondition(metric.isClockTime)
        let values = records
            .filter { $0.id.wakeDay >= interval.start && $0.id.wakeDay < interval.end }
            .compactMap { metric.value(for: $0, calendar: calendar) }
        return CircularTime.standardDeviation(values)
    }

    // MARK: Standard comparisons

    /// Last night vs the night before.
    public func lastNightComparison(_ metric: TrendMetric, records: [NightRecord]) -> PeriodComparison? {
        guard let last = records.last else { return nil }
        let previous = records.dropLast().last
        return PeriodComparison(
            metric: metric,
            currentLabel: "Last night", previousLabel: "Night before",
            current: metric.value(for: last, calendar: calendar),
            previous: previous.flatMap { metric.value(for: $0, calendar: calendar) },
            currentCount: 1, previousCount: previous == nil ? 0 : 1
        )
    }

    /// The 7 days ending today vs the 7 days before.
    public func weekComparison(_ metric: TrendMetric, records: [NightRecord], today: Date) -> PeriodComparison {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)) ?? today
        let mid = calendar.date(byAdding: .day, value: -7, to: end) ?? end
        let start = calendar.date(byAdding: .day, value: -14, to: end) ?? end
        return comparison(metric, records, DateInterval(start: mid, end: end), DateInterval(start: start, end: mid), "Last 7 days", "Previous 7 days")
    }

    /// This calendar month so far vs the whole previous calendar month.
    public func monthComparison(_ metric: TrendMetric, records: [NightRecord], today: Date) -> PeriodComparison {
        let thisMonth = calendar.dateInterval(of: .month, for: today) ?? DateInterval(start: today, duration: 1)
        let previousStart = calendar.date(byAdding: .month, value: -1, to: thisMonth.start) ?? thisMonth.start
        return comparison(metric, records, thisMonth, DateInterval(start: previousStart, end: thisMonth.start), "This month", "Last month")
    }

    /// Recent (last 7 days) vs personal average (the 90 days before them).
    public func personalComparison(_ metric: TrendMetric, records: [NightRecord], today: Date) -> PeriodComparison {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)) ?? today
        let mid = calendar.date(byAdding: .day, value: -7, to: end) ?? end
        let start = calendar.date(byAdding: .day, value: -97, to: end) ?? end
        return comparison(metric, records, DateInterval(start: mid, end: end), DateInterval(start: start, end: mid), "Recent 7-day average", "Your 90-day average")
    }

    private func comparison(_ metric: TrendMetric, _ records: [NightRecord], _ current: DateInterval, _ previous: DateInterval, _ cl: String, _ pl: String) -> PeriodComparison {
        let c = average(metric, records: records, in: current)
        let p = average(metric, records: records, in: previous)
        return PeriodComparison(metric: metric, currentLabel: cl, previousLabel: pl, current: c.value, previous: p.value, currentCount: c.count, previousCount: p.count)
    }
}
