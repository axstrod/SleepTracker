import Foundation

/// Identifies a night by the calendar day the person woke up on (local time).
/// A night collects every sleep record whose midpoint falls between noon of the previous day
/// and noon of the wake day.
public struct NightID: Hashable, Comparable, Codable, Sendable, Identifiable {
    /// Start of the wake day in the calendar used to build the night.
    public let wakeDay: Date

    public init(wakeDay: Date) { self.wakeDay = wakeDay }

    public var id: Date { wakeDay }

    public static func < (lhs: NightID, rhs: NightID) -> Bool { lhs.wakeDay < rhs.wakeDay }

    /// The night a moment belongs to: times from noon onwards belong to the next morning.
    public static func containing(_ date: Date, calendar: Calendar) -> NightID {
        let day = calendar.startOfDay(for: date)
        let hour = calendar.component(.hour, from: date)
        if hour >= 12, let next = calendar.date(byAdding: .day, value: 1, to: day) {
            return NightID(wakeDay: next)
        }
        return NightID(wakeDay: day)
    }

    /// Noon on the previous day to noon on the wake day.
    public func window(calendar: Calendar) -> DateInterval {
        let previous = calendar.date(byAdding: .day, value: -1, to: wakeDay) ?? wakeDay.addingTimeInterval(-86_400)
        let start = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: previous) ?? previous.addingTimeInterval(43_200)
        let end = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: wakeDay) ?? wakeDay.addingTimeInterval(43_200)
        return DateInterval(start: start, end: end)
    }
}

/// A continuous stretch of one stage in the resolved timeline.
public struct StageSegment: Codable, Sendable, Hashable, Identifiable {
    public var start: Date
    public var end: Date
    public var stage: SleepStage

    public init(start: Date, end: Date, stage: SleepStage) {
        self.start = start
        self.end = end
        self.stage = stage
    }

    public var id: String { "\(stage.rawValue)-\(start.timeIntervalSinceReferenceDate)" }
    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// Everything the app knows about one night's sleep, derived from the primary source.
public struct SleepNight: Sendable, Hashable, Identifiable {
    public let id: NightID
    /// Asleep and awake segments from the primary source, sorted and non-overlapping.
    public let segments: [StageSegment]
    /// In-bed periods from any source, merged.
    public let inBedIntervals: [DateInterval]
    public let primarySource: SourceInfo
    /// Other sources that also recorded sleep this night. They are not mixed in.
    public let otherSources: [SourceInfo]

    public let sleepOnset: Date
    public let finalWake: Date
    public let totalSleep: TimeInterval
    /// In-bed time (union of in-bed records and the sleep span). Nil when no source recorded in-bed time.
    public let timeInBed: TimeInterval?
    /// Time awake between sleep onset and final wake (WASO).
    public let awakeDuringSleep: TimeInterval
    /// All awake time recorded by the primary source this night, including before onset and after final wake.
    public let totalAwakeRecorded: TimeInterval
    /// Awake segments of at least the configured minimum length between onset and final wake.
    public let awakenings: Int
    public let stageDurations: [SleepStage: TimeInterval]

    public var isEstimated: Bool { primarySource.provenance == .iPhoneEstimate }
    public var hasStageData: Bool { segments.contains { $0.stage.isSpecificStage } }

    /// Total sleep divided by time in bed. Only available when in-bed time was recorded.
    public var efficiency: Double? {
        guard let timeInBed, timeInBed > 0 else { return nil }
        return min(1, totalSleep / timeInBed)
    }

    /// Total sleep divided by the span from onset to final wake. Always available.
    public var continuity: Double {
        let span = finalWake.timeIntervalSince(sleepOnset)
        return span > 0 ? min(1, totalSleep / span) : 0
    }

    public func duration(of stage: SleepStage) -> TimeInterval { stageDurations[stage] ?? 0 }

    /// Share of total sleep spent in an asleep stage, or nil if the night has no stage data.
    public func percentOfSleep(_ stage: SleepStage) -> Double? {
        guard stage.isAsleep, totalSleep > 0 else { return nil }
        if stage.isSpecificStage && !hasStageData { return nil }
        return duration(of: stage) / totalSleep
    }

    /// Share of recorded time (asleep + awake) spent awake.
    public var percentAwake: Double? {
        let recorded = totalSleep + totalAwakeRecorded
        return recorded > 0 ? totalAwakeRecorded / recorded : nil
    }

    /// Segments clipped to the onset → final wake span, plus awake before/after. Used by the timeline.
    public var timelineStart: Date { segments.first?.start ?? sleepOnset }
    public var timelineEnd: Date { segments.last?.end ?? finalWake }
}
