import XCTest
@testable import SleepKit

final class SleepAnalysisEngineTests: XCTestCase {
    let cal = TestData.calendar()
    var engine: SleepAnalysisEngine { SleepAnalysisEngine(configuration: AnalysisConfiguration(calendar: cal)) }

    func testNoDataProducesNoNights() {
        XCTAssertTrue(engine.nights(from: []).isEmpty)
    }

    func testInBedOnlyProducesNoNight() {
        let s = TestData.sample(TestData.date(2026, 3, 1, 23, calendar: cal), minutes: 480, .inBed, TestData.phone)
        XCTAssertTrue(engine.nights(from: [s]).isEmpty)
    }

    func testStagedNightTotalsAndPercentages() throws {
        let onset = TestData.date(2026, 3, 1, 23, calendar: cal)
        let samples = TestData.sequence(onset, [(.awake, 10), (.core, 120), (.deep, 60), (.rem, 60), (.awake, 5), (.core, 90), (.rem, 30), (.awake, 15)])
        let night = try XCTUnwrap(engine.nights(from: samples).first)
        XCTAssertEqual(night.sleepOnset, onset.addingTimeInterval(10 * 60))
        XCTAssertEqual(night.finalWake, onset.addingTimeInterval((10 + 120 + 60 + 60 + 5 + 90 + 30) * 60))
        XCTAssertEqual(night.totalSleep, 360 * 60)
        XCTAssertEqual(night.duration(of: .core), 210 * 60)
        XCTAssertEqual(night.duration(of: .deep), 60 * 60)
        XCTAssertEqual(night.duration(of: .rem), 90 * 60)
        XCTAssertEqual(night.awakeDuringSleep, 5 * 60)
        XCTAssertEqual(night.totalAwakeRecorded, 30 * 60)
        XCTAssertEqual(night.awakenings, 1)
        XCTAssertEqual(try XCTUnwrap(night.percentOfSleep(.core)), 210.0 / 360, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(night.percentOfSleep(.deep)), 60.0 / 360, accuracy: 1e-9)
        XCTAssertNil(night.timeInBed, "No in-bed records means no time in bed")
        XCTAssertNil(night.efficiency)
        XCTAssertTrue(night.hasStageData)
        XCTAssertEqual(night.id.wakeDay, cal.startOfDay(for: TestData.date(2026, 3, 2, 8, calendar: cal)))
    }

    func testShortAwakeSegmentsCountAsTimeButNotAwakenings() throws {
        let onset = TestData.date(2026, 3, 1, 23, calendar: cal)
        let samples = TestData.sequence(onset, [(.core, 60), (.awake, 0.5), (.core, 60), (.awake, 3), (.deep, 60)])
        let night = try XCTUnwrap(engine.nights(from: samples).first)
        XCTAssertEqual(night.awakenings, 1)
        XCTAssertEqual(night.awakeDuringSleep, 3.5 * 60, accuracy: 0.001)
    }

    func testOverlappingSamplesAreNotCountedTwice() throws {
        let onset = TestData.date(2026, 3, 1, 23, calendar: cal)
        // A broad "asleep" record covering 8 h, with detailed stages inside it and an awake record overlapping both.
        let samples = [
            TestData.sample(onset, minutes: 480, .asleepUnspecified),
            TestData.sample(onset, minutes: 240, .core),
            TestData.sample(onset.addingTimeInterval(200 * 60), minutes: 100, .deep),
            TestData.sample(onset.addingTimeInterval(300 * 60), minutes: 20, .awake),
        ]
        let night = try XCTUnwrap(engine.nights(from: samples).first)
        // core 0-240 (deep wins 200-240 → core 200 min), deep 200-300 = 100, awake 300-320, unspecified 320-480 = 160
        XCTAssertEqual(night.duration(of: .core), 200 * 60)
        XCTAssertEqual(night.duration(of: .deep), 100 * 60)
        XCTAssertEqual(night.duration(of: .awake), 20 * 60)
        XCTAssertEqual(night.duration(of: .asleepUnspecified), 160 * 60)
        XCTAssertEqual(night.totalSleep, 460 * 60)
        let covered = night.segments.reduce(0) { $0 + $1.duration }
        XCTAssertEqual(covered, 480 * 60, "Segments never overlap")
        for (a, b) in zip(night.segments, night.segments.dropFirst()) { XCTAssertLessThanOrEqual(a.end, b.start) }
    }

