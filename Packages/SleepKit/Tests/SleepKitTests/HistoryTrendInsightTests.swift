import XCTest
@testable import SleepKit

final class HistoryTrendInsightTests: XCTestCase {
    let cal = TestData.calendar()

    private func builder() -> SleepHistoryBuilder {
        SleepHistoryBuilder(configuration: AnalysisConfiguration(calendar: cal))
    }

    private func heartRate(_ start: Date, hours: Double, bpm: Double) -> [MetricSample] {
        stride(from: 0.0, to: hours * 60, by: 10).map { minute in
            let t = start.addingTimeInterval(minute * 60)
            return MetricSample(id: "hr\(t.timeIntervalSinceReferenceDate)", kind: .heartRate, start: t, end: t, value: bpm + (minute.truncatingRemainder(dividingBy: 20) == 0 ? 2 : -2), source: TestData.watch)
        }
    }

    func testVitalsOnlyUseSamplesDuringSleep() throws {
        let onset = TestData.date(2026, 3, 1, 23, calendar: cal)
        let sleep = [TestData.sample(onset, minutes: 420, .core)]
        let daytime = MetricSample(id: "day", kind: .heartRate, start: onset.addingTimeInterval(-5 * 3600), end: onset.addingTimeInterval(-5 * 3600), value: 120, source: TestData.watch)
        let records = builder().build(sleepSamples: sleep, metricSamples: heartRate(onset, hours: 7, bpm: 55) + [daytime], schedule: .default)
        let hr = try XCTUnwrap(records.first?.vitals[.heartRate])
        XCTAssertEqual(hr.average, 55, accuracy: 0.5)
        XCTAssertEqual(hr.minimum, 53)
        XCTAssertEqual(hr.maximum, 57)
        XCTAssertNil(records.first?.vitals[.oxygenSaturation], "Missing metrics stay missing")
    }

    func testDuplicateMetricSamplesAreCountedOnce() throws {
        let onset = TestData.date(2026, 3, 1, 23, calendar: cal)
        let sleep = [TestData.sample(onset, minutes: 420, .core)]
        let hr = heartRate(onset, hours: 7, bpm: 55)
        let copies = hr.map { MetricSample(id: "copy" + $0.id, kind: $0.kind, start: $0.start, end: $0.end, value: $0.value, source: $0.source) }
        let records = builder().build(sleepSamples: sleep, metricSamples: hr + copies, schedule: .default)
        XCTAssertEqual(records.first?.vitals[.heartRate]?.sampleCount, hr.count)
    }

    func testWristTemperatureBaselineNeedsFiveNights() {
        var sleep: [SleepSample] = []
        var temps: [MetricSample] = []
        for d in 1...7 {
            let onset = TestData.date(2026, 3, d, 23, calendar: cal)
            sleep.append(TestData.sample(onset, minutes: 420, .core))
            let value = d == 7 ? 35.6 : 35.0
            temps.append(MetricSample(id: "t\(d)", kind: .wristTemperature, start: onset, end: onset.addingTimeInterval(420 * 60), value: value, source: TestData.watch))
        }
        let records = builder().build(sleepSamples: sleep, metricSamples: temps, schedule: .default)
        XCTAssertNil(records[4].wristTemperatureBaseline)
        XCTAssertEqual(records[5].wristTemperatureBaseline, 35.0)
        XCTAssertEqual(try XCTUnwrap(records[6].wristTemperatureDeviation), 0.6, accuracy: 0.0001)
    }

    func testTrendSeriesAndWeeklyBuckets() {
        var sleep: [SleepSample] = []
        for d in 1...28 { sleep.append(TestData.sample(TestData.date(2026, 2, d, 23, calendar: cal), minutes: Double(360 + d), .asleepUnspecified, TestData.coros)) }
        let records = builder().build(sleepSamples: sleep, metricSamples: [], schedule: .default)
        let trends = TrendEngine(calendar: cal)
        let end = TestData.date(2026, 3, 1, 9, calendar: cal)
        XCTAssertEqual(trends.series(.totalSleep, records: records, range: .week, endingAt: end).count, 7)
        let six = trends.series(.totalSleep, records: records, range: .sixMonths, endingAt: end)
        XCTAssertLessThanOrEqual(six.count, 5)
        XCTAssertEqual(six.reduce(0) { $0 + $1.count }, 28)
        XCTAssertTrue(trends.series(.rem, records: records, range: .month, endingAt: end).isEmpty, "Unstaged nights give no REM points")
    }

