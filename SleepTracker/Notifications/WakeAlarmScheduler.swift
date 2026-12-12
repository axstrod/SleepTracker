import AlarmKit
import Foundation
import SleepKit
import SwiftUI

/// Metadata attached to the app's alarms (none needed).
nonisolated struct WakeAlarmMetadata: AlarmMetadata {}

/// Schedules real wake-up alarms with AlarmKit (iOS 26). Alarms ring like the Clock app's alarms,
/// even in Silent mode or a Focus, and appear on the Lock Screen.
@MainActor
enum WakeAlarmScheduler {
    enum AlarmError: LocalizedError {
        case denied
        var errorDescription: String? { "Alarm permission is off. Turn it on in Settings › Apps › Sleep Tracker." }
    }

    private static let idsKey = "wakeAlarmIDs"

    static var isAuthorized: Bool { AlarmManager.shared.authorizationState == .authorized }

    /// Cancels the app's previous alarms and schedules one repeating alarm per distinct wake time.
    static func apply(_ schedule: SleepSchedule) async throws {
        let manager = AlarmManager.shared
        for id in storedIDs { try? manager.cancel(id: id) }
        storedIDs = []
        guard schedule.wakeAlarmEnabled else { return }

        if manager.authorizationState == .notDetermined {
            _ = try await manager.requestAuthorization()
        }
        guard manager.authorizationState == .authorized else { throw AlarmError.denied }

        let byTime = Dictionary(grouping: schedule.days.filter(\.isEnabled), by: \.wakeMinutes)
        var ids: [UUID] = []
        for (minutes, days) in byTime {
            let weekdays = days.map { localeWeekday($0.weekday) }
            let relative = Alarm.Schedule.Relative(
                time: Alarm.Schedule.Relative.Time(hour: minutes / 60, minute: minutes % 60),
                repeats: .weekly(weekdays)
            )
            let alert = AlarmPresentation.Alert(
                title: "Good morning",
                stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "sun.max.fill")
            )
            let attributes = AlarmAttributes<WakeAlarmMetadata>(
                presentation: AlarmPresentation(alert: alert),
                tintColor: Color.indigo
            )
            let configuration = AlarmManager.AlarmConfiguration<WakeAlarmMetadata>.alarm(
                schedule: .relative(relative),
                attributes: attributes
            )
            let id = UUID()
            _ = try await manager.schedule(id: id, configuration: configuration)
            ids.append(id)
        }
        storedIDs = ids
    }

    /// Schedules a single alarm at `date` (used by the smart alarm). Returns its id, or nil if alarms aren't allowed.
    static func scheduleOneOff(at date: Date, title: LocalizedStringResource = "Good morning") async -> UUID? {
        let manager = AlarmManager.shared
        if manager.authorizationState == .notDetermined {
            _ = try? await manager.requestAuthorization()
        }
        guard manager.authorizationState == .authorized else { return nil }
        let alert = AlarmPresentation.Alert(
            title: title,
            stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "sun.max.fill")
        )
        let attributes = AlarmAttributes<WakeAlarmMetadata>(presentation: AlarmPresentation(alert: alert), tintColor: Color.indigo)
        let configuration = AlarmManager.AlarmConfiguration<WakeAlarmMetadata>.alarm(schedule: .fixed(date), attributes: attributes)
        let id = UUID()
        do {
            _ = try await manager.schedule(id: id, configuration: configuration)
            return id
        } catch {
            return nil
        }
    }

    static func cancel(_ id: UUID) {
        try? AlarmManager.shared.cancel(id: id)
    }

    private static var storedIDs: [UUID] {
        get { (UserDefaults.standard.stringArray(forKey: idsKey) ?? []).compactMap(UUID.init(uuidString:)) }
        set { UserDefaults.standard.set(newValue.map(\.uuidString), forKey: idsKey) }
    }

    private static func localeWeekday(_ calendarWeekday: Int) -> Locale.Weekday {
        switch calendarWeekday {
        case 1: .sunday
        case 2: .monday
        case 3: .tuesday
        case 4: .wednesday
        case 5: .thursday
        case 6: .friday
        default: .saturday
        }
    }
}
