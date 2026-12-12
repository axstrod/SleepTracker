import SleepKit
import SwiftUI

/// Generic overnight-metric card: average, range, chart, comparison with the previous night,
/// typical range, source and timestamp. Shows an explicit "unavailable" state when no data exists.
struct VitalCard<Chart: View>: View {
    let kind: MetricKind
    let record: NightRecord
    var previous: NightRecord?
    let unavailableReason: String?
    @Environment(AppPreferences.self) private var preferences
    @ViewBuilder var chart: () -> Chart

    var body: some View {
        Card(title: kind.displayName, symbol: Theme.symbol(for: kind), tint: Theme.color(for: kind)) {
            if record.isOutlier(kind) { Badge(text: "Outside typical range", color: .orange) }
        } content: {
            if let summary = record.vitals[kind] {
                HStack(alignment: .firstTextBaseline, spacing: 18) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Average").font(.caption).foregroundStyle(.secondary)
                        Text(Fmt.metric(summary.average, kind, unit: preferences.temperatureUnit))
                            .font(.system(.title, design: .rounded).bold())
                    }
                    if summary.sampleCount > 1 {
                        Stat(label: "Min", value: Fmt.metric(summary.minimum, kind, unit: preferences.temperatureUnit))
                        Stat(label: "Max", value: Fmt.metric(summary.maximum, kind, unit: preferences.temperatureUnit))
                    }
                }
                chart()
                VStack(alignment: .leading, spacing: 4) {
                    if let change = changeText(summary) { Text(change).font(.footnote) }
                    if let range = record.typicalRanges[kind] {
                        Text("Your typical range: \(Fmt.metric(range.lower, kind, unit: preferences.temperatureUnit)) – \(Fmt.metric(range.upper, kind, unit: preferences.temperatureUnit)) (last \(range.nightsUsed) nights, calculated by this app)")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Text("A typical range appears after 7 nights with this measurement.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                SourceFooter(
                    sources: summary.sources,
                    timestamp: summary.lastTimestamp,
                    note: "\(summary.sampleCount) measurement\(summary.sampleCount == 1 ? "" : "s") between \(Fmt.time(summary.firstTimestamp ?? summary.window.start)) and \(Fmt.time(summary.lastTimestamp ?? summary.window.end))"
                )
            } else {
                UnavailableMetric(reason: unavailableReason ?? defaultReason)
            }
        }
    }

    private var defaultReason: String {
        if record.night.isEstimated { return "An iPhone can't measure \(kind.displayName.lowercased()) during sleep." }
        return "No \(kind.displayName.lowercased()) measurements were recorded during this night by any source in Apple Health."
    }

    private func changeText(_ summary: VitalSummary) -> String? {
        guard let prior = previous?.vitals[kind]?.average else { return nil }
        let delta = summary.average - prior
        let formatted: String
        switch kind {
        case .wristTemperature: formatted = Fmt.temperature(abs(delta), unit: preferences.temperatureUnit, deviation: true).replacingOccurrences(of: "+", with: "")
        default: formatted = Fmt.metric(abs(delta), kind, unit: preferences.temperatureUnit)
        }
        if abs(delta) < 0.05 { return "Same as the previous night" }
        return "\(delta > 0 ? "Up" : "Down") \(formatted) from the previous night"
    }
}

struct UnavailableMetric: View {
    let reason: String
    var body: some View {
        Label(reason, systemImage: "minus.circle")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Unavailable. \(reason)")
    }
}

/// Respiratory rate during sleep.
struct RespiratoryRateCard: View {
    let record: NightRecord
    var previous: NightRecord?
    var body: some View {
        VitalCard(kind: .respiratoryRate, record: record, previous: previous, unavailableReason: nil) {
            if let summary = record.vitals[.respiratoryRate], summary.sampleCount > 1 {
                MetricNightChart(summary: summary, night: record.night)
            }
        }
    }
}

/// Wrist temperature with the app's baseline and deviation.
struct WristTemperatureCard: View {
    let record: NightRecord
    var previous: NightRecord?
    @Environment(AppPreferences.self) private var preferences
    var body: some View {
        VitalCard(kind: .wristTemperature, record: record, previous: previous,
                  unavailableReason: record.night.isEstimated
                    ? "An iPhone has no skin-temperature sensor."
                    : "No wrist temperature was recorded. It needs Apple Watch Series 8 or later (or Ultra) worn overnight, or another device that writes sleeping wrist temperature to Apple Health.") {
            VStack(alignment: .leading, spacing: 4) {
                if let deviation = record.wristTemperatureDeviation, let baseline = record.wristTemperatureBaseline {
                    Text("\(Fmt.temperature(deviation, unit: preferences.temperatureUnit, deviation: true)) from your baseline")
                        .font(.headline).foregroundStyle(Theme.color(for: .wristTemperature))
                    Text("Baseline \(Fmt.temperature(baseline, unit: preferences.temperatureUnit)) = median of your earlier nights, calculated by this app. Apple's own baseline is not available to other apps.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("A baseline appears after 5 nights with wrist temperature.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Blood oxygen readings recorded during sleep.
struct BloodOxygenCard: View {
    let record: NightRecord
    var previous: NightRecord?
    var body: some View {
        VitalCard(kind: .oxygenSaturation, record: record, previous: previous,
                  unavailableReason: record.night.isEstimated
                    ? "An iPhone can't monitor blood oxygen overnight."
                    : "No blood-oxygen readings were recorded during this night. Apple Watch takes them periodically; on some US models they are computed on iPhone and still appear in Apple Health.") {
            if let summary = record.vitals[.oxygenSaturation], summary.sampleCount > 1 {
                MetricNightChart(summary: summary, night: record.night)
            }
        }
    }
}
