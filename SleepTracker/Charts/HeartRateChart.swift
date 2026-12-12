import Charts
import SleepKit
import SwiftUI

/// Overnight line chart for any metric, with the sleep window shaded and drag-to-inspect.
struct MetricNightChart: View {
    let summary: VitalSummary
    let night: SleepNight
    @Environment(AppPreferences.self) private var preferences
    @State private var selection: Date?

    private var selected: MetricSample? {
        guard let selection else { return nil }
        return summary.samples.min { abs($0.start.timeIntervalSince(selection)) < abs($1.start.timeIntervalSince(selection)) }
    }

    private var color: Color { Theme.color(for: summary.kind) }

    var body: some View {
        Chart {
            RectangleMark(xStart: .value("Asleep", night.sleepOnset), xEnd: .value("Awake", night.finalWake))
                .foregroundStyle(color.opacity(0.06))
            ForEach(summary.samples) { s in
                LineMark(x: .value("Time", s.start), y: .value(summary.kind.displayName, displayValue(s.value)))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(color.gradient)
                PointMark(x: .value("Time", s.start), y: .value(summary.kind.displayName, displayValue(s.value)))
                    .symbolSize(summary.samples.count > 60 ? 6 : 18)
                    .foregroundStyle(color)
            }
            RuleMark(y: .value("Average", displayValue(summary.average)))
                .foregroundStyle(color.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            if let selected {
                RuleMark(x: .value("Selected", selected.start))
                    .foregroundStyle(.secondary)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 0) {
                            Text(Fmt.metric(selected.value, summary.kind, unit: preferences.temperatureUnit)).font(.caption.bold())
                            Text(Fmt.time(selected.start)).font(.caption2).foregroundStyle(.secondary)
                        }
                        .padding(5)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                    }
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 2)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.hour()) } }
        .chartXSelection(value: $selection)
        .frame(height: 150)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(summary.kind.displayName) during sleep: average \(Fmt.metric(summary.average, summary.kind, unit: preferences.temperatureUnit)), from \(Fmt.metric(summary.minimum, summary.kind, unit: preferences.temperatureUnit)) to \(Fmt.metric(summary.maximum, summary.kind, unit: preferences.temperatureUnit))")
    }

    private func displayValue(_ v: Double) -> Double {
        summary.kind == .wristTemperature && preferences.temperatureUnit == .fahrenheit ? v * 9 / 5 + 32 : v
    }
}

/// Heart rate during sleep.
struct HeartRateChart: View {
    let record: NightRecord
    var previous: NightRecord?

    var body: some View {
        VitalCard(kind: .heartRate, record: record, previous: previous, unavailableReason: nil) {
            if let summary = record.vitals[.heartRate], summary.sampleCount > 1 {
                MetricNightChart(summary: summary, night: record.night)
            }
        }
    }
}
