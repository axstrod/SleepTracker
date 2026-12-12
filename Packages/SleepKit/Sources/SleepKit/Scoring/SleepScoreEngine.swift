import Foundation

/// Rating bands Apple uses since watchOS 26.2.
public enum ScoreBand: String, Sendable, CaseIterable {
    case veryLow, low, ok, high, veryHigh

    public init(score: Int) {
        switch score {
        case ..<41: self = .veryLow
        case 41...60: self = .low
        case 61...80: self = .ok
        case 81...95: self = .high
        default: self = .veryHigh
        }
    }

    public var displayName: String {
        switch self {
        case .veryLow: "Very Low"
        case .low: "Low"
        case .ok: "OK"
        case .high: "High"
        case .veryHigh: "Very High"
        }
    }

    public var range: ClosedRange<Int> {
        switch self {
        case .veryLow: 0...40
        case .low: 41...60
        case .ok: 61...80
        case .high: 81...95
        case .veryHigh: 96...100
        }
    }
}

public struct ScoreComponent: Sendable, Hashable {
    public enum Kind: String, Sendable { case duration, consistency, interruptions }

    public let kind: Kind
    public let points: Double
    public let maxPoints: Double
    /// False when there was not enough data to score this part.
    public let isAvailable: Bool
    /// Plain-language explanation of how the points were reached, with the actual inputs.
    public let explanation: String

    public var title: String {
        switch kind {
        case .duration: "Duration"
        case .consistency: "Bedtime"
        case .interruptions: "Interruptions"
        }
    }

    public var roundedPoints: Int { Int(points.rounded()) }
}

/// An Apple-inspired sleep score. Apple publishes the three categories and their maximum points
/// but not the formula inside each category, so the formulas below are this app's own.
public struct SleepScore: Sendable, Hashable {
    public let total: Int
    public let duration: ScoreComponent
    public let consistency: ScoreComponent
    public let interruptions: ScoreComponent
    /// True when bedtime consistency could not be scored yet and the total was scaled from the other two parts.
    public let isProvisional: Bool
    /// True when the night came from the iPhone estimate rather than a wearable.
    public let isEstimated: Bool

    public var band: ScoreBand { ScoreBand(score: total) }
    public var components: [ScoreComponent] { [duration, consistency, interruptions] }
}

public struct ScoringParameters: Sendable, Hashable {
    /// Bedtime within this many minutes of your usual onset earns full consistency points.
    public var consistencyFullPointsWithin: Double = 15
    /// Bedtime this many minutes or more away earns zero consistency points.
    public var consistencyZeroPointsAt: Double = 120
    /// How many previous nights define your usual bedtime (Apple uses 13).
    public var consistencyHistoryNights: Int = 13
    /// Fewer previous nights than this and consistency falls back to the schedule, if any.
    public var consistencyMinimumHistory: Int = 3
    /// Points lost per awakening, capped at `maxAwakeningPenalty`.
    public var pointsPerAwakening: Double = 1
    public var maxAwakeningPenalty: Double = 10
    /// Awake minutes during sleep that cost nothing.
    public var freeAwakeMinutes: Double = 5
    /// Points lost per further 5 awake minutes, capped at `maxAwakeTimePenalty`.
    public var maxAwakeTimePenalty: Double = 10

    public init() {}
}

/// Computes the Apple-inspired score. Every formula is documented in docs/CALCULATIONS.md.
public struct SleepScoreEngine: Sendable {
    public var parameters: ScoringParameters
    public var calendar: Calendar

    public init(parameters: ScoringParameters = ScoringParameters(), calendar: Calendar = .current) {
        self.parameters = parameters
        self.calendar = calendar
    }

    /// - Parameters:
    ///   - night: the night to score.
    ///   - previousNights: earlier nights (any order); only those before `night` are used.
    ///   - schedule: used for the goal, and for bedtime when there is not enough history.
    public func score(night: SleepNight, previousNights: [SleepNight], schedule: SleepSchedule) -> SleepScore? {
        guard night.totalSleep > 0 else { return nil }
        let duration = durationComponent(totalSleep: night.totalSleep, goal: schedule.sleepGoal)
        let consistency = consistencyComponent(night: night, previous: previousNights, schedule: schedule)
        let interruptions = interruptionComponent(night: night)

        let total: Double
        let provisional: Bool
        if consistency.isAvailable {
            total = duration.points + consistency.points + interruptions.points
            provisional = false
        } else {
            total = (duration.points + interruptions.points) * 100 / (duration.maxPoints + interruptions.maxPoints)
            provisional = true
        }
        return SleepScore(
            total: Int(min(100, max(0, total)).rounded()),
            duration: duration,
            consistency: consistency,
            interruptions: interruptions,
            isProvisional: provisional,
            isEstimated: night.isEstimated
        )
    }

