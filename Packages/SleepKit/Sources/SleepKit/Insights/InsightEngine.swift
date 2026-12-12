import Foundation

/// A statement about the user's sleep, backed by the numbers in `evidence`.
public struct SleepInsight: Sendable, Hashable, Identifiable {
    public enum Basis: String, Sendable {
        /// Directly compares recorded values.
        case measured
        /// Based on the iPhone's estimate, not a wearable.
        case estimated
    }

    public enum Tone: String, Sendable { case positive, negative, neutral }

    public let id: String
    public let title: String
    public let detail: String
    public let evidence: [String]
    public let basis: Basis
    public let tone: Tone
    public let metric: TrendMetric?
}

/// Rule-based insights. Each rule needs a minimum amount of data and a minimum size of change,
/// so small or noisy differences are not reported. Insights describe changes; they never diagnose.
public struct InsightEngine: Sendable {
    public var calendar: Calendar

    public init(calendar: Calendar = .current) { self.calendar = calendar }

    public func insights(records: [NightRecord], schedule: SleepSchedule, today: Date) -> [SleepInsight] {
        guard !records.isEmpty else { return [] }
        let trends = TrendEngine(calendar: calendar)
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)) ?? today
        let weekStart = calendar.date(byAdding: .day, value: -7, to: end) ?? end
        let previousStart = calendar.date(byAdding: .day, value: -14, to: end) ?? end
        let thisWeek = DateInterval(start: weekStart, end: end)
        let lastWeek = DateInterval(start: previousStart, end: weekStart)
        let recent = records.filter { $0.id.wakeDay >= weekStart && $0.id.wakeDay < end }
        let basis: SleepInsight.Basis = recent.contains { $0.night.isEstimated } ? .estimated : .measured
        let minNights = 4

        var result: [SleepInsight] = []

        // 1. Duration vs previous week (≥ 20 min).
        let d = trends.weekComparison(.totalSleep, records: records, today: today)
        if d.currentCount >= minNights, d.previousCount >= minNights, let delta = d.delta, abs(delta) >= 20.0 / 60 {
            let up = delta > 0
            result.append(SleepInsight(
                id: "duration-week",
                title: up ? "You slept more this week" : "You slept less this week",
                detail: "Average time asleep \(up ? "rose" : "fell") by \(Format.duration(abs(delta) * 3600)) compared with the week before.",
                evidence: ["Last 7 days: \(Format.duration((d.current ?? 0) * 3600)) over \(d.currentCount) nights",
                           "Previous 7 days: \(Format.duration((d.previous ?? 0) * 3600)) over \(d.previousCount) nights"],
                basis: basis, tone: up ? .positive : .negative, metric: .totalSleep))
        }

        // 2. Bedtime consistency (≥ 15 min change in onset variability).
        let recentSD = trends.clockVariability(.bedtime, records: records, in: thisWeek)
        let previousSD = trends.clockVariability(.bedtime, records: records, in: lastWeek)
        if recent.count >= minNights, let a = recentSD, let b = previousSD, abs(a - b) >= 15 {
            let worse = a > b
            result.append(SleepInsight(
                id: "consistency-week",
                title: worse ? "Bedtime has become less consistent" : "Bedtime has become more consistent",
                detail: "Your sleep onset varied by about \(Int(a.rounded())) min this week, compared with \(Int(b.rounded())) min the week before.",
                evidence: ["Standard deviation of sleep onset, last 7 days: \(Int(a.rounded())) min",
                           "Previous 7 days: \(Int(b.rounded())) min"],
                basis: basis, tone: worse ? .negative : .positive, metric: .bedtime))
        }

        // 3. Interruptions (≥ 1 awakening per night or ≥ 10 min awake).
        let a = trends.weekComparison(.awakenings, records: records, today: today)
        let w = trends.weekComparison(.awakeTime, records: records, today: today)
        if a.currentCount >= minNights, a.previousCount >= minNights,
           let da = a.delta, let dw = w.delta, abs(da) >= 1 || abs(dw) >= 10.0 / 60 {
            let more = (da + dw * 6) > 0
            result.append(SleepInsight(
                id: "interruptions-week",
                title: more ? "Recorded interruptions increased" : "Recorded interruptions decreased",
                detail: String(format: "Awakenings per night went from %.1f to %.1f", a.previous ?? 0, a.current ?? 0)
                    + ", and time awake after falling asleep from \(Format.duration((w.previous ?? 0) * 3600)) to \(Format.duration((w.current ?? 0) * 3600)).",
                evidence: ["Compared: last 7 days vs the previous 7 days"],
                basis: basis, tone: more ? .negative : .positive, metric: .awakenings))
        }

        // 4. Sleeping heart rate vs personal average (≥ 3 BPM).
        let hr = trends.personalComparison(.heartRate, records: records, today: today)
        if hr.currentCount >= 3, hr.previousCount >= 7, let delta = hr.delta, abs(delta) >= 3 {
            result.append(SleepInsight(
                id: "heart-rate",
                title: "Average sleeping heart rate has \(delta > 0 ? "risen" : "dropped")",
                detail: String(format: "Your recent average is %.0f BPM, %.0f BPM ", hr.current ?? 0, abs(delta))
                    + (delta > 0 ? "above" : "below")
                    + " your 90-day average. Many things affect this, such as exercise, alcohol, illness, heat or stress.",
                evidence: ["Recent nights: \(hr.currentCount)", "Baseline nights: \(hr.previousCount)"],
                basis: .measured, tone: .neutral, metric: .heartRate))
        }

        // 5. Respiratory rate vs personal average (≥ 1 br/min).
        let rr = trends.personalComparison(.respiratoryRate, records: records, today: today)
        if rr.currentCount >= 3, rr.previousCount >= 7, let delta = rr.delta, abs(delta) >= 1 {
            result.append(SleepInsight(
                id: "respiratory-rate",
                title: "Sleeping respiratory rate has \(delta > 0 ? "risen" : "dropped")",
                detail: String(format: "Recent average %.1f br/min vs %.1f br/min over the previous 90 days.", rr.current ?? 0, rr.previous ?? 0),
                evidence: ["Recent nights: \(rr.currentCount)", "Baseline nights: \(rr.previousCount)"],
                basis: .measured, tone: .neutral, metric: .respiratoryRate))
        }

        // 6. Below goal on most recent nights.
        let belowGoal = recent.filter { !$0.metGoal }
        if recent.count >= minNights, Double(belowGoal.count) / Double(recent.count) >= 0.6 {
            let avg = recent.map(\.night.totalSleep).reduce(0, +) / Double(recent.count)
            result.append(SleepInsight(
                id: "below-goal",
                title: "Sleep fell short of your goal on \(belowGoal.count) of \(recent.count) nights",
                detail: "Your goal is \(Format.duration(schedule.sleepGoal)) and you averaged \(Format.duration(avg)) over the last 7 days.",
                evidence: recent.suffix(7).map { "\(Self.dayLabel($0.id.wakeDay, calendar)): \(Format.duration($0.night.totalSleep))" },
                basis: basis, tone: .negative, metric: .totalSleep))
        } else if recent.count >= minNights, belowGoal.isEmpty {
            result.append(SleepInsight(
                id: "met-goal",
                title: "You met your sleep goal every night this week",
                detail: "All \(recent.count) recorded nights reached \(Format.duration(schedule.sleepGoal)) of sleep.",
                evidence: [], basis: basis, tone: .positive, metric: .totalSleep))
        }

        // 7. Schedule adherence.
        let scheduled = recent.compactMap(\.adherence)
        if scheduled.count >= minNights {
            let onTime = scheduled.filter(\.onSchedule).count
            let lateAvg = scheduled.map(\.bedtimeDeviation).reduce(0, +) / Double(scheduled.count)
            if abs(lateAvg) >= 30 * 60 {
                result.append(SleepInsight(
                    id: "schedule",
                    title: "You're falling asleep \(lateAvg > 0 ? "later" : "earlier") than scheduled",
                    detail: "On average sleep began \(Format.duration(abs(lateAvg))) \(lateAvg > 0 ? "after" : "before") your planned bedtime. \(onTime) of \(scheduled.count) nights were within your tolerance.",
                    evidence: [], basis: basis, tone: .neutral, metric: .bedtime))
            }
        }

        // 8. Wrist temperature deviation last night (≥ 0.5 °C).
        if let last = records.last, let deviation = last.wristTemperatureDeviation, abs(deviation) >= 0.5,
           last.id.wakeDay >= weekStart {
            result.append(SleepInsight(
                id: "wrist-temp",
                title: "Wrist temperature was \(String(format: "%+.1f", deviation)) °C from your baseline",
                detail: "Wrist temperature can change with room temperature, bedding, alcohol, illness or the menstrual cycle. This is a description, not a diagnosis.",
                evidence: [String(format: "Baseline (median of earlier nights): %.2f °C", last.wristTemperatureBaseline ?? 0)],
                basis: .measured, tone: .neutral, metric: .wristTemperature))
        }
        return result
    }

    static func dayLabel(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.month, .day], from: date)
        return "\(c.month ?? 0)/\(c.day ?? 0)"
    }
}
