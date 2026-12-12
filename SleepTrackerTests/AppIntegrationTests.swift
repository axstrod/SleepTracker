import HealthKit
import SleepKit
import XCTest
@testable import SleepTracker

/// Integration tests for the app layer: HealthKit type mapping, persistence round trips,
/// reminders and mode filtering. They run in the simulator without real Health data.
final class AppIntegrationTests: XCTestCase {
    func testSleepValueMappingCoversEveryHealthKitStage() {
        XCTAssertEqual(HealthKitMapping.stage(from: HKCategoryValueSleepAnalysis.inBed.rawValue), .inBed)
        XCTAssertEqual(HealthKitMapping.stage(from: HKCategoryValueSleepAnalysis.awake.rawValue), .awake)
        XCTAssertEqual(HealthKitMapping.stage(from: HKCategoryValueSleepAnalysis.asleepREM.rawValue), .rem)
        XCTAssertEqual(HealthKitMapping.stage(from: HKCategoryValueSleepAnalysis.asleepCore.rawValue), .core)
        XCTAssertEqual(HealthKitMapping.stage(from: HKCategoryValueSleepAnalysis.asleepDeep.rawValue), .deep)
        XCTAssertEqual(HealthKitMapping.stage(from: HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue), .asleepUnspecified)
        XCTAssertNil(HealthKitMapping.stage(from: 999))
    }

    func testMetricUnitsAndOxygenScaling() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let o2 = HKQuantitySample(type: HKQuantityType(.oxygenSaturation), quantity: HKQuantity(unit: .percent(), doubleValue: 0.95), start: start, end: start)
        XCTAssertEqual(HealthKitMapping.metricSample(from: o2, kind: .oxygenSaturation).value, 95, accuracy: 0.0001)
        let hr = HKQuantitySample(type: HKQuantityType(.heartRate), quantity: HKQuantity(unit: HKUnit.count().unitDivided(by: .minute()), doubleValue: 52), start: start, end: start)
        XCTAssertEqual(HealthKitMapping.metricSample(from: hr, kind: .heartRate).value, 52)
        let temp = HKQuantitySample(type: HKQuantityType(.appleSleepingWristTemperature), quantity: HKQuantity(unit: .degreeFahrenheit(), doubleValue: 95), start: start, end: start)
        XCTAssertEqual(HealthKitMapping.metricSample(from: temp, kind: .wristTemperature).value, 35, accuracy: 0.001)
    }

    func testReadTypesIncludeAllMetrics() {
        XCTAssertEqual(HealthKitMapping.readTypes.count, 1 + MetricKind.allCases.count)
    }

    func testMissingEntitlementIsRecognised() {
        let error = NSError(domain: HKErrorDomain, code: 4, userInfo: [NSLocalizedDescriptionKey: "Missing com.apple.developer.healthkit entitlement."])
        XCTAssertEqual(HealthKitManager.classify(error), .missingEntitlement)
    }

    func testStoreRoundTripAndUpsert() async throws {
        let store = SampleStore(modelContainer: try SampleStore.makeContainer(inMemory: true))
        let source = SourceInfo(name: "Watch", bundleIdentifier: "com.apple.health", productType: "Watch7,1", provenance: .healthKit)
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let sample = SleepSample(id: "A", start: start, end: start.addingTimeInterval(3600), stage: .deep, source: source)
        try await store.upsert(sleep: [sample, sample])
        var all = try await store.allSleepSamples()
        XCTAssertEqual(all, [sample], "Same id is stored once")

        try await store.deleteSleep(ids: ["A"])
        all = try await store.allSleepSamples()
        XCTAssertTrue(all.isEmpty)
    }

    func testDeleteByProvenanceKeepsOtherData() async throws {
        let store = SampleStore(modelContainer: try SampleStore.makeContainer(inMemory: true))
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let live = SleepSample(id: "live", start: start, end: start.addingTimeInterval(60), stage: .core, source: SourceInfo(name: "W", provenance: .healthKit))
        let est = SleepSample(id: "est", start: start, end: start.addingTimeInterval(60), stage: .asleepUnspecified, source: .iPhoneEstimate)
        try await store.upsert(sleep: [live, est])
        try await store.deleteAll(provenance: .iPhoneEstimate)
        let remaining = try await store.allSleepSamples()
        XCTAssertEqual(remaining.map(\.id), ["live"])
    }

    func testScheduleAndSessionPersistence() async throws {
        let store = SampleStore(modelContainer: try SampleStore.makeContainer(inMemory: true))
        var schedule = SleepSchedule.default
        schedule.sleepGoal = 7.5 * 3600
        try await store.saveSchedule(schedule)
        try await store.saveSchedule(schedule)
        let loaded = try await store.loadSchedule()
        XCTAssertEqual(loaded, schedule)

        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        try await store.createSession(id: "s", start: start, usedMicrophone: false)
        try await store.appendEpochs([MotionEpoch(start: start, meanActivity: 0.001, peakActivity: 0.002, sampleCount: 300)], toSession: "s")
        try await store.appendEpochs([MotionEpoch(start: start.addingTimeInterval(30), meanActivity: 0.001, peakActivity: 0.002, sampleCount: 300)], toSession: "s")
        let sessions = try await store.sessions()
        XCTAssertEqual(sessions.first?.epochs.count, 2)
        XCTAssertEqual(sessions.first?.state, .recording, "An unfinished session is found as interrupted on next launch")
        XCTAssertEqual(sessions.first?.lastEpochAt, start.addingTimeInterval(60))
    }

    func testReminderPlanning() {
        var schedule = SleepSchedule(days: [DaySchedule(weekday: 2, bedtimeMinutes: 15, wakeMinutes: 7 * 60)])
        schedule.windDownReminderEnabled = true
        schedule.windDownMinutes = 30
        schedule.bedtimeReminderEnabled = true
        let reminders = NotificationScheduler.plannedReminders(for: schedule)
        // Bedtime 00:15 Monday → wind down 23:45 Sunday.
        let windDown = reminders.first { $0.id.contains("winddown") }
        XCTAssertEqual(windDown?.weekday, 1)
        XCTAssertEqual(windDown?.minutes, 23 * 60 + 45)
        let bedtime = reminders.first { $0.id.contains("bedtime") }
        XCTAssertEqual(bedtime?.weekday, 2)
        XCTAssertEqual(bedtime?.minutes, 15)
    }

    func testModesKeepDataSeparate() {
        XCTAssertTrue(DataMode.iPhoneOnly.includes(.iPhoneEstimate))
        XCTAssertFalse(DataMode.iPhoneOnly.includes(.healthKit))
        XCTAssertTrue(DataMode.appleHealth.includes(.healthExport))
        XCTAssertFalse(DataMode.appleHealth.includes(.iPhoneEstimate))
    }
}
