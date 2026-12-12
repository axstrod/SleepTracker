import Charts
import SleepKit
import SwiftUI

/// Sleep goal, per-day schedules, Wind Down, reminders, alarms, Sleep Focus guidance and scheduled vs actual.
struct ScheduleView: View {
    @Environment(SleepDataStore.self) private var store
    @State private var model = ScheduleViewModel()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: goalHours, in: 4...12, step: 0.25) {
                        LabeledContent("Sleep goal", value: Fmt.duration(model.draft.sleepGoal))
                    }
                } footer: {
                    Text("Used for the Duration part of the sleep score and for goal tracking.")
                }

                Section("Schedule by wake-up day") {
                    ForEach($model.draft.days) { $day in
                        NavigationLink {
                            SleepScheduleEditor(day: $day, goal: model.draft.sleepGoal)
                                .toolbar {
                                    ToolbarItem(placement: .bottomBar) {
                                        Button("Use these times every day") { model.copyToAllDays(from: day) }
                                    }
                                }
                        } label: {
                            HStack {
                                Text(Calendar.current.weekdaySymbols[day.weekday - 1])
                                Spacer()
                                if day.isEnabled {
                                    Text("\(Fmt.clock(minutes: Double(day.bedtimeMinutes))) – \(Fmt.clock(minutes: Double(day.wakeMinutes)))")
                                        .foregroundStyle(day.scheduledDuration < model.draft.sleepGoal ? .orange : .secondary)
                                        .monospacedDigit()
                                } else {
                                    Text("Off").foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section {
                    Toggle("Wind Down reminder", isOn: $model.draft.windDownReminderEnabled)
                    if model.draft.windDownReminderEnabled {
                        Stepper("\(model.draft.windDownMinutes) min before bedtime", value: $model.draft.windDownMinutes, in: 5...120, step: 5)
                    }
                    Toggle("Bedtime reminder", isOn: $model.draft.bedtimeReminderEnabled)
                    Toggle("Wake-up alarm", isOn: $model.draft.wakeAlarmEnabled)
                } header: {
                    Text("Reminders and alarm")
                } footer: {
                    Text("Reminders are notifications. The wake-up alarm is a real alarm that rings even in Silent mode, scheduled for each enabled day.")
                }

                Section {
                    Stepper("±\(Int(model.draft.adherenceTolerance / 60)) min counts as on time", value: toleranceMinutes, in: 10...90, step: 5)
                } header: { Text("Schedule adherence") }

                Section {
                    Text("Apps can't turn a Focus on or off. To silence notifications at bedtime, open Settings › Focus › Sleep, tap Set a Schedule, and use the same times as above. Apple's own Sleep schedule in the Health app isn't readable by other apps, so this app keeps its own.")
                        .font(.footnote)
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        Link("Open Settings", destination: url)
                    }
                } header: { Text("Sleep Focus") }

                Section("Scheduled vs actual (last 14 nights)") {
                    ScheduledVsActualChart(records: Array(store.records.suffix(14)))
                }

                Section {
                    Button(model.isSaving ? "Saving…" : "Save Schedule") { Task { await model.save(to: store) } }
                        .disabled(!model.hasChanges(comparedTo: store) || model.isSaving)
                    if let message = model.statusMessage {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Schedule")
            .onAppear { model.load(from: store) }
        }
    }

    private var goalHours: Binding<Double> {
        Binding { model.draft.sleepGoal / 3600 } set: { model.draft.sleepGoal = $0 * 3600 }
    }

    private var toleranceMinutes: Binding<Double> {
        Binding { model.draft.adherenceTolerance / 60 } set: { model.draft.adherenceTolerance = $0 * 60 }
    }
}

/// Floating bars: planned bedtime→wake (outline) and actual onset→final wake (filled), per night.
struct ScheduledVsActualChart: View {
    let records: [NightRecord]

    private func offset(_ date: Date) -> Double {
        // Minutes after noon of the previous day, so the whole night is continuous.
        CircularTime.minutesSinceNoon(CircularTime.minutesOfDay(date, calendar: .current))
    }

    var body: some View {
        if records.isEmpty {
            Text("No nights recorded yet.").foregroundStyle(.secondary)
        } else {
            Chart {
                ForEach(records) { r in
                    let day = r.id.wakeDay
                    if let a = r.adherence {
                        BarMark(x: .value("Night", day, unit: .day), yStart: .value("Planned bed", offset(a.plannedBedtime)), yEnd: .value("Planned wake", offset(a.plannedWake)), width: .ratio(0.7))
                            .foregroundStyle(Color.secondary.opacity(0.18))
                    }
                    BarMark(x: .value("Night", day, unit: .day), yStart: .value("Asleep", offset(r.night.sleepOnset)), yEnd: .value("Awake", offset(r.night.finalWake)), width: .ratio(0.4))
                        .foregroundStyle(Theme.accent.gradient)
                        .cornerRadius(3)
                }
            }
            .chartYScale(domain: .automatic(includesZero: false, reversed: true))
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel { if let v = value.as(Double.self) { Text(Fmt.clock(minutes: v + 720)) } }
                }
            }
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: 2)) { _ in AxisValueLabel(format: .dateTime.day()) } }
            .frame(height: 220)
            .accessibilityLabel("Scheduled versus actual sleep for the last \(records.count) nights")
            Text("Grey: planned time in bed. Blue: sleep onset to final wake.").font(.caption2).foregroundStyle(.secondary)
        }
    }
}
