import Foundation
import SleepKit
import UserNotifications

/// Schedules Wind Down and bedtime reminders as repeating local notifications, one per enabled day.
enum NotificationScheduler {
    private static let prefix = "sleep.reminder."

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// The reminders the schedule implies: (identifier, weekday, minutes after midnight, title, body).
    static func plannedReminders(for schedule: SleepSchedule) -> [(id: String, weekday: Int, minutes: Int, title: String, body: String)] {
        var result: [(String, Int, Int, String, String)] = []
        for day in schedule.days where day.isEnabled {
            let bedWeekday = day.bedtimeWeekday
            if schedule.windDownReminderEnabled && schedule.windDownMinutes > 0 {
                var minutes = day.bedtimeMinutes - schedule.windDownMinutes
                var weekday = bedWeekday
                if minutes < 0 { minutes += 1440; weekday = (weekday + 5) % 7 + 1 }
                result.append(("\(prefix)winddown.\(day.weekday)", weekday, minutes, "Time to wind down",
                               "Bedtime is in \(schedule.windDownMinutes) minutes. Dim the lights and put screens away."))
            }
            if schedule.bedtimeReminderEnabled {
                result.append(("\(prefix)bedtime.\(day.weekday)", bedWeekday, day.bedtimeMinutes, "It's bedtime",
                               "Your schedule has you waking at \(Format.clock(minutes: Double(day.wakeMinutes)))."))
            }
        }
        return result.map { (id: $0.0, weekday: $0.1, minutes: $0.2, title: $0.3, body: $0.4) }
    }

    /// Replaces all reminders with the ones for this schedule. Returns false if permission is missing.
    @discardableResult
    static func apply(_ schedule: SleepSchedule) async -> Bool {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)

        let reminders = plannedReminders(for: schedule)
        guard !reminders.isEmpty else { return true }
        var status = await authorizationStatus()
        if status == .notDetermined {
            _ = await requestAuthorization()
            status = await authorizationStatus()
        }
        guard status == .authorized || status == .provisional else { return false }

        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            content.interruptionLevel = .timeSensitive
            var components = DateComponents()
            components.weekday = reminder.weekday
            components.hour = reminder.minutes / 60
            components.minute = reminder.minutes % 60
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
        }
        return true
    }

    /// A one-off time-sensitive notification (fallback when AlarmKit isn't allowed).
    static func notify(at date: Date, title: String, body: String) async {
        let center = UNUserNotificationCenter.current()
        if await authorizationStatus() == .notDetermined { _ = await requestAuthorization() }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
        try? await center.add(UNNotificationRequest(identifier: "sleep.smartalarm.\(date.timeIntervalSince1970)", content: content, trigger: trigger))
    }
}
