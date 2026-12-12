import Foundation
import HealthKit
import SleepKit

/// What the app knows about its HealthKit access. HealthKit never tells an app whether read access was
/// granted (to protect privacy), so after the prompt the honest state is "requested".
enum HealthAccessStatus: Equatable, Sendable {
    /// HealthKit does not exist on this device.
    case unavailable
    /// The installed app was signed without the HealthKit entitlement (common when sideloading with a free Apple ID).
    case missingEntitlement
    /// The permission sheet has not been shown yet.
    case notRequested
    /// The permission sheet was shown. Access to each type is unknown to the app.
    case requested
    case failed(String)
}

/// Everything that talks to HealthKit: availability, authorization, reading sleep records and overnight
/// metrics, incremental sync with anchors, and background delivery.
final class HealthKitManager: @unchecked Sendable {
    // HKHealthStore is thread-safe; this class holds no other mutable state.
    private let store = HKHealthStore()

    var isHealthDataAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    // MARK: Authorization

    func currentStatus() async -> HealthAccessStatus {
        guard isHealthDataAvailable else { return .unavailable }
        do {
            let status = try await store.statusForAuthorizationRequest(toShare: [], read: HealthKitMapping.readTypes)
            switch status {
            case .shouldRequest: return .notRequested
            case .unnecessary: return .requested
            case .unknown: return .notRequested
            @unknown default: return .notRequested
            }
        } catch {
            return Self.classify(error)
        }
    }

    /// Shows the Health permission sheet. Returns the resulting status.
    func requestAuthorization() async -> HealthAccessStatus {
        guard isHealthDataAvailable else { return .unavailable }
        do {
            try await store.requestAuthorization(toShare: [], read: HealthKitMapping.readTypes)
            return .requested
        } catch {
            return Self.classify(error)
        }
    }

    static func classify(_ error: Error) -> HealthAccessStatus {
        let message = (error as NSError).localizedDescription
        if message.localizedCaseInsensitiveContains("entitlement") { return .missingEntitlement }
        if let hkError = error as? HKError, hkError.code == .errorHealthDataUnavailable { return .unavailable }
        return .failed(message)
    }

    // MARK: Reading

    struct SleepChanges: Sendable {
        let added: [SleepSample]
        let deletedIDs: [String]
        let newAnchor: Data?
    }

    /// New and deleted sleep records since `anchor` (all records when the anchor is nil).
    func sleepChanges(since anchorData: Data?) async throws -> SleepChanges {
        let anchor = anchorData.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0) }
        let descriptor = HKAnchoredObjectQueryDescriptor(
            predicates: [.categorySample(type: HealthKitMapping.sleepType)],
            anchor: anchor
        )
        let result = try await descriptor.result(for: store)
        let added = result.addedSamples.compactMap(HealthKitMapping.sleepSample(from:))
        let deleted = result.deletedObjects.map { $0.uuid.uuidString }
        let newAnchor = try? NSKeyedArchiver.archivedData(withRootObject: result.newAnchor, requiringSecureCoding: true)
        return SleepChanges(added: added, deletedIDs: deleted, newAnchor: newAnchor)
    }

    /// Samples of one metric that overlap the interval.
    func metricSamples(_ kind: MetricKind, in interval: DateInterval) async throws -> [MetricSample] {
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: [])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HealthKitMapping.quantityType(for: kind), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let samples = try await descriptor.result(for: store)
        return samples.map { HealthKitMapping.metricSample(from: $0, kind: kind) }
    }

    /// All metrics for one night's window. Types with no data or no permission return nothing.
    func overnightMetrics(in interval: DateInterval) async -> [MetricSample] {
        var all: [MetricSample] = []
        for kind in MetricKind.allCases {
            if let samples = try? await metricSamples(kind, in: interval) { all += samples }
        }
        return all
    }

    /// Workouts that ended inside the interval (for automatic habit tags).
    func workouts(in interval: DateInterval) async throws -> [WorkoutRecord] {
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: [])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        return try await descriptor.result(for: store).map(HealthKitMapping.workout(from:))
    }

    // MARK: Updates

    /// Asks HealthKit to wake the app when new sleep records arrive. Needs the background-delivery
    /// entitlement; returns false (and the app syncs on launch instead) when it is missing.
    func enableBackgroundDelivery() async -> Bool {
        do {
            try await store.enableBackgroundDelivery(for: HealthKitMapping.sleepType, frequency: .hourly)
            return true
        } catch {
            return false
        }
    }

    /// Calls `onChange` whenever sleep records change while the app is running (or woken by background delivery).
    func observeSleepChanges(_ onChange: @escaping @Sendable () async -> Void) {
        let query = HKObserverQuery(sampleType: HealthKitMapping.sleepType, predicate: nil) { _, completion, error in
            let done = CompletionBox(completion)
            guard error == nil else { done.call(); return }
            Task {
                await onChange()
                done.call()
            }
        }
        store.execute(query)
    }
}

/// Carries HealthKit's completion handler into a Task. HealthKit allows calling it from any thread.
private final class CompletionBox: @unchecked Sendable {
    private let handler: () -> Void
    init(_ handler: @escaping () -> Void) { self.handler = handler }
    func call() { handler() }
}
