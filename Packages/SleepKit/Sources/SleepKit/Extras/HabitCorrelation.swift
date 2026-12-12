import Foundation

/// A factor the user can log for a night (or that the app logs automatically, like a workout).
public struct HabitTag: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var symbol: String
    /// True for tags the app adds from Apple Health (workouts) rather than the user.
    public var isAutomatic: Bool

    public init(id: String, name: String, symbol: String, isAutomatic: Bool = false) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.isAutomatic = isAutomatic
    }

    public static let builtIn: [HabitTag] = [
        HabitTag(id: "caffeine", name: "Caffeine after 2 PM", symbol: "cup.and.saucer.fill"),
        HabitTag(id: "alcohol", name: "Alcohol", symbol: "wineglass.fill"),
        HabitTag(id: "late-meal", name: "Late meal", symbol: "fork.knife"),
        HabitTag(id: "screens", name: "Screens in bed", symbol: "iphone"),
        HabitTag(id: "stress", name: "Stressful day", symbol: "brain.head.profile"),
        HabitTag(id: "nap", name: "Daytime nap", symbol: "powersleep"),
        HabitTag(id: "reading", name: "Read before bed", symbol: "book.fill"),
        HabitTag(id: "sick", name: "Feeling unwell", symbol: "facemask.fill"),
        HabitTag(id: "travel", name: "Travel", symbol: "airplane"),
        HabitTag(id: "workout", name: "Workout", symbol: "figure.run", isAutomatic: true),
        HabitTag(id: "late-workout", name: "Workout after 7 PM", symbol: "figure.run.circle", isAutomatic: true),
    ]
}

/// A workout read from Apple Health, used for automatic tags.
public struct WorkoutRecord: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var start: Date
    public var end: Date
    public var activity: String
    public var sourceName: String

    public init(id: String, start: Date, end: Date, activity: String, sourceName: String) {
        self.id = id
        self.start = start
        self.end = end
        self.activity = activity
        self.sourceName = sourceName
    }

    /// Automatic tags for the night after this workout: "workout", plus "late-workout" if it ended at or after 19:00.
    public func tags(calendar: Calendar) -> (night: NightID, tags: Set<String>) {
        var tags: Set<String> = ["workout"]
        if calendar.component(.hour, from: end) >= 19 { tags.insert("late-workout") }
        // A workout before noon belongs to the coming night (wake day = tomorrow), like one in the evening.
        let day = calendar.startOfDay(for: end)
        let wake = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        return (NightID(wakeDay: wake), tags)
    }
}

/// How nights with a tag compare with nights without it. This is an association in your own data,
/// not proof of cause.
public struct HabitCorrelation: Sendable, Hashable, Identifiable {
    public let tag: HabitTag
    public let metric: TrendMetric
    public let withTag: Double
    public let withoutTag: Double
    public let nightsWith: Int
    public let nightsWithout: Int

    public var id: String { "\(tag.id)-\(metric.rawValue)" }
    public var difference: Double { withTag - withoutTag }
    /// Fewer than 5 nights on either side.
    public var isSmallSample: Bool { nightsWith < 5 || nightsWithout < 5 }
}

public struct HabitCorrelationEngine: Sendable {
    public var calendar: Calendar
    public var minimumNights = 3

    public init(calendar: Calendar = .current) { self.calendar = calendar }

    public static let metrics: [TrendMetric] = [.score, .totalSleep, .awakenings, .deep, .rem, .heartRate]

    /// - Parameter tagsByNight: tags per night (manual and automatic combined).
    /// - Returns: one entry per tag and metric with enough nights on both sides, largest relative change first.
    public func correlations(records: [NightRecord], tagsByNight: [NightID: Set<String>], tags: [HabitTag]) -> [HabitCorrelation] {
        var result: [HabitCorrelation] = []
        for tag in tags {
            let withIDs = Set(tagsByNight.filter { $0.value.contains(tag.id) }.keys)
            guard !withIDs.isEmpty else { continue }
            for metric in Self.metrics {
                var a: [Double] = [], b: [Double] = []
                for r in records {
                    guard let v = metric.value(for: r, calendar: calendar) else { continue }
                    if withIDs.contains(r.id) { a.append(v) } else { b.append(v) }
                }
                guard a.count >= minimumNights, b.count >= minimumNights,
                      let ma = Statistics.mean(a), let mb = Statistics.mean(b) else { continue }
                result.append(HabitCorrelation(tag: tag, metric: metric, withTag: ma, withoutTag: mb, nightsWith: a.count, nightsWithout: b.count))
            }
        }
        return result.sorted { abs($0.difference) / max(abs($0.withoutTag), 1e-9) > abs($1.difference) / max(abs($1.withoutTag), 1e-9) }
    }
}