    func testComparisons() throws {
        var sleep: [SleepSample] = []
        for d in 1...14 {
            let hours = d <= 7 ? 6.0 : 7.0
            sleep.append(TestData.sample(TestData.date(2026, 3, d, 23, calendar: cal), minutes: hours * 60, .core))
        }
        let records = builder().build(sleepSamples: sleep, metricSamples: [], schedule: .default)
        let trends = TrendEngine(calendar: cal)
        let today = TestData.date(2026, 3, 15, 9, calendar: cal)
        let week = trends.weekComparison(.totalSleep, records: records, today: today)
        XCTAssertEqual(week.currentCount, 7)
        XCTAssertEqual(week.previousCount, 7)
        XCTAssertEqual(try XCTUnwrap(week.delta), 1, accuracy: 0.0001)
        let last = try XCTUnwrap(trends.lastNightComparison(.totalSleep, records: records))
        XCTAssertEqual(last.delta, 0)
    }

    func testBelowGoalInsight() {
        var sleep: [SleepSample] = []
        for d in 1...7 { sleep.append(TestData.sample(TestData.date(2026, 3, d, 23, calendar: cal), minutes: 360, .core)) }
        let records = builder().build(sleepSamples: sleep, metricSamples: [], schedule: .default)
        let insights = InsightEngine(calendar: cal).insights(records: records, schedule: .default, today: TestData.date(2026, 3, 8, 9, calendar: cal))
        let goal = insights.first { $0.id == "below-goal" }
        XCTAssertNotNil(goal)
        XCTAssertEqual(goal?.basis, .measured)
    }

    func testNoInsightsWithoutEnoughData() {
        let sleep = [TestData.sample(TestData.date(2026, 3, 1, 23, calendar: cal), minutes: 300, .core)]
        let records = builder().build(sleepSamples: sleep, metricSamples: [], schedule: .default)
        XCTAssertTrue(InsightEngine(calendar: cal).insights(records: records, schedule: .default, today: TestData.date(2026, 3, 2, 9, calendar: cal)).isEmpty)
    }

    func testEstimatedInsightsAreLabelled() {
        var sleep: [SleepSample] = []
        for d in 1...7 { sleep.append(TestData.sample(TestData.date(2026, 3, d, 23, calendar: cal), minutes: 360, .asleepUnspecified, .iPhoneEstimate)) }
        let records = builder().build(sleepSamples: sleep, metricSamples: [], schedule: .default)
        let insights = InsightEngine(calendar: cal).insights(records: records, schedule: .default, today: TestData.date(2026, 3, 8, 9, calendar: cal))
        XCTAssertFalse(insights.isEmpty)
        XCTAssertTrue(insights.allSatisfy { $0.basis == .estimated })
    }

    func testScheduleAdherence() throws {
        let schedule = SleepSchedule(days: (1...7).map { DaySchedule(weekday: $0, bedtimeMinutes: 23 * 60, wakeMinutes: 7 * 60) })
        let sleep = [TestData.sample(TestData.date(2026, 3, 1, 23, 20, calendar: cal), minutes: 8 * 60, .core)]
        let records = builder().build(sleepSamples: sleep, metricSamples: [], schedule: schedule)
        let a = try XCTUnwrap(records.first?.adherence)
        XCTAssertEqual(a.bedtimeDeviation, 20 * 60)
        XCTAssertEqual(a.wakeDeviation, 20 * 60)
        XCTAssertTrue(a.onSchedule)
        XCTAssertEqual(a.plannedBedtime, TestData.date(2026, 3, 1, 23, calendar: cal))
    }

    func testDaySchedule() {
        let d = DaySchedule(weekday: 2, bedtimeMinutes: 23 * 60, wakeMinutes: 7 * 60)
        XCTAssertTrue(d.bedtimeIsPreviousDay)
        XCTAssertEqual(d.scheduledDuration, 8 * 3600)
        XCTAssertEqual(d.bedtimeWeekday, 1)
        XCTAssertEqual(DaySchedule(weekday: 1).bedtimeWeekday, 7)
        let late = DaySchedule(weekday: 3, bedtimeMinutes: 60, wakeMinutes: 9 * 60)
        XCTAssertFalse(late.bedtimeIsPreviousDay)
        XCTAssertEqual(late.scheduledDuration, 8 * 3600)
        XCTAssertEqual(late.bedtimeWeekday, 3)
    }
}
