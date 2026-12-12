import SleepKit
import SwiftUI

/// Main dashboard: score, last night's sleep, stages, heart rate, respiratory rate, schedule adherence,
/// weekly average and insights.
struct OverviewView: View {
    @Binding var tab: RootView.AppTab
    @Environment(SleepDataStore.self) private var store
    @Environment(AppPreferences.self) private var preferences
    @Environment(SleepSessionRecorder.self) private var recorder
    @Environment(NightSelection.self) private var selection
    @State private var selectedStage: SleepStage?
    @State private var showingRecorderSetup = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    statusBanner
                    ForEach(recorder.interruptedSessions) { session in
                        InterruptedSessionBanner(session: session)
                    }
                    if let record = store.latest {
                        content(record)
                    } else if store.loadState == .loading {
                        ProgressView("Analysing sleep…").padding(40)
                    } else if case .failed(let message) = store.loadState {
                        ContentUnavailableView("Couldn't load data", systemImage: "exclamationmark.triangle", description: Text(message))
                    } else {
                        EmptyStateView()
                    }
                }
                .padding()
            }
            .screenBackground()
            .navigationTitle("Overview")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { ModeBadge() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingRecorderSetup = true } label: { Label("Start Sleep Session", systemImage: "bed.double.circle.fill") }
                }
            }
            .refreshable { await refresh() }
            .sheet(isPresented: $showingRecorderSetup) { RecordingSetupView() }
        }
    }

    @ViewBuilder
    private func content(_ record: NightRecord) -> some View {
        let previous = store.previousRecord(before: record.id)
        HStack {
            VStack(alignment: .leading) {
                Text(Fmt.dayTitle(record.id)).font(.title2.bold())
                Text("\(Fmt.time(record.night.sleepOnset)) – \(Fmt.time(record.night.finalWake))").foregroundStyle(.secondary)
            }
            Spacer()
        }
        SleepScoreCard(record: record, previous: previous)

        Card(title: "Sleep Stages", symbol: "chart.bar.xaxis") {
            Button("Details") { selection.selectedID = record.id; tab = .sleep }.font(.subheadline)
        } content: {
            SleepStageTimeline(night: record.night, selectedStage: $selectedStage, compact: true)
            SleepStageBreakdown(night: record.night, selectedStage: $selectedStage)
        }

        SleepDurationCard(record: record)

        if preferences.dataMode == .appleHealth {
            HeartRateChart(record: record, previous: previous)
            RespiratoryRateCard(record: record, previous: previous)
        } else {
            Card(title: "Overnight Vitals", symbol: "waveform.path.ecg") {
                UnavailableMetric(reason: "Heart rate, respiratory rate, blood oxygen and wrist temperature need a wearable. An iPhone can't measure them while you sleep. Switch to Apple Health mode if you have a watch that saves them.")
            }
        }

        if let sound = store.soundReports[record.id] {
            SoundCard(report: sound, night: record.night)
        }

        AdherenceCard()
        WeeklyAverageCard()
        HabitTagsCard(night: store.currentTaggingNight,
                      title: store.currentTaggingNight == record.id ? "Last night's tags" : "Tonight's tags",
                      subtitle: "Log anything that might affect your sleep.")

        if !store.insights.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Insights").font(.title3.bold())
                ForEach(store.insights) { SleepInsightCard(insight: $0) }
            }
        }
    }

    @ViewBuilder private var statusBanner: some View {
        if store.isSyncing, let message = store.syncMessage {
            HStack { ProgressView(); Text(message).font(.footnote) }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func refresh() async {
        if preferences.dataMode == .appleHealth && store.healthStatus == .requested {
            await store.syncHealthKit()
        } else {
            await store.reload()
        }
    }
}

struct ModeBadge: View {
    @Environment(AppPreferences.self) private var preferences
    var body: some View {
        Label(preferences.dataMode.title, systemImage: preferences.dataMode.symbol)
            .font(.caption.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Theme.accent.opacity(0.15), in: Capsule())
            .foregroundStyle(Theme.accent)
            .accessibilityLabel("Mode: \(preferences.dataMode.title)")
    }
}

/// Scheduled vs actual for the last 7 nights.
struct AdherenceCard: View {
    @Environment(SleepDataStore.self) private var store

    var body: some View {
        let recent = store.records.suffix(7)
        let scheduled = recent.compactMap(\.adherence)
        Card(title: "Schedule", symbol: "alarm.fill") {
            if scheduled.isEmpty {
                Text("Set a sleep schedule to see how closely you follow it.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                let onTime = scheduled.filter(\.onSchedule).count
                HStack(alignment: .firstTextBaseline) {
                    Text("\(onTime) of \(scheduled.count)").font(.system(.title, design: .rounded).bold())
                    Text("nights on schedule").foregroundStyle(.secondary)
                }
                let bedAvg = scheduled.map(\.bedtimeDeviation).reduce(0, +) / Double(scheduled.count)
                let wakeAvg = scheduled.map(\.wakeDeviation).reduce(0, +) / Double(scheduled.count)
                HStack {
                    Stat(label: "Avg. sleep onset", value: deviationText(bedAvg))
                    Spacer()
                    Stat(label: "Avg. wake-up", value: deviationText(wakeAvg))
                }
                Text("Within ±\(Int(store.schedule.adherenceTolerance / 60)) min of the plan counts as on schedule. Uses the last 7 recorded nights.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func deviationText(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if abs(minutes) < 1 { return "On time" }
        return "\(abs(minutes)) min \(minutes > 0 ? "late" : "early")"
    }
}

/// 7-day average with comparison to the week before.
struct WeeklyAverageCard: View {
    @Environment(SleepDataStore.self) private var store
    @Environment(AppPreferences.self) private var preferences

    var body: some View {
        let engine = TrendEngine(calendar: .current)
        let duration = engine.weekComparison(.totalSleep, records: store.records, today: .now)
        let score = engine.weekComparison(.score, records: store.records, today: .now)
        let points = engine.series(.totalSleep, records: store.records, range: .week, endingAt: .now)
        Card(title: "Weekly Average", symbol: "calendar") {
            if let avg = duration.current {
                HStack(alignment: .firstTextBaseline) {
                    Text(Fmt.duration(avg * 3600)).font(.system(.title, design: .rounded).bold())
                    if let delta = duration.delta {
                        Text("\(Fmt.delta(delta, .totalSleep, unit: preferences.temperatureUnit)) vs previous week").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if let s = score.current {
                    Text("Average score \(Int(s.rounded()))").font(.subheadline).foregroundStyle(.secondary)
                }
                SleepTrendChart(metric: .totalSleep, points: points, range: .week, goalHours: store.schedule.sleepGoal / 3600)
                    .frame(height: 260)
                Text("\(duration.currentCount) nights recorded in the last 7 days").font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("No nights recorded in the last 7 days.").foregroundStyle(.secondary)
            }
        }
    }
}

struct InterruptedSessionBanner: View {
    let session: RecordingSessionSnapshot
    @Environment(SleepSessionRecorder.self) private var recorder

    var body: some View {
        Card(title: "Recording was interrupted", symbol: "exclamationmark.triangle.fill", tint: .orange) {
            Text("A session started \(session.start.formatted(date: .abbreviated, time: .shortened)) stopped unexpectedly\(session.lastEpochAt.map { " at \(Fmt.time($0))" } ?? ""). You can save what was recorded up to then, or discard it.")
                .font(.subheadline)
            HStack {
                Button("Save partial session") { Task { await recorder.recover(session) } }.buttonStyle(.borderedProminent)
                Button("Discard", role: .destructive) { Task { await recorder.discardInterrupted(session) } }.buttonStyle(.bordered)
            }
        }
    }
}
