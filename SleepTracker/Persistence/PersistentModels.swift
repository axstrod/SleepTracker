import Foundation
import SwiftData
import SleepKit

/// A stored sleep-analysis record. `uid` is the HealthKit UUID, the export-derived key,
/// or the recording-session key, so importing the same record twice replaces it.
@Model
final class StoredSleepSample {
    @Attribute(.unique) var uid: String
    var start: Date
    var end: Date
    var stageRaw: String
    var sourceName: String
    var sourceBundleID: String?
    var productType: String?
    var provenanceRaw: String
    var importedAt: Date

    init(_ sample: SleepSample) {
        uid = sample.id
        start = sample.start
        end = sample.end
        stageRaw = sample.stage.rawValue
        sourceName = sample.source.name
        sourceBundleID = sample.source.bundleIdentifier
        productType = sample.source.productType
        provenanceRaw = sample.source.provenance.rawValue
        importedAt = .now
    }

    var value: SleepSample? {
        guard let stage = SleepStage(rawValue: stageRaw), let provenance = Provenance(rawValue: provenanceRaw) else { return nil }
        return SleepSample(id: uid, start: start, end: end, stage: stage,
                           source: SourceInfo(name: sourceName, bundleIdentifier: sourceBundleID, productType: productType, provenance: provenance))
    }
}

/// A stored physiological measurement.
@Model
final class StoredMetricSample {
    @Attribute(.unique) var uid: String
    var kindRaw: String
    var start: Date
    var end: Date
    var value: Double
    var sourceName: String
    var sourceBundleID: String?
    var productType: String?
    var provenanceRaw: String

    init(_ sample: MetricSample) {
        uid = sample.id
        kindRaw = sample.kind.rawValue
        start = sample.start
        end = sample.end
        value = sample.value
        sourceName = sample.source.name
        sourceBundleID = sample.source.bundleIdentifier
        productType = sample.source.productType
        provenanceRaw = sample.source.provenance.rawValue
    }

    var metric: MetricSample? {
        guard let kind = MetricKind(rawValue: kindRaw), let provenance = Provenance(rawValue: provenanceRaw) else { return nil }
        return MetricSample(id: uid, kind: kind, start: start, end: end, value: value,
                            source: SourceInfo(name: sourceName, bundleIdentifier: sourceBundleID, productType: productType, provenance: provenance))
    }
}

/// An iPhone-only recording session. Epochs are appended every 30 seconds so an interrupted
/// session can be recovered up to its last saved epoch.
@Model
final class StoredRecordingSession {
    @Attribute(.unique) var uid: String
    var start: Date
    var end: Date?
    var stateRaw: String
    var usedMicrophone: Bool
    var epochsData: Data
    var lastEpochAt: Date?

    init(uid: String, start: Date, usedMicrophone: Bool) {
        self.uid = uid
        self.start = start
        self.stateRaw = RecordingState.recording.rawValue
        self.usedMicrophone = usedMicrophone
        self.epochsData = Data("[]".utf8)
    }
}

/// The user's sleep schedule, stored as JSON.
@Model
final class StoredSchedule {
    @Attribute(.unique) var key: String
    var data: Data

    init(key: String, data: Data) {
        self.key = key
        self.data = data
    }
}

/// Habit tags logged for one night, keyed by the night's wake day.
@Model
final class StoredTagLog {
    @Attribute(.unique) var wakeDay: Date
    var tags: [String]

    init(wakeDay: Date, tags: [String]) {
        self.wakeDay = wakeDay
        self.tags = tags
    }
}

/// A workout from Apple Health (live or export), used for automatic tags.
@Model
final class StoredWorkout {
    @Attribute(.unique) var uid: String
    var start: Date
    var end: Date
    var activity: String
    var sourceName: String

    init(_ w: WorkoutRecord) {
        uid = w.id
        start = w.start
        end = w.end
        activity = w.activity
        sourceName = w.sourceName
    }

    var value: WorkoutRecord { WorkoutRecord(id: uid, start: start, end: end, activity: activity, sourceName: sourceName) }
}

enum RecordingState: String, Codable, Sendable {
    case recording, finished, interrupted
}

/// A Sendable snapshot of a recording session.
struct RecordingSessionSnapshot: Sendable, Identifiable, Hashable {
    let id: String
    let start: Date
    let end: Date?
    let state: RecordingState
    let usedMicrophone: Bool
    let epochs: [MotionEpoch]
    let lastEpochAt: Date?
}
