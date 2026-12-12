import Foundation

/// Helpers for working with sets of time intervals without counting overlaps twice.
public enum IntervalMath {
    /// Merges overlapping or touching intervals.
    public static func union(_ intervals: [DateInterval]) -> [DateInterval] {
        let sorted = intervals.filter { $0.duration >= 0 }.sorted { $0.start < $1.start }
        var result: [DateInterval] = []
        for interval in sorted {
            if let last = result.last, interval.start <= last.end {
                if interval.end > last.end {
                    result[result.count - 1] = DateInterval(start: last.start, end: interval.end)
                }
            } else {
                result.append(interval)
            }
        }
        return result
    }

    /// Total covered time, counting overlapping parts once.
    public static func coveredDuration(_ intervals: [DateInterval]) -> TimeInterval {
        union(intervals).reduce(0) { $0 + $1.duration }
    }

    /// Length of the overlap between two intervals (0 if they do not overlap).
    public static func overlap(_ a: DateInterval, _ b: DateInterval) -> TimeInterval {
        let start = max(a.start, b.start)
        let end = min(a.end, b.end)
        return max(0, end.timeIntervalSince(start))
    }
}
