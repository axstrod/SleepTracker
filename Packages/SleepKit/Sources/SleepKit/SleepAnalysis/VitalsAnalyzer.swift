import Foundation

/// Summary of one metric during one night's sleep.
public struct VitalSummary: Sendable, Hashable {
    public let kind: MetricKind
    public let average: Double
    public let minimum: Double
    public let maximum: Double
    public let samples: [MetricSample]
    public let sources: [SourceInfo]
    /// The window the samples were taken from.
    public let window: DateInterval

    public var sampleCount: Int { samples.count }
    public var firstTimestamp: Date? { samples.first?.start }
    public var lastTimestamp: Date? { samples.last?.end }
}

/// A personal typical range, computed by this app (Apple does not expose its own).
public struct TypicalRange: Sendable, Hashable {
    public let lower: Double
    public let upper: Double
    public let nightsUsed: Int

    public func contains(_ value: Double) -> Bool { value >= lower && value <= upper }
}

/// Overnight metrics for one night.
public struct NightVitals: Sendable, Hashable {
    public var summaries: [MetricKind: VitalSummary]

    public init(summaries: [MetricKind: VitalSummary] = [:]) { self.summaries = summaries }

    public subscript(kind: MetricKind) -> VitalSummary? { summaries[kind] }
    public var isEmpty: Bool { summaries.isEmpty }
}

public enum VitalsAnalyzer {
    /// Collects the samples of every metric that overlap the sleep window (onset → final wake).
    /// `metrics` must be sorted by start date.
    public static func vitals(for night: SleepNight, metrics: [MetricSample]) -> NightVitals {
        var result: [MetricKind: VitalSummary] = [:]
        let byKind = Dictionary(grouping: metrics, by: \.kind)
        for (kind, samples) in byKind {
            let window = DateInterval(
                start: night.sleepOnset.addingTimeInterval(-kind.windowMargin),
                end: night.finalWake.addingTimeInterval(kind.windowMargin)
            )
            if let summary = summarize(kind: kind, samples: samples, window: window) {
                result[kind] = summary
            }
        }
        return NightVitals(summaries: result)
    }

    /// Summary of the samples overlapping `window`, with duplicates removed. Nil when nothing overlaps.
    public static func summarize(kind: MetricKind, samples: [MetricSample], window: DateInterval) -> VitalSummary? {
        var seen = Set<String>()
        var inside: [MetricSample] = []
        let start = lowerBound(samples, window.start.addingTimeInterval(-86_400))
        var i = start
        while i < samples.count, samples[i].start <= window.end {
            let s = samples[i]
            if s.end >= window.start && s.start <= window.end && s.value.isFinite && seen.insert(s.dedupeKey).inserted {
                inside.append(s)
            }
            i += 1
        }
        guard !inside.isEmpty else { return nil }
        inside.sort { $0.start < $1.start }
        let values = inside.map(\.value)
        let sources = Array(Set(inside.map(\.source))).sorted { $0.name < $1.name }
        return VitalSummary(
            kind: kind,
            average: values.reduce(0, +) / Double(values.count),
            minimum: values.min() ?? 0,
            maximum: values.max() ?? 0,
            samples: inside,
            sources: sources,
            window: window
        )
    }

    /// Personal baseline: median of up to `limit` previous nightly values. Needs at least `minimum` values.
    public static func baseline(previous values: [Double], minimum: Int = 5, limit: Int = 60) -> Double? {
        let recent = Array(values.suffix(limit))
        guard recent.count >= minimum else { return nil }
        return Statistics.median(recent)
    }

    /// Typical range: 10th–90th percentile of up to 28 previous nightly values. Needs at least 7.
    public static func typicalRange(previous values: [Double], minimum: Int = 7, limit: Int = 28) -> TypicalRange? {
        let recent = Array(values.suffix(limit))
        guard recent.count >= minimum,
              let lower = Statistics.percentile(recent, 0.10),
              let upper = Statistics.percentile(recent, 0.90) else { return nil }
        return TypicalRange(lower: lower, upper: upper, nightsUsed: recent.count)
    }

    private static func lowerBound(_ samples: [MetricSample], _ date: Date) -> Int {
        var low = 0, high = samples.count
        while low < high {
            let mid = (low + high) / 2
            if samples[mid].start < date { low = mid + 1 } else { high = mid }
        }
        return low
    }
}

public enum Statistics {
    public static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    public static func median(_ values: [Double]) -> Double? { percentile(values, 0.5) }

    /// Linear-interpolated percentile, p in 0...1.
    public static func percentile(_ values: [Double], _ p: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let position = p * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = Int(position.rounded(.up))
        let fraction = position - Double(lower)
        return sorted[lower] + (sorted[upper] - sorted[lower]) * fraction
    }

    public static func standardDeviation(_ values: [Double]) -> Double? {
        guard values.count >= 2, let m = mean(values) else { return nil }
        let variance = values.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(values.count - 1)
        return sqrt(variance)
    }
}
