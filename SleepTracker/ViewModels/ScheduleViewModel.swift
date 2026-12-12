import Foundation
import Observation
import SleepKit

/// Holds an editable copy of the schedule and applies it (storage, reminders, alarms) on save.
@MainActor
@Observable
final class ScheduleViewModel {
    var draft: SleepSchedule = .default
    private(set) var statusMessage: String?
    private(set) var isSaving = false

    func load(from store: SleepDataStore) { draft = store.schedule }

    func hasChanges(comparedTo store: SleepDataStore) -> Bool { draft != store.schedule }

    func save(to store: SleepDataStore) async {
        isSaving = true
        defer { isSaving = false }
        var messages: [String] = []
        do {
            try await store.updateSchedule(draft)
        } catch {
            statusMessage = "Couldn't save the schedule: \(error.localizedDescription)"
            return
        }
        if !(await NotificationScheduler.apply(draft)) {
            messages.append("Reminders are off because notifications aren't allowed. Turn them on in Settings › Notifications.")
        }
        do {
            try await WakeAlarmScheduler.apply(draft)
        } catch {
            messages.append("Alarms: \(error.localizedDescription)")
        }
        statusMessage = messages.isEmpty ? "Schedule saved" : messages.joined(separator: "\n")
    }

    /// Applies one day's times to every day.
    func copyToAllDays(from day: DaySchedule) {
        for i in draft.days.indices {
            draft.days[i].bedtimeMinutes = day.bedtimeMinutes
            draft.days[i].wakeMinutes = day.wakeMinutes
            draft.days[i].isEnabled = day.isEnabled
        }
    }
}
