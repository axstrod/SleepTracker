import Foundation

/// Research-based measures computed from recorded nights.
public struct SleepHealthMetrics: Sendable {
    public var calendar: Calendar

    public init(calendar: Calendar = .current) { self.calendar = calendar }

    // MARK: Sleep debt

    public struct SleepDebt: Sendable, Hashable {
        /// Net shortfall (goal − sleep) summed over the nights, never below zero.
        public let debt: TimeInterval
        public let nightsUsed: Int
        /// Per-night difference (positive = short of goal), oldest first.
        public let nightly: [(day: Date, shortfall: TimeInterval)]

        public static func == (a: SleepDebt, b: SleepDebt) -> Bool {
            a.debt == b.debt && a.nightsUsed == b.nightsUsed && a.nightly.map(\.shortfall) == b.nightly.map(\.shortfall)
        }
        public func hash(into h: inout Hasher) { h.combine(debt); h.combine(nightsUsed) }
    }

    /// Sleep debt over the last `days` days: Σ(goal − time asleep) for recorded nights, floored at zero.
    /// Extra sleep on one night offsets shortfall on another. Nights without a record are left out
    /// rather than counted as zero sleep.
    public func sleepDebt(records: [NightRecord], goal: TimeInterval, days: Int = 14, today: Date) -> SleepDebt {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)) ?? today
        let start = calendar.date(byAdding: .day, value: -days, to: end) ?? end
        let recent = records.filter { $0.id.wakeDay >= start && $0.id.wakeDay < end }
        let nightly = recent.map { (day: $0.id.wakeDay, shortfall: goal - $0.night.totalSleep) }
        return SleepDebt(debt: max(0, nightly.reduce(0) { $0 + $1.shortfall }), nightsUsed: recent.count, nightly: nightly)
    }

    // MARK: Sleep Regularity Index

    /// Sleep Regularity Index (Phillips et al., 2017): the probability of being in the same state (asleep or
    /// awake) at two moments 24 hours apart, scaled from −100 to 100 (100 = identical timing every day).
    /// Computed at 5-minute resolution over moments where both days are covered by a recorded night
    /// (noon-to-noon windows). Returns nil with fewer than `minimumPairs` covered day pairs.
    public func sleepRegularityIndex(nights: [SleepNight], minimumPairs: Int = 5) -> (value: Double, dayPairs: Int)? {
        guard nights.count >= 2 else { return nil }
        let step: TimeInterval = 300
        let windows = nights.map { $0.id.window(calendar: calendar) }
        guard let origin = windows.map(\.start).min(), let last = windows.map(\.end).max() else { return nil }
        let count = Int((last.timeIntervalSince(origin) / step).rounded(.up))
        func index(_ d: Date) -> Int { Int((d.timeIntervalSince(origin) / step).rounded(.down)) }

        var covered = [Bool](repeating: false, count: count)
        var asleep = [Bool](repeating: false, count: count)
        for w in windows { for i in max(0, index(w.start))..<min(count, index(w.end)) { covered[i] = true } }
        for n in nights {
            for s in n.segments where s.stage.isAsleep {
                let a = max(0, index(s.start)), b = min(count, max(a, index(s.end)))
                for i in a..<b { asleep[i] = true }
            }
        }

        let perDay = Int(86_400 / step)
        var agree = 0, total = 0
        var pairedDays = Set<Int>()
        for i in 0..<max(0, count - perDay) where covered[i] && covered[i + perDay] {
            total += 1
            if asleep[i] == asleep[i + perDay] { agree += 1 }
            pairedDays.insert(i / perDay)
        }
        guard pairedDays.count >= minimumPairs, total > 0 else { return nil }
        return (-100 + 200 * Double(agree) / Double(total), pairedDays.count)
    }

    // MARK: Weekday/weekend shift ("social jet lag")

    public struct TimingShift: Sendable, Hashable {
        /// Weekend sleep midpoint minus weekday sleep midpoint, in minutes (positive = later on weekends).
        public let shiftMinutes: Double
        public let weekdayMidpoint: Double
        public let weekendMidpoint: Double
        public let weekdayNights: Int
        public let weekendNights: Int
    }

    /// Compares the midpoint of sleep on weekend mornings (Saturday, Sunday wake days) with weekday mornings.
    /// Needs at least 3 weekday and 2 weekend nights.
    public func weekendShift(records: [NightRecord]) -> TimingShift? {
        var weekday: [Double] = [], weekend: [Double] = []
        for r in records {
            let mid = r.night.sleepOnset.addingTimeInterval(r.night.finalWake.timeIntervalSince(r.night.sleepOnset) / 2)
            let minutes = CircularTime.minutesOfDay(mid, calendar: calendar)
            let wd = calendar.component(.weekday, from: r.id.wakeDay)
            if wd == 1 || wd == 7 { weekend.append(minutes) } else { weekday.append(minutes) }
        }
        guard weekday.count >= 3, weekend.count >= 2,
              let a = CircularTime.mean(weekday), let b = CircularTime.mean(weekend) else { return nil }
        return TimingShift(shiftMinutes: CircularTime.signedDifference(b, a), weekdayMidpoint: a, weekendMidpoint: b,
                           weekdayNights: weekday.count, weekendNights: weekend.count)
    }
}
