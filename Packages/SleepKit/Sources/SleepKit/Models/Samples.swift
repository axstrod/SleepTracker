import Foundation

/// One sleep-analysis record, as stored by HealthKit or estimated by the app.
public struct SleepSample: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var start: Date
    public var end: Date
    public var stage: SleepStage
    public var source: SourceInfo

    public init(id: String, start: Date, end: Date, stage: SleepStage, source: SourceInfo) {
        self.id = id
        self.start = start
        self.end = max(start, end)
        self.stage = stage
        self.source = source
    }

    public var duration: TimeInterval { end.timeIntervalSince(start) }
    public var interval: DateInterval { DateInterval(start: start, end: end) }
}

/// Physiological measurements the app reads. Values are stored in the canonical unit below.
public enum MetricKind: String, Codable, Sendable, CaseIterable, Hashable {
    case heartRate
    case respiratoryRate
    case wristTemperature
    case oxygenSaturation
    case heartRateVariability
    case breathingDisturbances

    public var displayName: String {
        switch self {
        case .heartRate: "Heart Rate"
        case .respiratoryRate: "Respiratory Rate"
        case .wristTemperature: "Wrist Temperature"
        case .oxygenSaturation: "Blood Oxygen"
        case .heartRateVariability: "Heart Rate Variability"
        case .breathingDisturbances: "Breathing Disturbances"
        }
    }

    /// Canonical unit: bpm, breaths/min, °C, percent (0–100), ms (SDNN), events/hour.
    public var unitSymbol: String {
        switch self {
        case .heartRate: "BPM"
        case .respiratoryRate: "br/min"
        case .wristTemperature: "°C"
        case .oxygenSaturation: "%"
        case .heartRateVariability: "ms"
        case .breathingDisturbances: "/hr"
        }
    }

    /// Samples whose time range overlaps the sleep window widened by this margin are counted.
    /// Wrist temperature is written as one sample covering the whole sleep period, so it gets a
    /// wider margin.
    public var windowMargin: TimeInterval {
        switch self {
        case .wristTemperature, .breathingDisturbances: 2 * 3600
        default: 0
        }
    }
}

/// One physiological measurement.
public struct MetricSample: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var kind: MetricKind
    public var start: Date
    public var end: Date
    public var value: Double
    public var source: SourceInfo

    public init(id: String, kind: MetricKind, start: Date, end: Date, value: Double, source: SourceInfo) {
        self.id = id
        self.kind = kind
        self.start = start
        self.end = max(start, end)
        self.value = value
        self.source = source
    }

    /// Key used to drop the same reading imported twice (for example live and from an export).
    var dedupeKey: String {
        "\(kind.rawValue)|\(start.timeIntervalSinceReferenceDate)|\(end.timeIntervalSinceReferenceDate)|\(value)|\(source.name)"
    }
}
