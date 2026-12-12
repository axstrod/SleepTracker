import Foundation
import Observation
import SleepKit

/// The app's single source of truth for analysed sleep data.
/// Raw records live in `SampleStore`; this object builds nights, scores, vitals and insights from them
/// for the active mode and publishes the results to the UI.
@MainActor
@Observable
final class SleepDataStore {
    enum LoadState: Equatable {
        case idle, loading, loaded
        case failed(String)
    }

    private(set) var records: [NightRecord] = []
    private(set) var insights: [SleepInsight] = []
    private(set) var schedule: SleepSchedule = .default
    private(set) var loadState: LoadState = .idle
    private(set) var healthStatus: HealthAccessStatus = .notRequested
    private(set) var isSyncing = false
    private(set) var syncMessage: String?
    private(set) var lastSync: Date? = SyncState.lastSync
    private(set) var backgroundDeliveryEnabled = false
    /// All sleep sources seen in the active mode, for the source picker.
    private(set) var availableSources: [SourceInfo] = []
    private(set) var storedCounts: (sleep: Int, metrics: Int, sessions: Int) = (0, 0, 0)
    /// Habit tags per night: what the user logged plus automatic workout tags.
    private(set) var tagsByNight: [NightID: Set<String>] = [:]
    /// Only the tags the user logged (editable).
    private(set) var manualTags: [NightID: Set<String>] = [:]
    private(set) var correlations: [HabitCorrelation] = []
    /// Sound monitored by the iPhone, per night (any mode).
    private(set) var soundReports: [NightID: SoundReport] = [:]

    let preferences: AppPreferences
    let sampleStore: SampleStore
    let health: HealthKitManager
    private var observing = false

    init(preferences: AppPreferences, sampleStore: SampleStore, health: HealthKitManager = HealthKitManager()) {
        self.preferences = preferences
        self.sampleStore = sampleStore
        self.health = health
    }

    var calendar: Calendar { .current }
    var latest: NightRecord? { records.last }

    func record(for id: NightID) -> NightRecord? { records.first { $0.id == id } }

    func previousRecord(before id: NightID) -> NightRecord? { records.last { $0.id < id } }

    // MARK: Loading and analysis

    /// Re-reads stored records and recomputes every derived value.
    func reload() async {
        if records.isEmpty { loadState = .loading }
        do {
            if let stored = try await sampleStore.loadSchedule() { schedule = stored }
            let sleep = try await sampleStore.allSleepSamples()
            let metrics = try await sampleStore.allMetricSamples()
            storedCounts = try await sampleStore.counts()

            let mode = preferences.dataMode
            let modeSleep = sleep.filter { mode.includes($0.source.provenance) }
            let modeMetrics = metrics.filter { mode.includes($0.source.provenance) }
            availableSources = Array(Set(modeSleep.filter { $0.stage.isAsleep }.map(\.source)))
                .sorted { $0.name < $1.name }

            var configuration = AnalysisConfiguration(calendar: calendar)
            configuration.minimumAwakeningDuration = preferences.minimumAwakeningMinutes * 60
            configuration.sourcePreference = preferences.preferredSourceKey.map { [$0] } ?? []
            let schedule = self.schedule
            let today = Date()

            let manual = try await sampleStore.tagLogs()
            let workouts = try await sampleStore.allWorkouts()
            let sessions = try await sampleStore.sessions()
            let tags = preferences.allTags
            var combined = manual
            for w in workouts {
                let auto = w.tags(calendar: configuration.calendar)
                combined[auto.night, default: []].formUnion(auto.tags)
            }
            let tagsByNight = combined

            let (records, insights, correlations, sounds) = await Task.detached(priority: .userInitiated) {
                let records = SleepHistoryBuilder(configuration: configuration)
                    .build(sleepSamples: modeSleep, metricSamples: modeMetrics, schedule: schedule)
                let insights = InsightEngine(calendar: configuration.calendar)
                    .insights(records: records, schedule: schedule, today: today)
                let correlations = HabitCorrelationEngine(calendar: configuration.calendar)
                    .correlations(records: records, tagsByNight: tagsByNight, tags: tags)
                var sounds: [NightID: SoundReport] = [:]
                for session in sessions {
                    guard let report = SoundReport.make(epochs: session.epochs) else { continue }
                    let mid = report.window.start.addingTimeInterval(report.window.duration / 2)
                    let id = NightID.containing(mid, calendar: configuration.calendar)
                    if (sounds[id]?.window.duration ?? 0) < report.window.duration { sounds[id] = report }
                }
                return (records, insights, correlations, sounds)
            }.value
            self.records = records
            self.insights = insights
            self.correlations = correlations
            self.soundReports = sounds
            self.manualTags = manual
            self.tagsByNight = tagsByNight
            loadState = .loaded
        } catch {
            loadState = .failed(error.localizedDescription)
        }
    }

