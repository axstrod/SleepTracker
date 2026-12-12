import XCTest
@testable import SleepKit

final class SleepScoreEngineTests: XCTestCase {
    let cal = TestData.calendar()
    var analysis: SleepAnalysisEngine { SleepAnalysisEngine(configuration: AnalysisConfiguration(calendar: cal)) }
    var scoring: SleepScoreEngine { SleepScoreEngine(calendar: cal) }
    let noSchedule = SleepSchedule(days: (1...7).map { DaySchedule(weekday: $0, isEnabled: false) }, sleepGoal: 8 * 3600)

    private func nights(onsets: [(Int, Int, Int)], hours: Double = 8) -> [SleepNight] {
        // (day, hour, minute) in March 2026
        let samples = onsets.flatMap { d, h, m in
            [TestData.sample(TestData.date(2026, 3, d, h, m, calendar: cal), minutes: hours * 60, .core)]
        }
        return analysis.nights(from: samples)
    }

    func testBands() {
        XCTAssertEqual(ScoreBand(score: 0), .veryLow)
        XCTAssertEqual(ScoreBand(score: 40), .veryLow)
        XCTAssertEqual(ScoreBand(score: 41), .low)
        XCTAssertEqual(ScoreBand(score: 61), .ok)
        XCTAssertEqual(ScoreBand(score: 81), .high)
        XCTAssertEqual(ScoreBand(score: 95), .high)
        XCTAssertEqual(ScoreBand(score: 96), .veryHigh)
        XCTAssertEqual(ScoreBand(score: 100), .veryHigh)
    }

    func testDurationPointsScaleWithGoal() {
        XCTAssertEqual(scoring.durationComponent(totalSleep: 8 * 3600, goal: 8 * 3600).points, 50)
        XCTAssertEqual(scoring.durationComponent(totalSleep: 9 * 3600, goal: 8 * 3600).points, 50)
        XCTAssertEqual(scoring.durationComponent(totalSleep: 6 * 3600, goal: 8 * 3600).points, 37.5)
        XCTAssertEqual(scoring.durationComponent(totalSleep: 0, goal: 8 * 3600).points, 0)
    }

    func testPerfectNightScores100() throws {
        let all = nights(onsets: (1...14).map { ($0, 23, 0) })
        let score = try XCTUnwrap(scoring.score(night: all.last!, previousNights: Array(all.dropLast()), schedule: noSchedule))
        XCTAssertEqual(score.total, 100)
        XCTAssertFalse(score.isProvisional)
        XCTAssertEqual(score.band, .veryHigh)
    }

    func testConsistencyAcrossMidnight() throws {
        // Usual onset around midnight (23:50 / 00:10 alternate); tonight 00:00 → full points.
        var onsets: [(Int, Int, Int)] = []
        for d in 1...13 { onsets.append(d % 2 == 0 ? (d, 23, 50) : (d + 1, 0, 10)) }
        var all = nights(onsets: onsets)
        let tonight = nights(onsets: [(16, 0, 0)])
        all.append(contentsOf: tonight)
        let c = scoring.consistencyComponent(night: tonight[0], previous: all, schedule: noSchedule)
        XCTAssertTrue(c.isAvailable)
        XCTAssertEqual(c.points, 30, accuracy: 0.001)
    }

    func testConsistencyLinearAndZero() throws {
        let history = nights(onsets: (1...5).map { ($0, 23, 0) })
        let late = nights(onsets: [(7, 0, 7)])[0]       // 67.5 min late?  23:00 → 00:07 = 67 min
        let c = scoring.consistencyComponent(night: late, previous: history, schedule: noSchedule)
        // 30 × (1 − (67 − 15) / 105)
        XCTAssertEqual(c.points, 30 * (1 - 52.0 / 105), accuracy: 0.01)
        let veryLate = nights(onsets: [(8, 2, 0)])[0]
        XCTAssertEqual(scoring.consistencyComponent(night: veryLate, previous: history, schedule: noSchedule).points, 0)
    }

    func testHistoryOlderThanTwoWeeksIsIgnored() {
        let old = nights(onsets: (1...5).map { ($0, 21, 0) })
        let tonight = nights(onsets: [(28, 23, 0)])[0]
        let c = scoring.consistencyComponent(night: tonight, previous: old, schedule: noSchedule)
        XCTAssertFalse(c.isAvailable)
    }

    func testProvisionalScoreWithoutHistoryOrSchedule() throws {
        let only = nights(onsets: [(1, 23, 0)])[0]
        let score = try XCTUnwrap(scoring.score(night: only, previousNights: [], schedule: noSchedule))
        XCTAssertTrue(score.isProvisional)
        XCTAssertFalse(score.consistency.isAvailable)
        XCTAssertEqual(score.total, 100, "50 + 20 out of 70 scaled to 100")
    }

    func testScheduleIsUsedWhenHistoryIsShort() throws {
        let schedule = SleepSchedule(days: (1...7).map { DaySchedule(weekday: $0, bedtimeMinutes: 22 * 60, wakeMinutes: 6 * 60) })
        let only = nights(onsets: [(1, 23, 0)])[0]   // 60 min after the planned 22:00
        let c = scoring.consistencyComponent(night: only, previous: [], schedule: schedule)
        XCTAssertTrue(c.isAvailable)
        XCTAssertEqual(c.points, 30 * (1 - 45.0 / 105), accuracy: 0.01)
    }

    func testInterruptions() throws {
        let onset = TestData.date(2026, 3, 1, 23, calendar: cal)
        let samples = TestData.sequence(onset, [(.core, 60), (.awake, 10), (.core, 60), (.awake, 10), (.deep, 60), (.awake, 10), (.rem, 60)])
        let night = try XCTUnwrap(analysis.nights(from: samples).first)
        let c = scoring.interruptionComponent(night: night)
        // 3 awakenings → −3; 30 min awake → (30 − 5) / 5 = −5
        XCTAssertEqual(c.points, 12, accuracy: 0.001)
    }

    func testInterruptionPenaltiesAreCapped() throws {
        let onset = TestData.date(2026, 3, 1, 23, calendar: cal)
        var parts: [(SleepStage, Double)] = []
        for _ in 0..<20 { parts += [(.core, 15), (.awake, 10)] }
        parts.append((.core, 15))
        let night = try XCTUnwrap(analysis.nights(from: TestData.sequence(onset, parts)).first)
        XCTAssertEqual(scoring.interruptionComponent(night: night).points, 0)
    }

    func testEstimatedNightIsFlagged() throws {
        let s = TestData.sample(TestData.date(2026, 3, 1, 23, calendar: cal), minutes: 420, .asleepUnspecified, .iPhoneEstimate)
        let night = try XCTUnwrap(analysis.nights(from: [s]).first)
        XCTAssertTrue(try XCTUnwrap(scoring.score(night: night, previousNights: [], schedule: noSchedule)).isEstimated)
    }

    func testCircularMeanAndDeviation() throws {
        XCTAssertEqual(try XCTUnwrap(CircularTime.mean([1430, 10])), 0, accuracy: 0.01)
        XCTAssertEqual(CircularTime.signedDifference(10, 1430), 20, accuracy: 0.001)
        XCTAssertEqual(CircularTime.signedDifference(1430, 10), -20, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(CircularTime.standardDeviation([600, 600, 600])), 0, accuracy: 0.01)
        XCTAssertEqual(CircularTime.minutesSinceNoon(23 * 60), 660)
        XCTAssertEqual(CircularTime.minutesSinceNoon(60), 780)
    }
}
