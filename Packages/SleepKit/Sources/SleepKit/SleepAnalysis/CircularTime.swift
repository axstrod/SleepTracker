import Foundation

/// Statistics for clock times, which wrap around midnight (23:50 and 00:10 are 20 minutes apart).
public enum CircularTime {
    static let minutesPerDay = 1440.0

    /// Minutes after local midnight.
    public static func minutesOfDay(_ date: Date, calendar: Calendar) -> Double {
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double(c.hour ?? 0) * 60 + Double(c.minute ?? 0) + Double(c.second ?? 0) / 60
    }

    /// Circular mean of clock times, in minutes after midnight. Nil if the times cancel out or the list is empty.
    public static func mean(_ minutes: [Double]) -> Double? {
        guard !minutes.isEmpty else { return nil }
        let (s, c) = sums(minutes)
        guard hypot(s, c) / Double(minutes.count) > 1e-9 else { return nil }
        var angle = atan2(s, c)
        if angle < 0 { angle += 2 * .pi }
        let minutes = angle / (2 * .pi) * minutesPerDay
        return minutes >= minutesPerDay - 1e-9 ? 0 : minutes
    }

    /// Circular standard deviation in minutes. Nil for fewer than two values.
    public static func standardDeviation(_ minutes: [Double]) -> Double? {
        guard minutes.count >= 2 else { return nil }
        let (s, c) = sums(minutes)
        let r = min(1, hypot(s, c) / Double(minutes.count))
        guard r > 0 else { return minutesPerDay / 2 }
        return sqrt(-2 * log(r)) / (2 * .pi) * minutesPerDay
    }

    /// Smallest signed difference a − b in minutes, in −720...720.
    public static func signedDifference(_ a: Double, _ b: Double) -> Double {
        var d = (a - b).truncatingRemainder(dividingBy: minutesPerDay)
        if d > minutesPerDay / 2 { d -= minutesPerDay }
        if d < -minutesPerDay / 2 { d += minutesPerDay }
        return d
    }

    /// Converts minutes after midnight into minutes after noon, so evening bedtimes chart continuously.
    public static func minutesSinceNoon(_ minutesOfDay: Double) -> Double {
        (minutesOfDay - 720 + minutesPerDay).truncatingRemainder(dividingBy: minutesPerDay)
    }

    private static func sums(_ minutes: [Double]) -> (Double, Double) {
        var s = 0.0, c = 0.0
        for m in minutes {
            let angle = m / minutesPerDay * 2 * .pi
            s += sin(angle)
            c += cos(angle)
        }
        return (s, c)
    }
}
