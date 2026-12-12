import XCTest
@testable import SleepKit

final class ImportAndEstimationTests: XCTestCase {
    let xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE HealthData [ <!ELEMENT HealthData (Record)*> ]>
    <HealthData locale="en_US">
     <ExportDate value="2026-03-03 08:00:00 -0800"/>
     <Record type="HKCategoryTypeIdentifierSleepAnalysis" sourceName="John's Apple Watch" device="&lt;&lt;HKDevice: 0x1&gt;, name:Apple Watch, manufacturer:Apple Inc., model:Watch, hardware:Watch7,1, software:26.1&gt;" startDate="2026-03-01 23:00:00 -0800" endDate="2026-03-02 01:00:00 -0800" value="HKCategoryValueSleepAnalysisAsleepCore"/>
     <Record type="HKCategoryTypeIdentifierSleepAnalysis" sourceName="John's Apple Watch" startDate="2026-03-02 01:00:00 -0800" endDate="2026-03-02 02:00:00 -0800" value="HKCategoryValueSleepAnalysisAsleepDeep"/>
     <Record type="HKCategoryTypeIdentifierSleepAnalysis" sourceName="John's Apple Watch" startDate="2026-03-02 02:00:00 -0800" endDate="2026-03-02 02:10:00 -0800" value="HKCategoryValueSleepAnalysisAwake"/>
     <Record type="HKCategoryTypeIdentifierSleepAnalysis" sourceName="John's Apple Watch" startDate="2026-03-02 02:10:00 -0800" endDate="2026-03-02 03:10:00 -0800" value="HKCategoryValueSleepAnalysisAsleepREM"/>
     <Record type="HKCategoryTypeIdentifierSleepAnalysis" sourceName="John's iPhone" startDate="2026-03-01 22:30:00 -0800" endDate="2026-03-02 07:00:00 -0800" value="HKCategoryValueSleepAnalysisInBed"/>
     <Record type="HKQuantityTypeIdentifierHeartRate" sourceName="John's Apple Watch" unit="count/min" startDate="2026-03-02 01:30:00 -0800" endDate="2026-03-02 01:30:00 -0800" value="52"/>
     <Record type="HKQuantityTypeIdentifierHeartRate" sourceName="John's Apple Watch" unit="count/min" startDate="2026-03-02 15:00:00 -0800" endDate="2026-03-02 15:00:00 -0800" value="110"/>
     <Record type="HKQuantityTypeIdentifierOxygenSaturation" sourceName="John's Apple Watch" unit="%" startDate="2026-03-02 02:30:00 -0800" endDate="2026-03-02 02:30:00 -0800" value="0.96">
      <MetadataEntry key="HKMetadataKeyHeartRateMotionContext" value="0"/>
     </Record>
     <Record type="HKQuantityTypeIdentifierAppleSleepingWristTemperature" sourceName="John's Apple Watch" unit="degC" startDate="2026-03-01 23:00:00 -0800" endDate="2026-03-02 03:10:00 -0800" value="35.2"/>
     <Record type="HKQuantityTypeIdentifierStepCount" sourceName="John's iPhone" unit="count" startDate="2026-03-02 09:00:00 -0800" endDate="2026-03-02 09:05:00 -0800" value="300"/>
     <Record type="HKCategoryTypeIdentifierSleepAnalysis" sourceName="John's Apple Watch" startDate="2025-01-01 23:00:00 -0800" endDate="2025-01-02 06:00:00 -0800" value="HKCategoryValueSleepAnalysisAsleepCore"/>
    </HealthData>
    """

    func testParsesSleepAndMetrics() throws {
        let since = TestData.date(2026, 1, 1, 0)
        let result = try HealthExportParser.parse(data: Data(xml.utf8), since: since)
        XCTAssertEqual(result.sleepSamples.count, 5)
        XCTAssertEqual(result.recordsBeforeCutoff, 1)
        XCTAssertEqual(result.recordsScanned, 11)
        XCTAssertEqual(Set(result.sleepSamples.map(\.stage)), [.core, .deep, .awake, .rem, .inBed])
        XCTAssertEqual(result.sleepSamples.first?.source.productType, "Watch7,1")
        XCTAssertTrue(result.sleepSamples.allSatisfy { $0.source.provenance == .healthExport })

        let kinds = result.metricSamples.map(\.kind)
        XCTAssertEqual(kinds.filter { $0 == .heartRate }.count, 1, "Afternoon heart rate is dropped")
        XCTAssertEqual(result.metricsOutsideSleep, 1)
        XCTAssertEqual(result.metricSamples.first { $0.kind == .oxygenSaturation }?.value ?? 0, 96, accuracy: 0.0001)
        XCTAssertEqual(result.metricSamples.first { $0.kind == .wristTemperature }?.value, 35.2)
    }

    func testImportedNightMatchesSourceRecords() throws {
        let result = try HealthExportParser.parse(data: Data(xml.utf8), since: TestData.date(2026, 1, 1, 0))
        let engine = SleepAnalysisEngine(configuration: AnalysisConfiguration(calendar: TestData.calendar()))
        let night = try XCTUnwrap(engine.nights(from: result.sleepSamples).first)
        XCTAssertEqual(night.totalSleep, 4 * 3600)
        XCTAssertEqual(night.duration(of: .awake), 600)
        XCTAssertEqual(night.timeInBed, 8.5 * 3600)
        XCTAssertEqual(night.primarySource.name, "John's Apple Watch")
    }

    func testDiagnostics() throws {
        let result = try HealthExportParser.parse(data: Data(xml.utf8), since: TestData.date(2026, 1, 1, 0))
        XCTAssertEqual(result.sleepRecordsInFile, 6)
        XCTAssertEqual(result.sleepSources["John's Apple Watch"], 5)
        XCTAssertEqual(result.sleepSources["John's iPhone"], 1)
        XCTAssertEqual(result.newestSleepRecord, TestData.date(2026, 3, 2, 7))
        XCTAssertEqual(result.unreadableRecords, 0)
    }

    /// Real exports often contain a broken DTD and duplicated attributes, which stop strict XML parsers.
    func testToleratesMalformedExport() throws {
        let broken = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE HealthData [
        <!ATTLIST ExportDate value CDATA #REQUIRED
        ]>
        <HealthData locale="en_US">
         <Me HKCharacteristicTypeIdentifierDateOfBirth="" HKCharacteristicTypeIdentifierDateOfBirth=""/>
         <Record type="HKCategoryTypeIdentifierSleepAnalysis" sourceName="COROS" sourceVersion="3.9" startDate="2026-03-01 23:00:00 -0800" startDate="2026-03-01 23:00:00 -0800" endDate="2026-03-02 06:30:00 -0800" value="HKCategoryValueSleepAnalysisAsleepUnspecified"/>
         <Record type="HKQuantityTypeIdentifierHeartRate" sourceName="COROS" unit="count/min" startDate="2026-03-02 02:00:00 -0800" endDate="2026-03-02 02:00:00 -0800" value="49"/>
         <Record type="HKQuantityTypeIdentifierHeartRateVariabilitySDNN" sourceName="COROS" unit="ms" startDate="2026-03-02 02:00:00 -0800" endDate="2026-03-02 02:00:00 -0800" value="61"/>
         <Record type="HKCategoryTypeIdentifierSleepAnalysis" sourceName="COROS" startDate="not a date" endDate="2026-03-02 06:30:00 -0800" value="HKCategoryValueSleepAnalysisAsleepUnspecified"/>
         <Workout workoutActivityType="HKWorkoutActivityTypeRunning" duration="40" sourceName="COROS" startDate="2026-03-01 19:30:00 -0800" endDate="2026-03-01 20:10:00 -0800">
         </Workout>
         <Record unclosed
        """
        let result = try HealthExportParser.parse(data: Data(broken.utf8))
        XCTAssertEqual(result.sleepSamples.count, 1)
        XCTAssertEqual(result.sleepSamples.first?.duration, 7.5 * 3600)
        XCTAssertEqual(Set(result.metricSamples.map(\.kind)), [.heartRate, .heartRateVariability])
        XCTAssertEqual(result.unreadableRecords, 1)
        XCTAssertEqual(result.workouts.map(\.activity), ["Running"])
    }

    func testAttributeReader() {
        let a = HealthExportParser.attributes(in: #"<Record type="X" sourceName="Tom &amp; Jerry&apos;s Watch" value="1" value="2"/>"#)
        XCTAssertEqual(a["sourceName"], "Tom & Jerry's Watch")
        XCTAssertEqual(a["value"], "1")
        XCTAssertEqual(a["type"], "X")
    }

    func testRejectsNonHealthFiles() {
        XCTAssertThrowsError(try HealthExportParser.parse(data: Data("<html><body/></html>".utf8)))
    }

    func testDeviceStringParsing() {
        XCTAssertEqual(HealthExportParser.productType(fromDevice: "<<HKDevice: 0x1>, name:Apple Watch, hardware:Watch7,1, software:26>"), "Watch7,1")
        XCTAssertNil(HealthExportParser.productType(fromDevice: nil))
    }

    // MARK: Motion estimate

    private func epochs(start: Date, pattern: [(Double, Int)]) -> [MotionEpoch] {
        var out: [MotionEpoch] = []
        var t = start
        for (activity, count) in pattern {
            for _ in 0..<count {
                out.append(MotionEpoch(start: t, meanActivity: activity, peakActivity: activity * 2, sampleCount: 300))
                t = t.addingTimeInterval(30)
            }
        }
        return out
    }

    func testEstimatorFindsSleepBetweenActivePeriods() throws {
        let start = TestData.date(2026, 3, 1, 23)
        // 20 min restless, 3 h still, 3 min movement, 3 h still, 15 min restless.
        let e = epochs(start: start, pattern: [(0.02, 40), (0.001, 360), (0.02, 6), (0.001, 360), (0.02, 30)])
        let end = start.addingTimeInterval(Double(e.count) * 30)
        let samples = MotionSleepEstimator().estimateSamples(sessionID: "s1", start: start, end: end, epochs: e)
        let night = try XCTUnwrap(SleepAnalysisEngine(configuration: AnalysisConfiguration(calendar: TestData.calendar())).nights(from: samples).first)
        XCTAssertTrue(night.isEstimated)
        XCTAssertFalse(night.hasStageData, "The phone never produces REM/Core/Deep")
        XCTAssertEqual(night.awakenings, 1)
        XCTAssertEqual(night.totalSleep / 3600, 6, accuracy: 0.2)
        XCTAssertEqual(night.sleepOnset.timeIntervalSince(start) / 60, 20, accuracy: 3)
        XCTAssertNotNil(night.timeInBed)
    }

    func testEstimatorReportsNoSleepWhenAlwaysMoving() {
        let start = TestData.date(2026, 3, 1, 23)
        let e = (0..<200).map { i in MotionEpoch(start: start.addingTimeInterval(Double(i) * 30), meanActivity: i % 3 == 0 ? 0.03 : 0.001, peakActivity: 0.08, sampleCount: 300) }
        let samples = MotionSleepEstimator().estimateSamples(sessionID: "s2", start: start, end: start.addingTimeInterval(6000), epochs: e)
        XCTAssertEqual(samples.map(\.stage), [.inBed])
    }

    func testEpochsWithoutReadingsAreNotTreatedAsSleep() {
        let start = TestData.date(2026, 3, 1, 23)
        let e = (0..<100).map { i in MotionEpoch(start: start.addingTimeInterval(Double(i) * 30), meanActivity: 0, peakActivity: 0, sampleCount: 0) }
        XCTAssertFalse(MotionSleepEstimator().classify(e).contains(true))
    }

    func testSoundEvents() {
        let start = TestData.date(2026, 3, 1, 23)
        var e = (0..<10).map { i in MotionEpoch(start: start.addingTimeInterval(Double(i) * 30), meanActivity: 0, peakActivity: 0, sampleCount: 1, soundLevel: -60, soundPeak: -55) }
        e[4].soundPeak = -30
        XCTAssertEqual(MotionSleepEstimator.soundEvents(e), [e[4].start])
    }
}