    /// 50 × (time asleep ÷ goal), capped at 50.
    func durationComponent(totalSleep: TimeInterval, goal: TimeInterval) -> ScoreComponent {
        let safeGoal = max(goal, 3600)
        let ratio = min(1, totalSleep / safeGoal)
        let points = 50 * ratio
        let explanation = "You slept \(Format.duration(totalSleep)) against a goal of \(Format.duration(safeGoal)). "
            + "Duration earns 50 points × time asleep ÷ goal, up to 50."
        return ScoreComponent(kind: .duration, points: points, maxPoints: 50, isAvailable: true, explanation: explanation)
    }

    /// 30 points if sleep onset is within 15 minutes of your usual onset (circular mean of up to the
    /// previous 13 nights), 0 at 120 minutes or more, linear in between. With fewer than 3 previous
    /// nights the planned bedtime is used instead; without a schedule the part is unavailable.
    func consistencyComponent(night: SleepNight, previous: [SleepNight], schedule: SleepSchedule) -> ScoreComponent {
        let earliest = calendar.date(byAdding: .day, value: -(parameters.consistencyHistoryNights + 1), to: night.id.wakeDay) ?? night.id.wakeDay
        let history = previous
            .filter { $0.id < night.id && $0.id.wakeDay >= earliest }
            .sorted { $0.id < $1.id }
            .suffix(parameters.consistencyHistoryNights)
        let onset = CircularTime.minutesOfDay(night.sleepOnset, calendar: calendar)

        let reference: Double
        let basis: String
        if history.count >= parameters.consistencyMinimumHistory,
           let mean = CircularTime.mean(history.map { CircularTime.minutesOfDay($0.sleepOnset, calendar: calendar) }) {
            reference = mean
            basis = "your average sleep onset over the previous \(history.count) nights (\(Format.clock(minutes: mean)))"
        } else if let planned = schedule.plannedTimes(for: night.id, calendar: calendar) {
            reference = CircularTime.minutesOfDay(planned.bedtime, calendar: calendar)
            basis = "your scheduled bedtime (\(Format.clock(minutes: reference))), because there are fewer than \(parameters.consistencyMinimumHistory) earlier nights"
        } else {
            return ScoreComponent(
                kind: .consistency, points: 0, maxPoints: 30, isAvailable: false,
                explanation: "Needs at least \(parameters.consistencyMinimumHistory) earlier nights or a sleep schedule. Until then the score is scaled from duration and interruptions and marked provisional."
            )
        }

        let deviation = abs(CircularTime.signedDifference(onset, reference))
        let full = parameters.consistencyFullPointsWithin, zero = parameters.consistencyZeroPointsAt
        let fraction = deviation <= full ? 1 : (deviation >= zero ? 0 : 1 - (deviation - full) / (zero - full))
        let points = 30 * fraction
        let explanation = "You fell asleep at \(Format.clock(minutes: onset)), \(Int(deviation.rounded())) min from \(basis). "
            + "Within \(Int(full)) min earns 30 points, \(Int(zero)) min or more earns 0."
        return ScoreComponent(kind: .consistency, points: points, maxPoints: 30, isAvailable: true, explanation: explanation)
    }

    /// 20 points minus 1 per awakening (max −10) minus 1 per 5 awake minutes beyond the first 5 (max −10).
    func interruptionComponent(night: SleepNight) -> ScoreComponent {
        let awakeMinutes = night.awakeDuringSleep / 60
        let countPenalty = min(parameters.maxAwakeningPenalty, Double(night.awakenings) * parameters.pointsPerAwakening)
        let timePenalty = min(parameters.maxAwakeTimePenalty, max(0, awakeMinutes - parameters.freeAwakeMinutes) / 5)
        let points = max(0, 20 - countPenalty - timePenalty)
        let explanation = "\(night.awakenings) awakening\(night.awakenings == 1 ? "" : "s") and \(Int(awakeMinutes.rounded())) min awake after falling asleep. "
            + "Each awakening costs 1 point (up to 10) and every 5 min awake beyond the first 5 costs 1 point (up to 10)."
        return ScoreComponent(kind: .interruptions, points: points, maxPoints: 20, isAvailable: true, explanation: explanation)
    }
}

/// Small, locale-independent formatting used inside explanations produced by SleepKit.
public enum Format {
    public static func duration(_ seconds: TimeInterval) -> String {
        let totalMinutes = Int((seconds / 60).rounded())
        let h = totalMinutes / 60, m = totalMinutes % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) hr" : "\(h) hr \(m) min"
    }

    public static func clock(minutes: Double) -> String {
        let total = Int(minutes.rounded()) % 1440
        let h = total / 60, m = total % 60
        return String(format: "%02d:%02d", h, m)
    }
}
