import Foundation
import SwiftData
import SleepKit

/// All reads and writes of stored health data go through this actor, off the main thread.
/// It only hands out Sendable value types.
@ModelActor
actor SampleStore {
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([StoredSleepSample.self, StoredMetricSample.self, StoredRecordingSession.self, StoredSchedule.self, StoredTagLog.self, StoredWorkout.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    // MARK: Sleep samples

    func upsert(sleep samples: [SleepSample]) throws {
        for (index, sample) in samples.enumerated() {
            modelContext.insert(StoredSleepSample(sample))
            if index % 2000 == 1999 { try modelContext.save() }
        }
        try modelContext.save()
    }

    func deleteSleep(ids: [String]) throws {
        guard !ids.isEmpty else { return }
        for chunk in ids.chunked(500) {
            try modelContext.delete(model: StoredSleepSample.self, where: #Predicate { chunk.contains($0.uid) })
        }
        try modelContext.save()
    }

    func allSleepSamples() throws -> [SleepSample] {
        try modelContext.fetch(FetchDescriptor<StoredSleepSample>(sortBy: [SortDescriptor(\.start)])).compactMap(\.value)
    }

    // MARK: Metrics

    func upsert(metrics samples: [MetricSample]) throws {
        for (index, sample) in samples.enumerated() {
            modelContext.insert(StoredMetricSample(sample))
            if index % 5000 == 4999 { try modelContext.save() }
        }
        try modelContext.save()
    }

    func allMetricSamples() throws -> [MetricSample] {
        try modelContext.fetch(FetchDescriptor<StoredMetricSample>(sortBy: [SortDescriptor(\.start)])).compactMap(\.metric)
    }

    // MARK: Deletion

    func deleteAll(provenance: Provenance) throws {
        let raw = provenance.rawValue
        try modelContext.delete(model: StoredSleepSample.self, where: #Predicate { $0.provenanceRaw == raw })
        try modelContext.delete(model: StoredMetricSample.self, where: #Predicate { $0.provenanceRaw == raw })
        if provenance == .iPhoneEstimate {
            try modelContext.delete(model: StoredRecordingSession.self)
        }
        try modelContext.save()
    }

    func deleteEverything() throws {
        try modelContext.delete(model: StoredSleepSample.self)
        try modelContext.delete(model: StoredMetricSample.self)
        try modelContext.delete(model: StoredRecordingSession.self)
        try modelContext.delete(model: StoredSchedule.self)
        try modelContext.delete(model: StoredTagLog.self)
        try modelContext.delete(model: StoredWorkout.self)
        try modelContext.save()
    }

    func counts() throws -> (sleep: Int, metrics: Int, sessions: Int) {
        (try modelContext.fetchCount(FetchDescriptor<StoredSleepSample>()),
         try modelContext.fetchCount(FetchDescriptor<StoredMetricSample>()),
         try modelContext.fetchCount(FetchDescriptor<StoredRecordingSession>()))
    }

    // MARK: Schedule

    func loadSchedule() throws -> SleepSchedule? {
        var descriptor = FetchDescriptor<StoredSchedule>(predicate: #Predicate { $0.key == "main" })
        descriptor.fetchLimit = 1
        guard let stored = try modelContext.fetch(descriptor).first else { return nil }
        return try JSONDecoder().decode(SleepSchedule.self, from: stored.data)
    }

    func saveSchedule(_ schedule: SleepSchedule) throws {
        let data = try JSONEncoder().encode(schedule)
        modelContext.insert(StoredSchedule(key: "main", data: data))
        try modelContext.save()
    }

    // MARK: Tags and workouts

    func tagLogs() throws -> [NightID: Set<String>] {
        var result: [NightID: Set<String>] = [:]
        for log in try modelContext.fetch(FetchDescriptor<StoredTagLog>()) {
            result[NightID(wakeDay: log.wakeDay)] = Set(log.tags)
        }
        return result
    }

    func setTags(_ tags: Set<String>, for night: NightID) throws {
        let day = night.wakeDay
        try modelContext.delete(model: StoredTagLog.self, where: #Predicate { $0.wakeDay == day })
        if !tags.isEmpty { modelContext.insert(StoredTagLog(wakeDay: day, tags: tags.sorted())) }
        try modelContext.save()
    }

    func upsert(workouts: [WorkoutRecord]) throws {
        for w in workouts { modelContext.insert(StoredWorkout(w)) }
        try modelContext.save()
    }

    func allWorkouts() throws -> [WorkoutRecord] {
        try modelContext.fetch(FetchDescriptor<StoredWorkout>(sortBy: [SortDescriptor(\.start)])).map(\.value)
    }

    // MARK: Recording sessions

    func createSession(id: String, start: Date, usedMicrophone: Bool) throws {
        modelContext.insert(StoredRecordingSession(uid: id, start: start, usedMicrophone: usedMicrophone))
        try modelContext.save()
    }

    func appendEpochs(_ epochs: [MotionEpoch], toSession id: String) throws {
        guard let session = try session(id), !epochs.isEmpty else { return }
        var existing = (try? JSONDecoder().decode([MotionEpoch].self, from: session.epochsData)) ?? []
        existing.append(contentsOf: epochs)
        session.epochsData = try JSONEncoder().encode(existing)
        session.lastEpochAt = epochs.last.map { $0.start.addingTimeInterval(MotionSleepEstimator.epochLength) }
        try modelContext.save()
    }

    func finishSession(id: String, end: Date, state: RecordingState) throws {
        guard let session = try session(id) else { return }
        session.end = end
        session.stateRaw = state.rawValue
        try modelContext.save()
    }

    func deleteSession(id: String) throws {
        guard let session = try session(id) else { return }
        modelContext.delete(session)
        try modelContext.save()
    }

    func sessions() throws -> [RecordingSessionSnapshot] {
        try modelContext.fetch(FetchDescriptor<StoredRecordingSession>(sortBy: [SortDescriptor(\.start, order: .reverse)])).map { s in
            RecordingSessionSnapshot(
                id: s.uid, start: s.start, end: s.end,
                state: RecordingState(rawValue: s.stateRaw) ?? .interrupted,
                usedMicrophone: s.usedMicrophone,
                epochs: (try? JSONDecoder().decode([MotionEpoch].self, from: s.epochsData)) ?? [],
                lastEpochAt: s.lastEpochAt
            )
        }
    }

    private func session(_ id: String) throws -> StoredRecordingSession? {
        var descriptor = FetchDescriptor<StoredRecordingSession>(predicate: #Predicate { $0.uid == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}

extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
