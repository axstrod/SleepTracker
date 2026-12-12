import SleepKit
import SwiftUI

/// Sleep debt, Sleep Regularity Index and weekday/weekend shift.
struct SleepHealthCard: View {
    @Environment(SleepDataStore.self) private var store

    var body: some View {
        let metrics = SleepHealthMetrics(calendar: .current)
        let debt = metrics.sleepDebt(records: store.records, goal: store.schedule.sleepGoal, today: .now)
        let recent = store.records.filter { $0.id.wakeDay >= (Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .distantPast) }
        let sri = metrics.sleepRegularityIndex(nights: recent.map(\.night))
        let shift = metrics.weekendShift(records: Array(store.records.suffix(28)))

        Card(title: "Sleep Health", symbol: "heart.text.clipboard") {
            VStack(alignment: .leading, spacing: 14) {
                row(title: "Sleep debt (14 days)",
                    value: debt.nightsUsed == 0 ? "No data" : (debt.debt < 60 ? "None" : Fmt.duration(debt.debt)),
                    detail: "Shortfall against your \(Fmt.duration(store.schedule.sleepGoal)) goal over \(debt.nightsUsed) recorded nights. Extra sleep on one night offsets a short one. Nights without a record aren't counted.")
                Divider()
                row(title: "Sleep Regularity Index",
                    value: sri.map { "\(Int($0.value.rounded()))" } ?? "Needs more nights",
                    detail: sri.map { "Chance you're in the same state (asleep or awake) at the same clock time on consecutive days, from −100 to 100, over \($0.dayPairs) day pairs in the last 30 days. Higher is more regular." }
                        ?? "Needs at least 5 pairs of consecutive recorded nights in the last 30 days.")
                Divider()
                row(title: "Weekend shift",
                    value: shift.map { abs($0.shiftMinutes) < 15 ? "Under 15 min" : "\(Fmt.shortDuration(abs($0.shiftMinutes) * 60)) \($0.shiftMinutes > 0 ? "later" : "earlier")" } ?? "Needs more nights",
                    detail: shift.map { "Midpoint of sleep on weekend mornings (\($0.weekendNights) nights) vs weekdays (\($0.weekdayNights) nights): \(Fmt.clock(minutes: $0.weekendMidpoint)) vs \(Fmt.clock(minutes: $0.weekdayMidpoint)). Often called social jet lag." }
                        ?? "Needs 3 weekday and 2 weekend nights in the last 4 weeks.")
            }
        }
    }

    private func row(title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(value).font(.headline.monospacedDigit())
            }
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// How nights with each tag compare with nights without it.
struct CorrelationsCard: View {
    @Environment(SleepDataStore.self) private var store
    @Environment(AppPreferences.self) private var preferences

    var body: some View {
        Card(title: "What affects your sleep", symbol: "point.3.connected.trianglepath.dotted") {
            if store.correlations.isEmpty {
                Text("Tag your nights (Overview › Tonight) to see how caffeine, alcohol, workouts and other factors line up with your sleep. Each tag needs at least 3 nights with it and 3 without.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 12) {
                    ForEach(store.correlations.prefix(10)) { c in
                        HStack(alignment: .top) {
                            Image(systemName: c.tag.symbol).frame(width: 24).foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(c.tag.name) · \(c.metric.displayName)").font(.subheadline.weight(.semibold))
                                Text("\(Fmt.trend(c.withTag, c.metric, unit: preferences.temperatureUnit)) with vs \(Fmt.trend(c.withoutTag, c.metric, unit: preferences.temperatureUnit)) without (\(c.nightsWith) / \(c.nightsWithout) nights)")
                                    .font(.caption).foregroundStyle(.secondary)
                                if c.isSmallSample { Badge(text: "Few nights, treat with caution", color: .orange) }
                            }
                            Spacer()
                            Text(Fmt.delta(c.difference, c.metric, unit: preferences.temperatureUnit))
                                .font(.subheadline.monospacedDigit().weight(.semibold))
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Text("These are patterns in your own data, not proof that a tag causes the difference.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
