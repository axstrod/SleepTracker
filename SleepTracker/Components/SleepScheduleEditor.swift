import SleepKit
import SwiftUI

/// Edits one day's bedtime and wake time.
struct SleepScheduleEditor: View {
    @Binding var day: DaySchedule
    let goal: TimeInterval

    var body: some View {
        Form {
            Section {
                Toggle("Schedule on", isOn: $day.isEnabled)
            } footer: {
                Text("This schedule is for nights that end on \(Calendar.current.weekdaySymbols[day.weekday - 1]) morning.")
            }
            Section {
                DatePicker("Bedtime", selection: minutesBinding(\.bedtimeMinutes), displayedComponents: .hourAndMinute)
                DatePicker("Wake Up", selection: minutesBinding(\.wakeMinutes), displayedComponents: .hourAndMinute)
            } footer: {
                let planned = day.scheduledDuration
                Text("\(Fmt.duration(planned)) in bed. " + (planned < goal ? "That's less than your \(Fmt.duration(goal)) sleep goal." : "Meets your \(Fmt.duration(goal)) sleep goal."))
                    .foregroundStyle(planned < goal ? .orange : .secondary)
            }
            .disabled(!day.isEnabled)
        }
        .navigationTitle(Calendar.current.weekdaySymbols[day.weekday - 1])
    }

    private func minutesBinding(_ keyPath: WritableKeyPath<DaySchedule, Int>) -> Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: day[keyPath: keyPath] / 60, minute: day[keyPath: keyPath] % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            day[keyPath: keyPath] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        }
    }
}