    // MARK: Apple Health (Mode B)

    func refreshHealthStatus() async {
        healthStatus = await health.currentStatus()
    }

    func connectAppleHealth() async {
        healthStatus = await health.requestAuthorization()
        if healthStatus == .requested {
            startObservingHealth()
            await syncHealthKit()
        }
    }

    /// Starts listening for new sleep records (and enables background delivery when the entitlement allows).
    func startObservingHealth() {
        guard !observing, health.isHealthDataAvailable else { return }
        observing = true
        health.observeSleepChanges { [weak self] in
            await self?.syncHealthKit()
        }
        Task { backgroundDeliveryEnabled = await health.enableBackgroundDelivery() }
    }

    /// Pulls new and deleted sleep records, then overnight metrics for nights not fetched yet
    /// (and always the latest three nights, because watch data can arrive late).
    func syncHealthKit() async {
        guard healthStatus == .requested, !isSyncing else { return }
        isSyncing = true
        syncMessage = "Reading sleep records…"
        defer { isSyncing = false }
        do {
            let changes = try await health.sleepChanges(since: SyncState.sleepAnchor)
            try await sampleStore.upsert(sleep: changes.added)
            try await sampleStore.deleteSleep(ids: changes.deletedIDs)
            if let anchor = changes.newAnchor { SyncState.sleepAnchor = anchor }

            let sleep = try await sampleStore.allSleepSamples().filter { $0.source.provenance == .healthKit }
            let nights = SleepAnalysisEngine(configuration: AnalysisConfiguration(calendar: calendar)).nights(from: sleep)
            var fetched = SyncState.metricNightsFetched
            let recentCutoff = calendar.date(byAdding: .day, value: -3, to: .now) ?? .now
            let yearAgo = calendar.date(byAdding: .day, value: -400, to: .now) ?? .now
            let pending = nights.filter { night in
                night.id.wakeDay >= yearAgo &&
                (!fetched.contains(night.id.wakeDay.timeIntervalSinceReferenceDate) || night.id.wakeDay >= recentCutoff)
            }
            for (index, night) in pending.enumerated() {
                syncMessage = "Reading overnight vitals (\(index + 1) of \(pending.count))…"
                let window = DateInterval(start: night.sleepOnset.addingTimeInterval(-2 * 3600), end: night.finalWake.addingTimeInterval(2 * 3600))
                let metrics = await health.overnightMetrics(in: window)
                try await sampleStore.upsert(metrics: metrics)
                fetched.insert(night.id.wakeDay.timeIntervalSinceReferenceDate)
                if index % 20 == 19 { SyncState.metricNightsFetched = fetched }
            }
            SyncState.metricNightsFetched = fetched

            syncMessage = "Reading workouts…"
            let workoutStart = SyncState.workoutsSyncedUntil?.addingTimeInterval(-2 * 86_400)
                ?? calendar.date(byAdding: .day, value: -400, to: .now) ?? .now
            if let workouts = try? await health.workouts(in: DateInterval(start: workoutStart, end: .now)) {
                try await sampleStore.upsert(workouts: workouts)
                SyncState.workoutsSyncedUntil = .now
            }
            SyncState.lastSync = .now
            lastSync = .now
            syncMessage = changes.added.isEmpty && pending.isEmpty ? "Up to date" : "Synced \(changes.added.count) new sleep records"
        } catch {
            syncMessage = "Sync failed: \(error.localizedDescription)"
        }
        await reload()
    }

    // MARK: Health export import

    func importHealthExport(_ result: HealthExportResult) async throws {
        try await sampleStore.upsert(sleep: result.sleepSamples)
        try await sampleStore.upsert(metrics: result.metricSamples)
        try await sampleStore.upsert(workouts: result.workouts)
        await reload()
    }

    // MARK: Tags

    func setTags(_ tags: Set<String>, for night: NightID) async {
        try? await sampleStore.setTags(tags, for: night)
        await reload()
    }

    /// The night a tag logged now belongs to: tonight's sleep (tomorrow's wake day) after noon, otherwise last night.
    var currentTaggingNight: NightID {
        NightID.containing(.now, calendar: calendar)
    }

    // MARK: Schedule

    func updateSchedule(_ newSchedule: SleepSchedule) async throws {
        schedule = newSchedule
        try await sampleStore.saveSchedule(newSchedule)
        await reload()
    }

    // MARK: Deletion

    func deleteData(_ provenance: Provenance) async throws {
        try await sampleStore.deleteAll(provenance: provenance)
        if provenance == .healthKit { SyncState.reset(); lastSync = nil }
        await reload()
    }

    func deleteEverything() async throws {
        try await sampleStore.deleteEverything()
        SyncState.reset()
        lastSync = nil
        schedule = .default
        await reload()
    }
}
