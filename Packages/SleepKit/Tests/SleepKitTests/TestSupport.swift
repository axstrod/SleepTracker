import Foundation
@testable import SleepKit

enum TestData {
    static func calendar(_ tz: String = "America/Los_Angeles") -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz)!
        return c
    }

    static let watch = SourceInfo(name: "John's Apple Watch", bundleIdentifier: "com.apple.health.ABC", productType: "Watch7,1", provenance: .healthKit)
    static let phone = SourceInfo(name: "John's iPhone", bundleIdentifier: "com.apple.health.DEF", productType: "iPhone17,1", provenance: .healthKit)
    static let coros = SourceInfo(name: "COROS", bundleIdentifier: "com.coros.app", provenance: .healthKit)

    /// A date in the given calendar.
    static func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int = 0, _ s: Int = 0, calendar: Calendar = calendar()) -> Date {
        calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
    }

    static func sample(_ start: Date, minutes: Double, _ stage: SleepStage, _ source: SourceInfo = watch, id: String? = nil) -> SleepSample {
        SleepSample(id: id ?? UUID().uuidString, start: start, end: start.addingTimeInterval(minutes * 60), stage: stage, source: source)
    }

    /// Builds a contiguous sequence of stages starting at `start`.
    static func sequence(_ start: Date, _ parts: [(SleepStage, Double)], source: SourceInfo = watch) -> [SleepSample] {
        var t = start
        var out: [SleepSample] = []
        for (stage, minutes) in parts {
            out.append(sample(t, minutes: minutes, stage, source))
            t = t.addingTimeInterval(minutes * 60)
        }
        return out
    }

    /// A simple staged night: falls asleep at `onset`, sleeps `hours`, one 10-minute awakening in the middle.
    static func night(onset: Date, hours: Double, source: SourceInfo = watch) -> [SleepSample] {
        let half = hours * 60 / 2
        return sequence(onset, [(.core, half * 0.5), (.deep, half * 0.3), (.rem, half * 0.2), (.awake, 10),
                                (.core, half * 0.5), (.rem, half * 0.3), (.deep, half * 0.2)], source: source)
    }
}
