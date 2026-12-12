import Foundation

public struct HealthExportResult: Sendable {
    public var sleepSamples: [SleepSample]
    public var metricSamples: [MetricSample]
    /// `<Record>` elements read from the file, of any type.
    public var recordsScanned: Int
    /// Sleep and metric records skipped because they were older than the cut-off.
    public var recordsBeforeCutoff: Int
    /// Metric records dropped because they were not taken during or near sleep.
    public var metricsOutsideSleep: Int
    /// Sleep records in the file before the cut-off was applied.
    public var sleepRecordsInFile: Int
    /// Names of the apps/devices that wrote sleep records, with counts.
    public var sleepSources: [String: Int]
    /// End of the newest sleep record in the file, whether or not it was imported.
    public var newestSleepRecord: Date?
    /// Lines that looked like records but could not be read (bad dates or values).
    public var unreadableRecords: Int
    /// Workouts in the file (after the cut-off), used for automatic habit tags.
    public var workouts: [WorkoutRecord] = []
}

public enum HealthExportError: Error, LocalizedError, Sendable {
    case unreadable
    case notAHealthExport

    public var errorDescription: String? {
        switch self {
        case .unreadable: "The file could not be opened."
        case .notAHealthExport: "This doesn't look like an Apple Health export. Choose the file named export.xml inside the unzipped apple_health_export folder (not export_cda.xml)."
        }
    }
}

/// Reads an Apple Health `export.xml` (Health → profile → Export All Health Data) and keeps the
/// sleep records and the overnight metrics the app uses.
///
/// Apple's exports are often not valid XML (broken DTD, duplicated attributes), which makes a strict
/// XML parser stop at the first problem. This reader is deliberately tolerant: Health writes each
/// `<Record …>` opening tag on its own line, so it scans line by line, reads only the record types it
/// needs, and skips anything it can't understand. The file is streamed in 1 MB chunks.
public enum HealthExportParser {
    public static func parse(url: URL, since: Date? = nil, progress: (@Sendable (Int) -> Void)? = nil) throws -> HealthExportResult {
        guard let handle = try? FileHandle(forReadingFrom: url) else { throw HealthExportError.unreadable }
        defer { try? handle.close() }
        var scanner = Scanner(since: since, progress: progress)
        var pending = Data()
        while true {
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            pending.append(chunk)
            pending = scanner.consumeLines(pending)
        }
        if !pending.isEmpty { scanner.handleLine(pending) }
        return try scanner.finish()
    }

    public static func parse(data: Data, since: Date? = nil) throws -> HealthExportResult {
        var scanner = Scanner(since: since, progress: nil)
        var rest = scanner.consumeLines(data)
        if !rest.isEmpty { scanner.handleLine(rest); rest = Data() }
        return try scanner.finish()
    }

    // MARK: Scanner

    private struct Scanner {
        let since: Date?
        let progress: (@Sendable (Int) -> Void)?
        var sleep: [SleepSample] = []
        var metrics: [MetricSample] = []
        var recordsScanned = 0
        var beforeCutoff = 0
        var sleepInFile = 0
        var sleepSources: [String: Int] = [:]
        var newestSleep: Date?
        var unreadable = 0
        var sawHealthData = false
        var workouts: [WorkoutRecord] = []
        let formatter: DateFormatter

        static let recordMarker = Data("<Record ".utf8)
        static let workoutMarker = Data("<Workout ".utf8)
        static let healthDataMarker = Data("<HealthData".utf8)
        static let sleepToken = Data("HKCategoryTypeIdentifierSleepAnalysis".utf8)
        static let metricTokens: [(Data, MetricKind)] = [
            ("HKQuantityTypeIdentifierHeartRate\"", MetricKind.heartRate),
            ("HKQuantityTypeIdentifierRespiratoryRate\"", .respiratoryRate),
            ("HKQuantityTypeIdentifierAppleSleepingWristTemperature\"", .wristTemperature),
            ("HKQuantityTypeIdentifierOxygenSaturation\"", .oxygenSaturation),
            ("HKQuantityTypeIdentifierHeartRateVariabilitySDNN\"", .heartRateVariability),
            ("HKQuantityTypeIdentifierAppleSleepingBreathingDisturbances\"", .breathingDisturbances),
        ].map { (Data($0.0.utf8), $0.1) }

