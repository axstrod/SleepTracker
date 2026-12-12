import SleepKit
import SwiftUI

/// Time asleep, time in bed, onset, final wake and efficiency, each with its availability.
struct SleepDurationCard: View {
    let record: NightRecord

    var body: some View {
        let night = record.night
        Card(title: "Sleep Duration", symbol: "bed.double.fill") {
            if night.isEstimated { Badge(text: "Estimated", color: .orange) }
        } content: {
            HStack(alignment: .firstTextBaseline) {
                Text(Fmt.duration(night.totalSleep)).font(.system(.largeTitle, design: .rounded).bold())
                Spacer()
                GoalPill(record: record)
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    Stat(label: "Fell asleep", value: Fmt.time(night.sleepOnset))
                    Stat(label: "Woke up", value: Fmt.time(night.finalWake))
                }
                GridRow {
                    Stat(label: "Time in bed", value: night.timeInBed.map(Fmt.duration) ?? "Not recorded")
                    Stat(label: "Efficiency", value: night.efficiency.map(Fmt.percent) ?? "Needs in-bed data")
                }
                GridRow {
                    Stat(label: "Awakenings", value: "\(night.awakenings)")
                    Stat(label: "Awake after sleep onset", value: Fmt.duration(night.awakeDuringSleep))
                }
            }
            SourceFooter(sources: [night.primarySource], timestamp: night.finalWake, note: night.otherSources.isEmpty ? nil : "Also recorded by \(night.otherSources.map(\.name).joined(separator: ", ")); not combined to avoid double counting.")
        }
    }
}

struct GoalPill: View {
    let record: NightRecord
    var body: some View {
        let met = record.metGoal
        Label(met ? "Goal met" : "\(Fmt.shortDuration(record.goal - record.night.totalSleep)) under goal",
              systemImage: met ? "checkmark.circle.fill" : "target")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background((met ? Color.green : Color.orange).opacity(0.15), in: Capsule())
            .foregroundStyle(met ? .green : .orange)
    }
}

struct Stat: View {
    let label: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }
}

/// Shows where a value came from and when, as the spec requires for every metric.
struct SourceFooter: View {
    let sources: [SourceInfo]
    var timestamp: Date?
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: sources.contains { $0.provenance == .iPhoneEstimate } ? "iphone" : (sources.contains(where: \.isAppleWatch) ? "applewatch" : "heart.text.square"))
                Text(sources.map(\.name).joined(separator: ", "))
                if let provenance = sources.first?.provenance { Text("· \(provenance.displayName)") }
            }
            if let timestamp {
                Text("Recorded \(timestamp.formatted(date: .abbreviated, time: .shortened))")
            }
            if let note { Text(note) }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
}
