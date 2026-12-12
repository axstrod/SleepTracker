import Foundation
import SleepKit

/// Locale-aware formatting for display.
enum Fmt {
    /// "7 hr 32 min"
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) hr" : "\(h) hr \(m) min"
    }

    /// "7h 32m", for tight spaces.
    static func shortDuration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        let h = minutes / 60, m = minutes % 60
        return h == 0 ? "\(m)m" : "\(h)h \(m)m"
    }

    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    static func dayTitle(_ night: NightID) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(night.wakeDay) { return "Last Night" }
        if calendar.isDateInYesterday(night.wakeDay) { return "Night Before Last" }
        return night.wakeDay.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    static func shortDay(_ date: Date) -> String { date.formatted(.dateTime.month(.abbreviated).day()) }

    static func percent(_ fraction: Double) -> String { fraction.formatted(.percent.precision(.fractionLength(0))) }

    /// Clock time from minutes after midnight, in the user's locale.
    static func clock(minutes: Double) -> String {
        let total = (Int(minutes.rounded()) % 1440 + 1440) % 1440
        let date = Calendar.current.date(bySettingHour: total / 60, minute: total % 60, second: 0, of: .now) ?? .now
        return time(date)
    }

    static func temperature(_ celsius: Double, unit: TemperatureUnit, deviation: Bool = false) -> String {
        let value = unit == .celsius ? celsius : (deviation ? celsius * 9 / 5 : celsius * 9 / 5 + 32)
        let sign = deviation && value > 0 ? "+" : ""
        return sign + value.formatted(.number.precision(.fractionLength(deviation ? 2 : 1))) + unit.symbol
    }

    static func metric(_ value: Double, _ kind: MetricKind, unit: TemperatureUnit) -> String {
        switch kind {
        case .heartRate: "\(Int(value.rounded())) BPM"
        case .respiratoryRate: value.formatted(.number.precision(.fractionLength(1))) + " br/min"
        case .wristTemperature: temperature(value, unit: unit)
        case .oxygenSaturation: value.formatted(.number.precision(.fractionLength(0))) + "%"
        case .heartRateVariability: "\(Int(value.rounded())) ms"
        case .breathingDisturbances: value.formatted(.number.precision(.fractionLength(1))) + " /hr"
        }
    }

    /// Value of a trend metric, with unit.
    static func trend(_ value: Double, _ metric: TrendMetric, unit: TemperatureUnit) -> String {
        switch metric {
        case .totalSleep, .awakeTime, .rem, .core, .deep: duration(value * 3600)
        case .score: "\(Int(value.rounded()))"
        case .bedtime: clock(minutes: value + 720)
        case .wakeTime: clock(minutes: value)
        case .awakenings: value.formatted(.number.precision(.fractionLength(0...1)))
        case .heartRate: "\(Int(value.rounded())) BPM"
        case .respiratoryRate: value.formatted(.number.precision(.fractionLength(1))) + " br/min"
        case .wristTemperature: temperature(value, unit: unit, deviation: true)
        case .oxygenSaturation: value.formatted(.number.precision(.fractionLength(0))) + "%"
        case .heartRateVariability: "\(Int(value.rounded())) ms"
        }
    }

    /// A signed change such as "+24 min" or "−3 BPM".
    static func delta(_ value: Double, _ metric: TrendMetric, unit: TemperatureUnit) -> String {
        let sign = value > 0 ? "+" : (value < 0 ? "−" : "±")
        let a = abs(value)
        switch metric {
        case .totalSleep, .awakeTime, .rem, .core, .deep: return sign + duration(a * 3600)
        case .bedtime, .wakeTime: return sign + "\(Int(a.rounded())) min"
        case .wristTemperature: return sign + temperature(a, unit: unit, deviation: true).replacingOccurrences(of: "+", with: "")
        default: return sign + trend(a, metric, unit: unit)
        }
    }
}