        init(since: Date?, progress: (@Sendable (Int) -> Void)?) {
            self.since = since
            self.progress = progress
            formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        }

        /// Handles every complete line in `data` and returns the incomplete remainder.
        mutating func consumeLines(_ data: Data) -> Data {
            var start = data.startIndex
            while let newline = data[start...].firstIndex(of: 0x0A) {
                handleLine(data[start..<newline])
                start = data.index(after: newline)
            }
            return Data(data[start...])
        }

        mutating func handleLine(_ line: Data) {
            if !sawHealthData, line.range(of: Self.healthDataMarker) != nil { sawHealthData = true }
            if line.range(of: Self.workoutMarker) != nil { handleWorkout(line); return }
            guard line.range(of: Self.recordMarker) != nil else { return }
            recordsScanned += 1
            if recordsScanned % 100_000 == 0 { progress?(recordsScanned) }

            let isSleep = line.range(of: Self.sleepToken) != nil
            let kind = isSleep ? nil : Self.metricTokens.first { line.range(of: $0.0) != nil }?.1
            guard isSleep || kind != nil, let text = String(data: line, encoding: .utf8) else { return }
            let attributes = HealthExportParser.attributes(in: text)

            guard let startText = attributes["startDate"], let endText = attributes["endDate"],
                  let start = formatter.date(from: startText), let end = formatter.date(from: endText) else {
                unreadable += 1
                return
            }
            let source = SourceInfo(
                name: attributes["sourceName"] ?? "Unknown source",
                bundleIdentifier: nil,
                productType: HealthExportParser.productType(fromDevice: attributes["device"]),
                provenance: .healthExport
            )
            if isSleep {
                guard let value = attributes["value"], let stage = HealthExportParser.sleepStage(value) else { unreadable += 1; return }
                sleepInFile += 1
                sleepSources[source.name, default: 0] += 1
                if newestSleep.map({ end > $0 }) ?? true { newestSleep = end }
                if let since, end < since { beforeCutoff += 1; return }
                let id = "export|sleep|\(source.name)|\(start.timeIntervalSinceReferenceDate)|\(end.timeIntervalSinceReferenceDate)|\(stage.rawValue)"
                sleep.append(SleepSample(id: id, start: start, end: end, stage: stage, source: source))
            } else if let kind {
                guard let text = attributes["value"], let raw = Double(text) else { unreadable += 1; return }
                if let since, end < since { beforeCutoff += 1; return }
                let value = HealthExportParser.canonicalValue(kind: kind, value: raw, unit: attributes["unit"])
                let id = "export|\(kind.rawValue)|\(source.name)|\(start.timeIntervalSinceReferenceDate)|\(end.timeIntervalSinceReferenceDate)|\(value)"
                metrics.append(MetricSample(id: id, kind: kind, start: start, end: end, value: value, source: source))
            }
        }

        mutating func handleWorkout(_ line: Data) {
            guard let text = String(data: line, encoding: .utf8) else { return }
            let a = HealthExportParser.attributes(in: text)
            guard let s = a["startDate"].flatMap(formatter.date(from:)), let e = a["endDate"].flatMap(formatter.date(from:)) else { return }
            if let since, e < since { return }
            let activity = (a["workoutActivityType"] ?? "other").replacingOccurrences(of: "HKWorkoutActivityType", with: "")
            let source = a["sourceName"] ?? "Unknown source"
            workouts.append(WorkoutRecord(id: "export|workout|\(source)|\(s.timeIntervalSinceReferenceDate)", start: s, end: e, activity: activity, sourceName: source))
        }

