import Foundation

/// The schedule for nights that end on one weekday.
/// Like Apple's Sleep schedule, a schedule is keyed by the day you wake up.
public struct DaySchedule: Codable, Sendable, Hashable, Identifiable {
    /// Calendar weekday of the wake-up day: 1 = Sunday … 7 = Saturday.
    public var weekday: Int
    public var isEnabled: Bool
    /// Bedtime as minutes after midnight. If it is later than the wake time it is on the previous evening.
    public var bedtimeMinutes: Int
    public var wakeMinutes: Int

    public init(weekday: Int, isEnabled: Bool = true, bedtimeMinutes: Int = 23 * 60, wakeMinutes: Int = 7 * 60) {
        self.weekday = weekday
        self.isEnabled = isEnabled
        self.bedtimeMinutes = bedtimeMinutes
        self.wakeMinutes = wakeMinutes
    }

    public var id: Int { weekday }

    /// True when bedtime falls on the evening before the wake-up day.
    public var bedtimeIsPreviousDay: Bool { bedtimeMinutes > wakeMinutes }

    /// Planned time in bed.
    public var scheduledDuration: TimeInterval {
        let minutes = bedtimeIsPreviousDay ? (1440 - bedtimeMinutes + wakeMinutes) : (wakeMinutes - bedtimeMinutes)
        return TimeInterval(minutes * 60)
    }

    /// Calendar weekday of the evening the bedtime falls on.
    public var bedtimeWeekday: Int { bedtimeIsPreviousDay ? (weekday + 5) % 7 + 1 : weekday }
}

public struct SleepSchedule: Codable, Sendable, Hashable {
    public var days: [DaySchedule]
    /// Daily sleep goal (time asleep).
    public var sleepGoal: TimeInterval
    public var windDownMinutes: Int
    public var windDownReminderEnabled: Bool
    public var bedtimeReminderEnabled: Bool
    public var wakeAlarmEnabled: Bool
    /// How far actual bedtime/wake may differ from the plan and still count as on schedule.
    public var adherenceTolerance: TimeInterval

    public init(
        days: [DaySchedule] = (1...7).map { DaySchedule(weekday: $0) },
        sleepGoal: TimeInterval = 8 * 3600,
        windDownMinutes: Int = 45,
        windDownReminderEnabled: Bool = false,
        bedtimeReminderEnabled: Bool = false,
        wakeAlarmEnabled: Bool = false,
        adherenceTolerance: TimeInterval = 30 * 60
    ) {
        self.days = days
        self.sleepGoal = sleepGoal
        self.windDownMinutes = windDownMinutes
        self.windDownReminderEnabled = windDownReminderEnabled
        self.bedtimeReminderEnabled = bedtimeReminderEnabled
        self.wakeAlarmEnabled = wakeAlarmEnabled
        self.adherenceTolerance = adherenceTolerance
    }

    public static let `default` = SleepSchedule()

    public func day(forWeekday weekday: Int) -> DaySchedule? {
        days.first { $0.weekday == weekday }
    }

    /// The enabled schedule for a night, keyed by its wake-up weekday.
    public func schedule(for night: NightID, calendar: Calendar) -> DaySchedule? {
        let weekday = calendar.component(.weekday, from: night.wakeDay)
        guard let day = day(forWeekday: weekday), day.isEnabled else { return nil }
        return day
    }

    /// Planned bedtime and wake time as dates for a night.
    public func plannedTimes(for night: NightID, calendar: Calendar) -> (bedtime: Date, wake: Date)? {
        guard let day = schedule(for: night, calendar: calendar) else { return nil }
        let wakeDay = night.wakeDay
        let bedDay = day.bedtimeIsPreviousDay ? (calendar.date(byAdding: .day, value: -1, to: wakeDay) ?? wakeDay) : wakeDay
        guard let bed = calendar.date(bySettingHour: day.bedtimeMinutes / 60, minute: day.bedtimeMinutes % 60, second: 0, of: bedDay),
              let wake = calendar.date(bySettingHour: day.wakeMinutes / 60, minute: day.wakeMinutes % 60, second: 0, of: wakeDay)
        else { return nil }
        return (bed, wake)
    }
}

/// How a night compared with its schedule.
public struct ScheduleAdherence: Sendable, Hashable {
    public let plannedBedtime: Date
    public let plannedWake: Date
    /// Actual sleep onset minus planned bedtime (positive = later than planned).
    public let bedtimeDeviation: TimeInterval
    /// Actual final wake minus planned wake (positive = later than planned).
    public let wakeDeviation: TimeInterval
    public let tolerance: TimeInterval

    public var bedtimeOnSchedule: Bool { abs(bedtimeDeviation) <= tolerance }
    public var wakeOnSchedule: Bool { abs(wakeDeviation) <= tolerance }
    public var onSchedule: Bool { bedtimeOnSchedule && wakeOnSchedule }

    public static func evaluate(night: SleepNight, schedule: SleepSchedule, calendar: Calendar) -> ScheduleAdherence? {
        guard let planned = schedule.plannedTimes(for: night.id, calendar: calendar) else { return nil }
        return ScheduleAdherence(
            plannedBedtime: planned.bedtime,
            plannedWake: planned.wake,
            bedtimeDeviation: night.sleepOnset.timeIntervalSince(planned.bedtime),
            wakeDeviation: night.finalWake.timeIntervalSince(planned.wake),
            tolerance: schedule.adherenceTolerance
        )
    }
}
