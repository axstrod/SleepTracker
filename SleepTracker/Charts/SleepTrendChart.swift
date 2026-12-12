import Charts
import SleepKit
import SwiftUI

/// History chart for one metric: bars for amounts, points and line for rates and times, with the
/// average as a dashed rule and drag-to-inspect.
struct SleepTrendChart: View {
    let metric: TrendMetric
    let points: [TrendPoint]
    let range: TrendRange
    var goalHours: Double?
    @Environment(AppPreferences.self) private var preferences
    @State private var selection: Date?

    private var usesBars: Bool {
        [.totalSleep, .rem, .core, .deep, .awakeTime, .awakenings, .score].contains(metric)
    }

    private var average: Double? {
        guard !points.isEmpty else { return nil }
        if metric.isClockTime { return CircularTime.mean(points.map(\.value)) }
        return points.map(\.value).reduce(0, +) / Double(points.count)
    }

    private var selectedPoint: TrendPoint? {
        guard let selection else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selection)) < abs($1.date.timeIntervalSince(selection)) }
    }

    private var unit: Calendar.Component {
        switch range.bucket {
        case .weekOfYear: .weekOfYear
        case .month: .month
        default: .day
        }
    }

    private var color: Color {
        switch metric {
        case .rem: Theme.color(for: .rem)
        case .core: Theme.color(for: .core)
        case .deep: Theme.color(for: .deep)
        case .awakeTime, .awakenings: Theme.color(for: .awake)
        case .heartRate: Theme.color(for: .heartRate)
        case .respiratoryRate: Theme.color(for: .respiratoryRate)
        case .wristTemperature: Theme.color(for: .wristTemperature)
        case .oxygenSaturation: Theme.color(for: .oxygenSaturation)
        case .heartRateVariability: Theme.color(for: .heartRateVariability)
        default: Theme.accent
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            Chart {
                ForEach(points) { p in
                    if usesBars {
                        BarMark(x: .value("Date", p.date, unit: unit), y: .value(metric.displayName, p.value))
                            .foregroundStyle(color.gradient)
                            .cornerRadius(4)
                            .opacity(selectedPoint == nil || selectedPoint == p ? 1 : 0.4)
                    } else {
                        LineMark(x: .value("Date", p.date, unit: unit), y: .value(metric.displayName, p.value))
                            .foregroundStyle(color.opacity(0.6))
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Date", p.date, unit: unit), y: .value(metric.displayName, p.value))
                            .foregroundStyle(color)
                    }
                }
                if let average {
                    RuleMark(y: .value("Average", average))
                        .foregroundStyle(.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                if let goalHours, metric == .totalSleep {
                    RuleMark(y: .value("Goal", goalHours))
                        .foregroundStyle(.green.opacity(0.7))
                        .annotation(position: .top, alignment: .leading) { Text("Goal").font(.caption2).foregroundStyle(.green) }
                }
                if let selectedPoint {
                    RuleMark(x: .value("Selected", selectedPoint.date, unit: unit)).foregroundStyle(.secondary.opacity(0.4))
                }
            }
            .chartYScale(domain: .automatic(includesZero: usesBars))
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let v = value.as(Double.self) { Text(axisLabel(v)) }
                    }
                }
            }
            .chartXSelection(value: $selection)
            .frame(height: 220)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(metric.displayName), \(points.count) points\(average.map { ", average \(Fmt.trend($0, metric, unit: preferences.temperatureUnit))" } ?? "")")
        }
    }

    @ViewBuilder private var header: some View {
        if let p = selectedPoint {
            VStack(alignment: .leading, spacing: 0) {
                Text(p.count > 1 ? "Average of \(p.count) nights" : "Night ending").font(.caption).foregroundStyle(.secondary)
                Text(Fmt.trend(p.value, metric, unit: preferences.temperatureUnit)).font(.title2.bold().monospacedDigit())
                Text(p.date.formatted(.dateTime.month(.abbreviated).day().year())).font(.caption).foregroundStyle(.secondary)
            }
        } else if let average {
            VStack(alignment: .leading, spacing: 0) {
                Text("Average").font(.caption).foregroundStyle(.secondary)
                Text(Fmt.trend(average, metric, unit: preferences.temperatureUnit)).font(.title2.bold().monospacedDigit())
                Text("\(points.reduce(0) { $0 + $1.count }) nights").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func axisLabel(_ v: Double) -> String {
        switch metric {
        case .totalSleep, .rem, .core, .deep, .awakeTime: "\(v.formatted(.number.precision(.fractionLength(0...1))))h"
        case .bedtime: Fmt.clock(minutes: v + 720)
        case .wakeTime: Fmt.clock(minutes: v)
        case .wristTemperature: (preferences.temperatureUnit == .celsius ? v : v * 9 / 5).formatted(.number.precision(.fractionLength(1)))
        default: v.formatted(.number.precision(.fractionLength(0...1)))
        }
    }
}