    func testDuplicateRecordsAreDropped() throws {
        let onset = TestData.date(2026, 3, 1, 23, calendar: cal)
        let a = TestData.sample(onset, minutes: 420, .core, id: "1")
        let b = TestData.sample(onset, minutes: 420, .core, id: "2")
        let night = try XCTUnwrap(engine.nights(from: [a, b]).first)
        XCTAssertEqual(night.totalSleep, 420 * 60)
    }

    func testOnlyOnePrimarySourceIsUsed() throws {
        let onset = TestData.date(2026, 3, 1, 23, calendar: cal)
        let watch = TestData.night(onset: onset, hours: 7)
        let coros = [TestData.sample(onset.addingTimeInterval(-1800), minutes: 500, .asleepUnspecified, TestData.coros)]
        let night = try XCTUnwrap(engine.nights(from: watch + coros).first)
        XCTAssertEqual(night.primarySource, TestData.watch, "Staged source wins automatically")
        XCTAssertEqual(night.otherSources, [TestData.coros])
        XCTAssertEqual(night.totalSleep, 7 * 3600, accuracy: 1)
    }

    func testUserSourcePreferenceOverridesAutomaticChoice() throws {
        let onset = TestData.date(2026, 3, 1, 23, calendar: cal)
        let watch = TestData.night(onset: onset, hours: 7)
        let coros = [TestData.sample(onset, minutes: 400, .asleepUnspecified, TestData.coros)]
        let e = SleepAnalysisEngine(configuration: AnalysisConfiguration(calendar: cal, sourcePreference: [TestData.coros.preferenceKey]))
        let night = try XCTUnwrap(e.nights(from: watch + coros).first)
        XCTAssertEqual(night.primarySource, TestData.coros)
        XCTAssertFalse(night.hasStageData)
        XCTAssertNil(night.percentOfSleep(.rem), "No stage percentages are invented for unstaged sources")
        XCTAssertEqual(night.totalSleep, 400 * 60)
    }

    func testWearableBeatsIPhoneEstimate() throws {
        let onset = TestData.date(2026, 3, 1, 23, calendar: cal)
        let coros = [TestData.sample(onset, minutes: 400, .asleepUnspecified, TestData.coros)]
        let estimate = [TestData.sample(onset, minutes: 480, .asleepUnspecified, .iPhoneEstimate)]
        let night = try XCTUnwrap(engine.nights(from: coros + estimate).first)
        XCTAssertEqual(night.primarySource, TestData.coros)
        XCTAssertFalse(night.isEstimated)
    }

    func testInBedGivesEfficiency() throws {
        let bed = TestData.date(2026, 3, 1, 22, 30, calendar: cal)
        let inBed = TestData.sample(bed, minutes: 540, .inBed, TestData.phone)
        let sleep = TestData.sample(bed.addingTimeInterval(30 * 60), minutes: 450, .asleepUnspecified)
        let night = try XCTUnwrap(engine.nights(from: [inBed, sleep]).first)
        XCTAssertEqual(night.timeInBed, 540 * 60)
        XCTAssertEqual(try XCTUnwrap(night.efficiency), 450.0 / 540, accuracy: 1e-9)
    }

    func testEfficiencyNeverExceedsOneWhenInBedIsShort() throws {
        let bed = TestData.date(2026, 3, 1, 23, calendar: cal)
        let inBed = TestData.sample(bed, minutes: 60, .inBed, TestData.phone)
        let sleep = TestData.sample(bed, minutes: 420, .core)
        let night = try XCTUnwrap(engine.nights(from: [inBed, sleep]).first)
        XCTAssertEqual(night.timeInBed, 420 * 60)
        XCTAssertEqual(night.efficiency, 1)
    }

