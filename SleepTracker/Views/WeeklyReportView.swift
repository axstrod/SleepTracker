import SleepKit
import SwiftUI

/// A one-page summary of the last 7 days, viewable in the app and exportable as a PDF.
struct WeeklyReportView: View {
    @Environment(SleepDataStore.self) private var store
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.dismiss) private var dismiss
    @State private var pdfURL: URL?

    var body: some View {
        NavigationStack {
            ScrollView {
                WeeklyReportPage(records: store.records, schedule: store.schedule, insights: store.insights, unit: preferences.temperatureUnit)
                    .padding()
            }
            .navigationTitle("Weekly Report")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    if let pdfURL {
                        ShareLink(item: pdfURL) { Label("Export PDF", systemImage: "square.and.arrow.up") }
                    }
                }
            }
            .task { pdfURL = renderPDF() }
        }
    }

    /// Renders the report to a US Letter PDF in the temporary folder (shared only if the user chooses to).
    @MainActor
    private func renderPDF() -> URL? {
        let page = WeeklyReportPage(records: store.records, schedule: store.schedule, insights: store.insights, unit: preferences.temperatureUnit)
            .padding(36)
            .frame(width: 612)
            .background(Color.white)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: page)
        renderer.proposedSize = ProposedViewSize(width: 612, height: nil)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Sleep Report \(Date.now.formatted(.iso8601.year().month().day())).pdf")
        var ok = false
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: CGSize(width: 612, height: max(792, size.height)))
            guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
            context.beginPDFPage(nil)
            context.translateBy(x: 0, y: box.height - size.height)
            draw(context)
            context.endPDFPage()
            context.closePDF()
            ok = true
        }
        return ok ? url : nil
    }
}

struct WeeklyReportPage: View {
    let records: [NightRecord]
    let schedule: SleepSchedule
    let insights: [SleepInsight]
    let unit: TemperatureUnit

    var body: some View {
        let calendar = Calendar.current
        let engine = TrendEngine(calendar: calendar)
        let metrics = SleepHealthMetrics(calendar: calendar)
        let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: .now)) ?? .now
        let week = records.filter { $0.id.wakeDay >= start }
        let duration = engine.weekComparison(.totalSleep, records: records, today: .now)
        let score = engine.weekComparison(.score, records: records, today: .now)
        let onset = engine.weekComparison(.bedtime, records: records, today: .now)
        let hr = engine.weekComparison(.heartRate, records: records, today: .now)
        let debt = metrics.sleepDebt(records: records, goal: schedule.sleepGoal, days: 7, today: .now)

        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Weekly Sleep Report").font(.title.bold())
                Text("\(start.formatted(date: .abbreviated, time: .omitted)) – \(Date.now.formatted(date: .abbreviated, time: .omitted)) · \(week.count) nights recorded")
                    .foregroundStyle(.secondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
                GridRow {
                    reportStat("Average sleep", duration.current.map { Fmt.duration($0 * 3600) }, duration.delta.map { Fmt.delta($0, .totalSleep, unit: unit) })
                    reportStat("Average score", score.current.map { "\(Int($0.rounded()))" }, score.delta.map { Fmt.delta($0, .score, unit: unit) })
                }
                GridRow {
                    reportStat("Usual sleep onset", onset.current.map { Fmt.trend($0, .bedtime, unit: unit) }, onset.delta.map { Fmt.delta($0, .bedtime, unit: unit) })
                    reportStat("Sleeping heart rate", hr.current.map { Fmt.trend($0, .heartRate, unit: unit) }, hr.delta.map { Fmt.delta($0, .heartRate, unit: unit) })
                }
                GridRow {
                    reportStat("Nights meeting goal", week.isEmpty ? nil : "\(week.filter(\.metGoal).count) of \(week.count)", nil)
                    reportStat("Sleep debt (7 days)", debt.nightsUsed == 0 ? nil : Fmt.duration(debt.debt), nil)
                }
            }
            Text("Changes are compared with the previous 7 days.").font(.caption).foregroundStyle(.secondary)

            SleepTrendChart(metric: .totalSleep, points: engine.series(.totalSleep, records: records, range: .week, endingAt: .now), range: .week, goalHours: schedule.sleepGoal / 3600)
                .frame(height: 260)

            VStack(alignment: .leading, spacing: 6) {
                Text("Nights").font(.headline)
                ForEach(week.reversed()) { r in
                    HStack {
                        Text(r.id.wakeDay.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())).frame(width: 110, alignment: .leading)
                        Text("\(Fmt.time(r.night.sleepOnset))–\(Fmt.time(r.night.finalWake))").frame(width: 140, alignment: .leading)
                        Text(Fmt.duration(r.night.totalSleep))
                        Spacer()
                        Text(r.score.map { "\($0.total)" } ?? "—").monospacedDigit()
                    }
                    .font(.caption)
                }
            }
            if !insights.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Insights").font(.headline)
                    ForEach(insights) { Text("• \($0.title). \($0.detail)").font(.caption) }
                }
            }
            Text("Generated on this iPhone by Sleep Tracker. The sleep score is Apple-inspired, not Apple's official score. Not medical advice.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func reportStat(_ label: String, _ value: String?, _ change: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value ?? "No data").font(.title3.bold().monospacedDigit())
            if let change { Text("\(change) vs previous week").font(.caption2).foregroundStyle(.secondary) }
        }
    }
}
