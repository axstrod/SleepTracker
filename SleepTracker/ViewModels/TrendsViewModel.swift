import Foundation
import Observation
import SleepKit

@MainActor
@Observable
final class TrendsViewModel {
    var metric: TrendMetric = .totalSleep
    var range: TrendRange = .week

    private let engine = TrendEngine(calendar: .current)

    func points(_ records: [NightRecord]) -> [TrendPoint] {
        engine.series(metric, records: records, range: range, endingAt: .now)
    }

    /// Metrics that have at least one value, so the picker never offers an empty chart.
    func availableMetrics(_ records: [NightRecord]) -> [TrendMetric] {
        TrendMetric.allCases.filter { m in records.contains { m.value(for: $0, calendar: .current) != nil } }
    }

    func comparisons(_ records: [NightRecord]) -> [PeriodComparison] {
        var result: [PeriodComparison] = []
        if let last = engine.lastNightComparison(metric, records: records) { result.append(last) }
        result.append(engine.weekComparison(metric, records: records, today: .now))
        result.append(engine.monthComparison(metric, records: records, today: .now))
        result.append(engine.personalComparison(metric, records: records, today: .now))
        return result
    }

    /// Spread of the chosen clock time (minutes) over the selected range: the consistency measure.
    func variability(_ records: [NightRecord]) -> Double? {
        guard metric.isClockTime else { return nil }
        let calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now)) ?? .now
        let start = range.days.flatMap { calendar.date(byAdding: .day, value: -$0, to: end) } ?? .distantPast
        return engine.clockVariability(metric, records: records, in: DateInterval(start: start, end: end))
    }
}
