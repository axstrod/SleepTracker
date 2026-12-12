import XCTest
@testable import SleepKit

final class ExtrasTests: XCTestCase {
    let cal = TestData.calendar()

    /// (day, hour, minute, hours asleep) in March 2026.
    private func records(_ nights: [(Int, Int, Int, Double)], month: Int = 3) -> [NightRecord] {
        let samples = nights.map { n in
            TestData.sample(TestData.date(2026, month, n.0, n.1, n.2, calendar: cal), minutes: n.3 * 60, .core)
        }
        return SleepHistoryBuilder(configuration: AnalysisConfiguration(calendar: cal)).build(sleepSamples: samples, metricSamples: [], schedule: .default)
    }

    // MARK: Sleep debt

    func testSleepDebtNetsShortfallAndSurplus() {
        let r = records([(1, 23, 0, 6), (2, 23, 0, 7), (3, 23, 0, 9)])
        let debt = SleepHealthMetrics(calendar: cal).sleepDebt(records: r, goal: 8 * 3600, today: TestData.date(2026, 3, 4, 9, calendar: cal))
        XCTAssertEqual(debt.nightsUsed, 3)
        XCTAssertEqual(debt.debt, 2 * 3600)   // −2 −1 +1
    }

    func testSleepDebtNeverNegative() {
        let r = records([(1, 22, 0, 10)])
        let debt = SleepHealthMetrics(calendar: cal).sleepDebt(records: r, goal: 8 * 3600, today: TestData.date(2026, 3, 2, 9, calendar: cal))
        XCTAssertEqual(debt.debt, 0)
    }

    // MARK: SRI

    func testPerfectlyRegularSleepScoresNear100() throws {
        // April avoids the March DST change, which genuinely shifts sleep by an hour of elapsed time.
        let r = records((1...10).map { ($0, 23, 0, 8) }, month: 4)
        let sri = try XCTUnwrap(SleepHealthMetrics(calendar: cal).sleepRegularityIndex(nights: r.map(\.night)))
        XCTAssertGreaterThan(sri.value, 99)
        XCTAssertGreaterThanOrEqual(sri.dayPairs, 5)
    }

    func testIrregularSleepScoresLower() throws {
        let r = records((1...10).map { $0 % 2 == 0 ? ($0, 21, 0, 7) : ($0 + 1, 1, 0, 7) })
        let sri = try XCTUnwrap(SleepHealthMetrics(calendar: cal).sleepRegularityIndex(nights: r.map(\.night)))
        XCTAssertLessThan(sri.value, 70)
    }

    func testSRINeedsEnoughDays() {
        let r = records([(1, 23, 0, 8), (2, 23, 0, 8)])
        XCTAssertNil(SleepHealthMetrics(calendar: cal).sleepRegularityIndex(nights: r.map(\.night)))
    }

    // MARK: Weekend shift

    func testWeekendShift() throws {
        // April 2026 (no DST change). Nights ending Mon–Fri vs Sat/Sun.
        var nights: [(Int, Int, Int, Double)] = []
        for d in 1...7 {
            let wakeWeekday = cal.component(.weekday, from: TestData.date(2026, 4, d + 1, 8, calendar: cal))
            let weekend = wakeWeekday == 1 || wakeWeekday == 7
            nights.append(weekend ? (d + 1, 1, 0, 8) : (d, 23, 0, 8))
        }
        let shift = try XCTUnwrap(SleepHealthMetrics(calendar: cal).weekendShift(records: records(nights, month: 4)))
        XCTAssertEqual(shift.shiftMinutes, 120, accuracy: 1)
        XCTAssertEqual(shift.weekendNights, 2)
    }

    // MARK: Habits

