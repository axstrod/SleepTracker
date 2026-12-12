import Observation
import SleepKit

/// The night shown on the Sleep and Vitals tabs. Nil means "the latest night".
@MainActor
@Observable
final class NightSelection {
    var selectedID: NightID?

    func record(in store: SleepDataStore) -> NightRecord? {
        if let selectedID, let record = store.record(for: selectedID) { return record }
        return store.latest
    }

    func step(_ offset: Int, in store: SleepDataStore) {
        guard let current = record(in: store), let index = store.records.firstIndex(where: { $0.id == current.id }) else { return }
        let next = index + offset
        guard store.records.indices.contains(next) else { return }
        selectedID = store.records[next].id
    }

    func canStep(_ offset: Int, in store: SleepDataStore) -> Bool {
        guard let current = record(in: store), let index = store.records.firstIndex(where: { $0.id == current.id }) else { return false }
        return store.records.indices.contains(index + offset)
    }
}
