import SleepKit
import SwiftUI

/// Overnight physiological measurements for the selected night.
struct VitalsView: View {
    @Environment(SleepDataStore.self) private var store
    @Environment(NightSelection.self) private var selection
    @Environment(AppPreferences.self) private var preferences

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if preferences.dataMode == .iPhoneOnly {
                        Card(title: "Not available in iPhone Only mode", symbol: "iphone.slash", tint: .secondary) {
                            Text("Heart rate, respiratory rate, wrist temperature, blood oxygen and heart rate variability are measured by sensors worn on the body. An iPhone lying on the bed can't measure them, and this app won't estimate them. The iPhone camera method needs a fingertip on the lens, so it can't work while you sleep.")
                                .font(.subheadline)
                            Text("If your watch saves these to Apple Health, switch to Apple Health mode in Settings.").font(.footnote).foregroundStyle(.secondary)
                        }
                    } else if let record = selection.record(in: store) {
                        let previous = store.previousRecord(before: record.id)
                        NightNavigator(record: record)
                        VitalsOverviewCard(record: record)
                        HeartRateChart(record: record, previous: previous)
                        RespiratoryRateCard(record: record, previous: previous)
                        WristTemperatureCard(record: record, previous: previous)
                        BloodOxygenCard(record: record, previous: previous)
                        VitalCard(kind: .heartRateVariability, record: record, previous: previous, unavailableReason: nil) {
                            if let s = record.vitals[.heartRateVariability], s.sampleCount > 1 { MetricNightChart(summary: s, night: record.night) }
                        }
                        VitalCard(kind: .breathingDisturbances, record: record, previous: previous,
                                  unavailableReason: "No breathing-disturbance values were recorded. Apple Watch Series 9 or later and Ultra 2 or later record them. Shown for information only, not as a diagnosis.") {
                            EmptyView()
                        }
                        Text("Vitals are shown for general wellness information. They are not medical measurements and the app doesn't diagnose conditions.")
                            .font(.caption2).foregroundStyle(.secondary)
                    } else {
                        EmptyStateView()
                    }
                }
                .padding()
            }
            .screenBackground()
            .navigationTitle("Vitals")
        }
    }
}

/// A compact grid of every metric with an availability marker, similar in spirit to a vitals summary.
struct VitalsOverviewCard: View {
    let record: NightRecord
    @Environment(AppPreferences.self) private var preferences
    private let kinds: [MetricKind] = [.heartRate, .respiratoryRate, .wristTemperature, .oxygenSaturation]

    var body: some View {
        Card(title: "Overnight Summary", symbol: "waveform.path.ecg.rectangle") {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(kinds, id: \.self) { kind in
                    VStack(alignment: .leading, spacing: 4) {
                        Label(kind.displayName, systemImage: Theme.symbol(for: kind))
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.color(for: kind))
                        if let summary = record.vitals[kind] {
                            Text(kind == .wristTemperature
                                 ? (record.wristTemperatureDeviation.map { Fmt.temperature($0, unit: preferences.temperatureUnit, deviation: true) } ?? Fmt.metric(summary.average, kind, unit: preferences.temperatureUnit))
                                 : Fmt.metric(summary.average, kind, unit: preferences.temperatureUnit))
                                .font(.headline.monospacedDigit())
                            Text(record.isOutlier(kind) ? "Outside typical range" : (record.typicalRanges[kind] == nil ? "Building typical range" : "Typical"))
                                .font(.caption2).foregroundStyle(record.isOutlier(kind) ? .orange : .secondary)
                        } else {
                            Text("No data").font(.headline).foregroundStyle(.secondary)
                            Text("Not recorded").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Theme.color(for: kind).opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityElement(children: .combine)
                }
            }
            let outliers = kinds.filter(record.isOutlier).count
            if outliers >= 2 {
                Text("\(outliers) measurements were outside your typical range last night. Changes like this can follow alcohol, illness, travel, medication or a hard workout.")
                    .font(.footnote)
            }
        }
    }
}
