import SleepKit
import SwiftUI

/// Historical charts (W / M / 6M / Y / All) and comparisons for any metric.
struct TrendsView: View {
    @Environment(SleepDataStore.self) private var store
    @Environment(AppPreferences.self) private var preferences
    @State private var model = TrendsViewModel()
    @State private var showingReport = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if store.records.isEmpty {
                        EmptyStateView()
                    } else {
                        metricPicker
                        Picker("Range", selection: $model.range) {
                            ForEach(TrendRange.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)

                        let points = model.points(store.records)
                        Card(title: model.metric.displayName, symbol: "chart.xyaxis.line") {
                            if points.isEmpty {
                                UnavailableMetric(reason: "No \(model.metric.displayName.lowercased()) data in this period.")
                            } else {
                                SleepTrendChart(metric: model.metric, points: points, range: model.range,
                                                goalHours: store.schedule.sleepGoal / 3600)
                                if let variability = model.variability(store.records) {
                                    Text("Consistency: your \(model.metric == .bedtime ? "sleep onset" : "wake-up time") varied by about \(Int(variability.rounded())) min (circular standard deviation).")
                                        .font(.footnote)
                                }
                                if model.range.bucket != nil {
                                    Text("Each point is the average of the nights in that \(model.range == .sixMonths ? "week" : "month").")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                        ComparisonsCard(comparisons: model.comparisons(store.records))
                        SleepHealthCard()
                        CorrelationsCard()
                    }
                }
                .padding()
            }
            .screenBackground()
            .navigationTitle("Trends")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingReport = true } label: { Label("Weekly Report", systemImage: "doc.richtext") }
                        .disabled(store.records.isEmpty)
                }
            }
            .sheet(isPresented: $showingReport) { WeeklyReportView() }
        }
    }

    private var metricPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(TrendMetric.allCases) { metric in
                    let available = model.availableMetrics(store.records).contains(metric)
                    Button { model.metric = metric } label: {
                        Text(metric.displayName)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(model.metric == metric ? Theme.accent : Color(.secondarySystemGroupedBackground), in: Capsule())
                            .foregroundStyle(model.metric == metric ? .white : (available ? .primary : .secondary))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(model.metric == metric ? .isSelected : [])
                    .accessibilityHint(available ? "" : "No data recorded")
                }
            }
        }
    }
}

struct ComparisonsCard: View {
    let comparisons: [PeriodComparison]
    @Environment(AppPreferences.self) private var preferences

    var body: some View {
        Card(title: "Comparisons", symbol: "arrow.left.arrow.right") {
            VStack(spacing: 14) {
                ForEach(comparisons, id: \.currentLabel) { c in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("\(c.currentLabel) vs \(c.previousLabel.lowercased())").font(.subheadline.weight(.semibold))
                            Spacer()
                            if let delta = c.delta {
                                Text(Fmt.delta(delta, c.metric, unit: preferences.temperatureUnit))
                                    .font(.subheadline.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(color(delta, c.metric))
                            }
                        }
                        HStack {
                            Text(c.current.map { Fmt.trend($0, c.metric, unit: preferences.temperatureUnit) } ?? "No data")
                            Text("vs").foregroundStyle(.secondary)
                            Text(c.previous.map { Fmt.trend($0, c.metric, unit: preferences.temperatureUnit) } ?? "No data")
                            Spacer()
                            if c.currentCount > 1 || c.previousCount > 1 {
                                Text("\(c.currentCount) / \(c.previousCount) nights").foregroundStyle(.secondary)
                            }
                        }
                        .font(.caption.monospacedDigit())
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func color(_ delta: Double, _ metric: TrendMetric) -> Color {
        if metric.isClockTime || [.heartRate, .respiratoryRate, .wristTemperature, .oxygenSaturation, .heartRateVariability].contains(metric) { return .primary }
        let better = metric.lowerIsBetter ? delta < 0 : delta > 0
        return delta == 0 ? .secondary : (better ? .green : .orange)
    }
}
