import SleepKit
import SwiftUI

/// Explains how iPhone-only recording works before starting it.
struct RecordingSetupView: View {
    @Environment(SleepSessionRecorder.self) private var recorder
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var preferences = preferences
        NavigationStack {
            Form {
                Section("Before you sleep") {
                    Label("Put your iPhone face down on the mattress near your pillow.", systemImage: "iphone.gen3")
                    Label("Plug it in to charge.", systemImage: "battery.100.bolt")
                    Label("Leave the app open, or turn on sound monitoring so it keeps running with the screen locked.", systemImage: "lock.iphone")
                }
                Section {
                    Toggle("Monitor room sound", isOn: $preferences.microphoneMonitoring)
                    if preferences.microphoneMonitoring {
                        Toggle("Detect snoring and coughs", isOn: $preferences.recognizeSounds)
                    }
                } footer: {
                    Text("With sound monitoring on, iOS lets the app keep running after you lock the screen; you'll see the microphone indicator. Loudness, and optionally snoring and coughs, are detected on this iPhone by Apple's built-in sound recognition. Audio is never recorded, saved or sent.")
                }
                Section {
                    Toggle("Smart alarm", isOn: $preferences.smartAlarmEnabled)
                    if preferences.smartAlarmEnabled {
                        DatePicker("Wake up by", selection: smartEnd, displayedComponents: .hourAndMinute)
                        Stepper("Window: \(preferences.smartAlarmWindowMinutes) min", value: $preferences.smartAlarmWindowMinutes, in: 10...60, step: 5)
                    }
                } footer: {
                    Text("Rings the first time the phone senses you moving inside the window, which usually means lighter sleep, and at the end of the window at the latest. A backup alarm is set right away, so you're woken even if iOS stops the app. Works best with sound monitoring on so the app keeps running.")
                }
                Section {
                    Text("This mode estimates when you were asleep from how much the bed moved. It can't detect REM, Core or Deep sleep or measure heart rate, and it's less accurate than a watch. Results are labelled as estimates.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let error = recorder.errorMessage { Text(error).foregroundStyle(.red) }
                Section {
                    Button("Start Sleep Session") {
                        Task {
                            await recorder.start(
                                useMicrophone: preferences.microphoneMonitoring,
                                recognizeSounds: preferences.microphoneMonitoring && preferences.recognizeSounds,
                                smartAlarm: preferences.smartAlarmEnabled ? smartAlarmPolicy() : nil
                            )
                            if recorder.isRecording { dismiss() }
                        }
                    }
                    .font(.headline)
                }
            }
            .navigationTitle("Sleep Session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

extension RecordingSetupView {
    var smartEnd: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: preferences.smartAlarmEndMinutes / 60, minute: preferences.smartAlarmEndMinutes % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            preferences.smartAlarmEndMinutes = (c.hour ?? 7) * 60 + (c.minute ?? 0)
        }
    }

    /// The next occurrence of the chosen wake-up time.
    func smartAlarmPolicy() -> SmartAlarmPolicy {
        let cal = Calendar.current
        var end = cal.date(bySettingHour: preferences.smartAlarmEndMinutes / 60, minute: preferences.smartAlarmEndMinutes % 60, second: 0, of: .now) ?? .now
        if end <= .now { end = cal.date(byAdding: .day, value: 1, to: end) ?? end }
        return SmartAlarmPolicy(windowEnd: end, windowLength: TimeInterval(preferences.smartAlarmWindowMinutes * 60))
    }
}

/// Dark, low-brightness screen shown while recording.
struct RecordingView: View {
    @Environment(SleepSessionRecorder.self) private var recorder
    @State private var confirmStop = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 22) {
                Spacer()
                if case let .recording(_, start) = recorder.state {
                    Text(start, style: .timer)
                        .font(.system(size: 54, weight: .thin, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.8))
                    Text("Recording since \(Fmt.time(start))").foregroundStyle(.white.opacity(0.5))
                }
                VStack(spacing: 6) {
                    Text("Movement: \(recorder.lastActivity < 0.003 ? "still" : "moving")")
                    if let level = recorder.lastSoundLevel {
                        Text("Sound level: \(Int(level)) dBFS")
                    }
                    Text("\(recorder.epochsRecorded) readings saved")
                    if recorder.snoringDetection { Text("Snoring detection on") }
                    if let status = recorder.smartAlarmStatus { Text(status) }
                }
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.white.opacity(0.4))
                if let error = recorder.errorMessage {
                    Text(error).font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center).padding(.horizontal)
                }
                Spacer()
                Button {
                    confirmStop = true
                } label: {
                    Text(recorder.state == .finishing ? "Saving…" : "Wake Up")
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity).padding()
                        .background(Theme.accent.opacity(0.35), in: Capsule())
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 40)
                .disabled(recorder.state == .finishing)
                Spacer().frame(height: 40)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .confirmationDialog("End this sleep session?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("End and save") { Task { await recorder.stop() } }
            Button("Discard session", role: .destructive) { Task { await recorder.discard() } }
        }
    }
}
