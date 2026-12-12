import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

public struct HealthExportResult: Sendable {
    public var sleepSamples: [SleepSample]
    public var metricSamples: [MetricSample]
    /// Records read from the file, of any type.
    public var recordsScanned: Int
    /// Sleep and metric records that were skipped because they were older than the cut-off.
    public var recordsBeforeCutoff: Int
    /// Metric records dropped because they were not taken during or near sleep.
    public var metricsOutsideSleep: Int
}

public enum HealthExportError: Error, LocalizedError, Sendable {
    case unreadable
    case notAHealthExport
    case parse(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable: "The file could not be opened."
        case .notAHealthExport: "This doesn't look like an Apple Health export. Choose the file named export.xml inside the unzipped export folder."
        case .parse(let message): "The export could not be read: \(message)"
        }
    }
}

/// Streams an Apple Health `export.xml` (Health → profile → Export All Health Data) and keeps the
/// sleep records and the overnight metrics the app uses. The file is read with a streaming parser,
/// so exports of several hundred MB do not need to fit in memory at once.
public enum HealthExportParser {
    public static func parse(url: URL, since: Date? = nil, progress: (@Sendable (Int) -> Void)? = nil) throws -> HealthExportResult {
        guard let stream = InputStream(url: url) else { throw HealthExportError.unreadable }
        return try parse(parser: XMLParser(stream: stream), since: since, progress: progress)
    }

    public static func parse(data: Data, since: Date? = nil) throws -> HealthExportResult {
        try parse(parser: XMLParser(data: data), since: since, progress: nil)
    }

    private static func parse(parser: XMLParser, since: Date?, progress: (@Sendable (Int) -> Void)?) throws -> HealthExportResult {
        let delegate = ExportDelegate(since: since, progress: progress)
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false
        let ok = parser.parse()
        if !ok && !delegate.sawHealthData {
            if delegate.recordsScanned == 0 { throw HealthExportError.notAHealthExport }
            throw HealthExportError.parse(parser.parserError?.localizedDescription ?? "unknown error")
        }
        guard delegate.sawHealthData else { throw HealthExportError.notAHealthExport }

        let (metrics, dropped) = keepMetricsNearSleep(delegate.metrics, sleep: delegate.sleep)
        return HealthExportResult(
            sleepSamples: delegate.sleep,
            metricSamples: metrics,
            recordsScanned: delegate.recordsScanned,
            recordsBeforeCutoff: delegate.beforeCutoff,
            metricsOutsideSleep: dropped
        )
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

    static func metricKind(_ type: String) -> MetricKind? {
        switch type {
        case "HKQuantityTypeIdentifierHeartRate": .heartRate
        case "HKQuantityTypeIdentifierRespiratoryRate": .respiratoryRate
        case "HKQuantityTypeIdentifierAppleSleepingWristTemperature": .wristTemperature
        case "HKQuantityTypeIdentifierOxygenSaturation": .oxygenSaturation
        case "HKQuantityTypeIdentifierHeartRateVariabilitySDNN": .heartRateVariability
        case "HKQuantityTypeIdentifierAppleSleepingBreathingDisturbances": .breathingDisturbances
        default: nil
        }
    }

    /// Converts an exported value into the app's canonical unit.
    static func canonicalValue(kind: MetricKind, value: Double, unit: String?) -> Double {
        switch kind {
        case .oxygenSaturation:
            return value <= 1.0 ? value * 100 : value
        case .wristTemperature:
            return unit == "degF" ? (value - 32) * 5 / 9 : value
        default:
            return value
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

private final class ExportDelegate: NSObject, XMLParserDelegate {
    let since: Date?
    let progress: (@Sendable (Int) -> Void)?
    var sleep: [SleepSample] = []
    var metrics: [MetricSample] = []
    var recordsScanned = 0
    var beforeCutoff = 0
    var sawHealthData = false
    private let formatter: DateFormatter

    init(since: Date?, progress: (@Sendable (Int) -> Void)?) {
        self.since = since
        self.progress = progress
        formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String] = [:]) {
        if elementName == "HealthData" { sawHealthData = true; return }
        guard elementName == "Record", let type = attributes["type"] else { return }
        recordsScanned += 1
        if recordsScanned % 50_000 == 0 { progress?(recordsScanned) }

        let isSleep = type == "HKCategoryTypeIdentifierSleepAnalysis"
        let kind = HealthExportParser.metricKind(type)
        guard isSleep || kind != nil,
              let startText = attributes["startDate"], let endText = attributes["endDate"],
              let start = formatter.date(from: startText), let end = formatter.date(from: endText)
        else { return }
        if let since, end < since { beforeCutoff += 1; return }

        let source = SourceInfo(
            name: attributes["sourceName"] ?? "Unknown source",
            bundleIdentifier: nil,
            productType: HealthExportParser.productType(fromDevice: attributes["device"]),
            provenance: .healthExport
        )
        let sourceKey = source.name
        if isSleep {
            guard let value = attributes["value"], let stage = HealthExportParser.sleepStage(value) else { return }
            let id = "export|sleep|\(sourceKey)|\(start.timeIntervalSinceReferenceDate)|\(end.timeIntervalSinceReferenceDate)|\(stage.rawValue)"
            sleep.append(SleepSample(id: id, start: start, end: end, stage: stage, source: source))
        } else if let kind, let text = attributes["value"], let raw = Double(text) {
            let value = HealthExportParser.canonicalValue(kind: kind, value: raw, unit: attributes["unit"])
            let id = "export|\(kind.rawValue)|\(sourceKey)|\(start.timeIntervalSinceReferenceDate)|\(end.timeIntervalSinceReferenceDate)|\(value)"
            metrics.append(MetricSample(id: id, kind: kind, start: start, end: end, value: value, source: source))
        }
    }
}