    func testHabitCorrelation() throws {
        let r = records((1...10).map { ($0, 23, 0, $0 <= 4 ? 6 : 8) })
        var tags: [NightID: Set<String>] = [:]
        for rec in r.prefix(4) { tags[rec.id] = ["alcohol"] }
        let result = HabitCorrelationEngine(calendar: cal).correlations(records: r, tagsByNight: tags, tags: HabitTag.builtIn)
        let sleep = try XCTUnwrap(result.first { $0.tag.id == "alcohol" && $0.metric == .totalSleep })
        XCTAssertEqual(sleep.difference, -2, accuracy: 0.001)
        XCTAssertEqual(sleep.nightsWith, 4)
        XCTAssertEqual(sleep.nightsWithout, 6)
        XCTAssertTrue(sleep.isSmallSample)
        XCTAssertNil(result.first { $0.tag.id == "caffeine" }, "Tags never logged produce nothing")
    }

    func testLateWorkoutTags() {
        let w = WorkoutRecord(id: "w", start: TestData.date(2026, 3, 3, 19, 30, calendar: cal), end: TestData.date(2026, 3, 3, 20, 15, calendar: cal), activity: "running", sourceName: "COROS")
        let t = w.tags(calendar: cal)
        XCTAssertEqual(t.tags, ["workout", "late-workout"])
        XCTAssertEqual(t.night.wakeDay, cal.startOfDay(for: TestData.date(2026, 3, 4, 8, calendar: cal)))
    }

    // MARK: Sound and smart alarm

    func testSoundReportMergesSnoringPeriods() throws {
        let start = TestData.date(2026, 3, 1, 23, calendar: cal)
        var epochs = (0..<20).map { i in MotionEpoch(start: start.addingTimeInterval(Double(i) * 30), meanActivity: 0, peakActivity: 0, sampleCount: 1, soundLevel: -60, soundPeak: -58, snoreSeconds: 0, coughCount: 0) }
        for i in [2, 3, 5, 15] { epochs[i].snoreSeconds = 20 }
        epochs[10].coughCount = 2
        let report = try XCTUnwrap(SoundReport.make(epochs: epochs))
        XCTAssertTrue(report.snoringAnalysed)
        XCTAssertEqual(report.snoringPeriods.count, 2, "Epochs 2–5 merge across a 30 s gap; 15 is separate")
        XCTAssertEqual(report.snoringTime, 80)
        XCTAssertEqual(report.coughs, 2)
    }

    func testSoundReportWithoutRecognition() throws {
        let start = TestData.date(2026, 3, 1, 23, calendar: cal)
        let epochs = [MotionEpoch(start: start, meanActivity: 0, peakActivity: 0, sampleCount: 1, soundLevel: -60, soundPeak: -50)]
        let report = try XCTUnwrap(SoundReport.make(epochs: epochs))
        XCTAssertFalse(report.snoringAnalysed)
        XCTAssertNil(SoundReport.make(epochs: [MotionEpoch(start: start, meanActivity: 0, peakActivity: 0, sampleCount: 1)]))
    }

    func testSmartAlarm() {
        let end = TestData.date(2026, 3, 2, 7, calendar: cal)
        let policy = SmartAlarmPolicy(windowEnd: end, windowLength: 30 * 60)
        func epochs(until t: Date, movingAtEnd: Bool) -> [MotionEpoch] {
            var out: [MotionEpoch] = []
            var s = TestData.date(2026, 3, 1, 23, calendar: cal)
            while s < t { out.append(MotionEpoch(start: s, meanActivity: 0.001, peakActivity: 0.002, sampleCount: 300)); s = s.addingTimeInterval(30) }
            if movingAtEnd { out[out.count - 1].meanActivity = 0.03 }
            return out
        }
        let before = TestData.date(2026, 3, 2, 6, 20, calendar: cal)
        XCTAssertEqual(policy.decide(now: before, epochs: epochs(until: before, movingAtEnd: true)), .wait, "Movement before the window is ignored")
        let inside = TestData.date(2026, 3, 2, 6, 40, calendar: cal)
        XCTAssertEqual(policy.decide(now: inside, epochs: epochs(until: inside, movingAtEnd: false)), .wait)
        XCTAssertEqual(policy.decide(now: inside, epochs: epochs(until: inside, movingAtEnd: true)), .wakeOnMovement)
        XCTAssertEqual(policy.decide(now: end, epochs: []), .wakeAtWindowEnd)
    }
}