    func testMultipleNightsAreSeparatedAtNoon() {
        var samples: [SleepSample] = []
        for day in 1...5 {
            samples += TestData.night(onset: TestData.date(2026, 3, day, 23, calendar: cal), hours: 7)
        }
        // An afternoon nap on March 6 belongs to the night ending March 7.
        samples.append(TestData.sample(TestData.date(2026, 3, 6, 14, calendar: cal), minutes: 30, .core))
        let nights = engine.nights(from: samples)
        XCTAssertEqual(nights.count, 6)
        XCTAssertEqual(nights.map(\.id), nights.map(\.id).sorted())
        XCTAssertEqual(nights.last?.totalSleep, 30 * 60)
    }

    func testDaylightSavingSpringForwardUsesRealElapsedTime() throws {
        // US clocks jump from 02:00 to 03:00 on 8 March 2026.
        let onset = TestData.date(2026, 3, 7, 23, calendar: cal)
        let end = TestData.date(2026, 3, 8, 7, calendar: cal)
        let s = SleepSample(id: "x", start: onset, end: end, stage: .core, source: TestData.watch)
        let night = try XCTUnwrap(engine.nights(from: [s]).first)
        XCTAssertEqual(night.totalSleep, 7 * 3600, "Wall clock shows 8 h but only 7 h elapsed")
        XCTAssertEqual(night.id.wakeDay, cal.startOfDay(for: end))
    }

    func testDaylightSavingFallBack() throws {
        // Clocks go from 02:00 back to 01:00 on 1 November 2026.
        let onset = TestData.date(2026, 10, 31, 23, calendar: cal)
        let end = TestData.date(2026, 11, 1, 7, calendar: cal)
        let night = try XCTUnwrap(engine.nights(from: [SleepSample(id: "x", start: onset, end: end, stage: .core, source: TestData.watch)]).first)
        XCTAssertEqual(night.totalSleep, 9 * 3600)
    }

    func testTimeZoneDeterminesNightAssignment() {
        // 11:30 UTC is 03:30 in Los Angeles but 20:30 in Tokyo.
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        let start = utc.date(from: DateComponents(year: 2026, month: 5, day: 10, hour: 11, minute: 0))!
        let s = SleepSample(id: "x", start: start, end: start.addingTimeInterval(3600), stage: .core, source: TestData.watch)
        let la = SleepAnalysisEngine(configuration: AnalysisConfiguration(calendar: TestData.calendar("America/Los_Angeles")))
        let tokyo = SleepAnalysisEngine(configuration: AnalysisConfiguration(calendar: TestData.calendar("Asia/Tokyo")))
        let laDay = TestData.calendar("America/Los_Angeles").component(.day, from: la.nights(from: [s])[0].id.wakeDay)
        let tokyoDay = TestData.calendar("Asia/Tokyo").component(.day, from: tokyo.nights(from: [s])[0].id.wakeDay)
        XCTAssertEqual(laDay, 10)
        XCTAssertEqual(tokyoDay, 11)
    }

    func testIntervalUnion() {
        let t = Date(timeIntervalSinceReferenceDate: 0)
        let u = IntervalMath.union([
            DateInterval(start: t, duration: 100),
            DateInterval(start: t.addingTimeInterval(50), duration: 100),
            DateInterval(start: t.addingTimeInterval(300), duration: 10),
        ])
        XCTAssertEqual(u.count, 2)
        XCTAssertEqual(IntervalMath.coveredDuration(u), 160)
    }
}

final class SourceIdentityTests: XCTestCase {
    func testHardwareIdentifierDoesNotSplitASource() {
        let a = SourceInfo(name: "Watch", bundleIdentifier: nil, productType: "Watch7,1", provenance: .healthExport)
        let b = SourceInfo(name: "Watch", bundleIdentifier: nil, productType: nil, provenance: .healthExport)
        XCTAssertEqual(a, b)
        XCTAssertEqual(Set([a, b]).count, 1)
        XCTAssertNotEqual(a, SourceInfo(name: "Watch", productType: "Watch7,1", provenance: .healthKit))
    }
}