        func finish() throws -> HealthExportResult {
            guard sawHealthData || recordsScanned > 0 else { throw HealthExportError.notAHealthExport }
            let (kept, dropped) = HealthExportParser.keepMetricsNearSleep(metrics, sleep: sleep)
            return HealthExportResult(
                sleepSamples: sleep, metricSamples: kept,
                recordsScanned: recordsScanned, recordsBeforeCutoff: beforeCutoff, metricsOutsideSleep: dropped,
                sleepRecordsInFile: sleepInFile, sleepSources: sleepSources, newestSleepRecord: newestSleep,
                unreadableRecords: unreadable,
                workouts: workouts
            )
        }
    }

    // MARK: Helpers

    /// Reads `name="value"` pairs from one tag. When a name repeats (a known export bug), the first wins.
    static func attributes(in text: String) -> [String: String] {
        var result: [String: String] = [:]
        var index = text.startIndex
        while let eq = text[index...].range(of: "=\"") {
            var nameStart = eq.lowerBound
            while nameStart > text.startIndex {
                let previous = text.index(before: nameStart)
                let c = text[previous]
                if c.isLetter || c.isNumber || c == "_" || c == ":" { nameStart = previous } else { break }
            }
            let name = String(text[nameStart..<eq.lowerBound])
            guard let close = text[eq.upperBound...].firstIndex(of: "\"") else { break }
            if result[name] == nil, !name.isEmpty { result[name] = unescape(String(text[eq.upperBound..<close])) }
            index = text.index(after: close)
        }
        return result
    }

    static func unescape(_ s: String) -> String {
        guard s.contains("&") else { return s }
        return s.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    /// Keeps metric samples that overlap a sleep record widened by two hours on each side.
    static func keepMetricsNearSleep(_ metrics: [MetricSample], sleep: [SleepSample]) -> ([MetricSample], Int) {
        let margin: TimeInterval = 2 * 3600
        let windows = IntervalMath.union(sleep.map {
            DateInterval(start: $0.start.addingTimeInterval(-margin), end: $0.end.addingTimeInterval(margin))
        })
        guard !windows.isEmpty else { return ([], metrics.count) }
        var kept: [MetricSample] = []
        for metric in metrics {
            var low = 0, high = windows.count
            while low < high {
                let mid = (low + high) / 2
                if windows[mid].end < metric.start { low = mid + 1 } else { high = mid }
            }
            if low < windows.count, windows[low].start <= metric.end { kept.append(metric) }
        }
        return (kept, metrics.count - kept.count)
    }

    static func sleepStage(_ value: String) -> SleepStage? {
        switch value {
        case "HKCategoryValueSleepAnalysisInBed": .inBed
        case "HKCategoryValueSleepAnalysisAwake": .awake
        case "HKCategoryValueSleepAnalysisAsleepREM": .rem
        case "HKCategoryValueSleepAnalysisAsleepCore": .core
        case "HKCategoryValueSleepAnalysisAsleepDeep": .deep
        case "HKCategoryValueSleepAnalysisAsleepUnspecified", "HKCategoryValueSleepAnalysisAsleep": .asleepUnspecified
        default: nil
        }
    }

    /// Converts an exported value into the app's canonical unit.
    static func canonicalValue(kind: MetricKind, value: Double, unit: String?) -> Double {
        switch kind {
        case .oxygenSaturation: value <= 1.0 ? value * 100 : value
        case .wristTemperature: unit == "degF" ? (value - 32) * 5 / 9 : value
        default: value
        }
    }

    /// Extracts "Watch7,1" from the export's device description string.
    static func productType(fromDevice device: String?) -> String? {
        guard let device, let range = device.range(of: "hardware:") else { return nil }
        // Fields are separated by ", " while hardware identifiers contain a bare comma ("Watch7,1").
        var rest = String(device[range.upperBound...])
        if let separator = rest.range(of: ", ") { rest = String(rest[..<separator.lowerBound]) }
        let value = rest.prefix { $0 != ">" }.trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }
}
