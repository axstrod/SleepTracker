import SleepKit
import SwiftUI

/// Detailed nightly record: date picker, hypnogram, stage breakdown and every derived value.
struct SleepView: View {
    @Environment(SleepDataStore.self) private var store
    @Environment(NightSelection.self) private var selection
    @State private var selectedStage: SleepStage?
    @State private var showingHistory = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let record = selection.record(in: store) {
                        NightNavigator(record: record)
                        Card(title: "Sleep Stages", symbol: "chart.bar.xaxis") {
                            SleepStageTimeline(night: record.night, selectedStage: $selectedStage)
                            Text("Tap a stage below to highlight it. Drag across the chart to see each period.")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Card(title: "Stage Breakdown", symbol: "list.bullet") {
                            SleepStageBreakdown(night: record.night, selectedStage: $selectedStage)
                        }
                        SleepDurationCard(record: record)
                        if let sound = store.soundReports[record.id] {
                            SoundCard(report: sound, night: record.night)
                        }
                        HabitTagsCard(night: record.id)
                        NightDetailsCard(record: record)
                        SegmentListCard(night: record.night)
                    } else {
                        EmptyStateView()
                    }
                }
                .padding()
            }
            .screenBackground()
            .navigationTitle("Sleep")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingHistory = true } label: { Label("All Nights", systemImage: "calendar") }
                        .disabled(store.records.isEmpty)
                }
            }
            .sheet(isPresented: $showingHistory) { NightHistoryList() }
            .onChange(of: selection.selectedID) { _, _ in selectedStage = nil }
        }
    }
}

/// Previous / next night controls.
struct NightNavigator: View {
    let record: NightRecord
    @Environment(SleepDataStore.self) private var store
    @Environment(NightSelection.self) private var selection

    var body: some View {
        HStack {
            Button { selection.step(-1, in: store) } label: { Image(systemName: "chevron.left").padding(8) }
                .disabled(!selection.canStep(-1, in: store))
                .accessibilityLabel("Previous night")
            Spacer()
            VStack(spacing: 2) {
                Text(Fmt.dayTitle(record.id)).font(.headline)
                Text("Night ending \(record.id.wakeDay.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { selection.step(1, in: store) } label: { Image(systemName: "chevron.right").padding(8) }
                .disabled(!selection.canStep(1, in: store))
                .accessibilityLabel("Next night")
        }
        .padding(.horizontal, 4)
    }
}

struct NightDetailsCard: View {
    let record: NightRecord

    var body: some View {
        let night = record.night
        Card(title: "Details", symbol: "info.circle") {
            VStack(spacing: 8) {
                row("Sleep onset", Fmt.time(night.sleepOnset))
                row("Final wake", Fmt.time(night.finalWake))
                row("Time asleep", Fmt.duration(night.totalSleep))
                row("Time in bed", night.timeInBed.map(Fmt.duration) ?? "Not recorded")
                row("Sleep efficiency", night.efficiency.map(Fmt.percent) ?? "Needs in-bed data")
                row("Sleep continuity", Fmt.percent(night.continuity))
                row("Awakenings (≥ 1 min)", "\(night.awakenings)")
                row("Awake after falling asleep", Fmt.duration(night.awakeDuringSleep))
                row("All awake time recorded", Fmt.duration(night.totalAwakeRecorded))
                if let a = record.adherence {
                    row("Planned bedtime", Fmt.time(a.plannedBedtime))
                    row("Planned wake-up", Fmt.time(a.plannedWake))
                }
                row("Sleep goal", record.metGoal ? "Met" : "Not met (\(Fmt.duration(record.goal)))")
            }
            Text("Efficiency = time asleep ÷ time in bed. Continuity = time asleep ÷ time from falling asleep to final wake.")
                .font(.caption2).foregroundStyle(.secondary)
            SourceFooter(sources: [night.primarySource] + night.otherSources, timestamp: night.finalWake)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

/// Every period in the night, in order.
struct SegmentListCard: View {
    let night: SleepNight
    @State private var expanded = false

    var body: some View {
        Card(title: "Timeline", symbol: "clock") {
            DisclosureGroup("\(night.segments.count) periods", isExpanded: $expanded) {
                VStack(spacing: 6) {
                    ForEach(night.segments) { s in
                        HStack {
                            Circle().fill(Theme.color(for: s.stage)).frame(width: 8, height: 8)
                            Text(s.stage == .asleepUnspecified && night.isEstimated ? "Asleep (est.)" : s.stage.displayName)
                            Spacer()
                            Text("\(Fmt.time(s.start)) – \(Fmt.time(s.end))").monospacedDigit().foregroundStyle(.secondary)
                            Text(Fmt.shortDuration(s.duration)).monospacedDigit().frame(width: 60, alignment: .trailing)
                        }
                        .font(.caption)
                    }
                }
                .padding(.top, 6)
            }
            .font(.subheadline)
        }
    }
}

/// Every recorded night, newest first, to jump to any date.
struct NightHistoryList: View {
    @Environment(SleepDataStore.self) private var store
    @Environment(NightSelection.self) private var selection
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(store.records.reversed()) { record in
                Button {
                    selection.selectedID = record.id
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(record.id.wakeDay.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()))
                            Text("\(Fmt.duration(record.night.totalSleep)) · \(record.night.primarySource.name)").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let score = record.score {
                            Text("\(score.total)").font(.headline.monospacedDigit()).foregroundStyle(Theme.color(for: score.band))
                        }
                    }
                }
                .foregroundStyle(.primary)
            }
            .navigationTitle("All Nights")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
