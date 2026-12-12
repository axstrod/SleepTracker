import SwiftUI

struct RootView: View {
    @Environment(AppPreferences.self) private var preferences
    @Environment(SleepSessionRecorder.self) private var recorder
    @State private var tab = AppTab.overview

    enum AppTab: Hashable { case overview, sleep, vitals, trends, schedule, settings }

    var body: some View {
        if !preferences.hasCompletedOnboarding {
            OnboardingView()
        } else {
            TabView(selection: $tab) {
                Tab("Overview", systemImage: "moon.stars.fill", value: .overview) { OverviewView(tab: $tab) }
                Tab("Sleep", systemImage: "bed.double.fill", value: .sleep) { SleepView() }
                Tab("Vitals", systemImage: "waveform.path.ecg", value: .vitals) { VitalsView() }
                Tab("Trends", systemImage: "chart.xyaxis.line", value: .trends) { TrendsView() }
                Tab("Schedule", systemImage: "alarm.fill", value: .schedule) { ScheduleView() }
                Tab("Settings", systemImage: "gearshape.fill", value: .settings) { SettingsView() }
            }
            .tint(Theme.accent)
            .fullScreenCover(isPresented: .constant(recorder.isRecording)) { RecordingView() }
        }
    }
}

/// Shown when a screen has nothing to display yet, with the actions that would fill it.
struct EmptyStateView: View {
    @Environment(AppPreferences.self) private var preferences
    @Environment(SleepDataStore.self) private var store
    var title = "No sleep data yet"
    var message: String?
    var showActions = true
    @State private var showingRecorderSetup = false
    @State private var showingImport = false

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "moon.zzz.fill").font(.system(size: 44)).foregroundStyle(Theme.accent.gradient)
            Text(title).font(.title3.bold())
            Text(message ?? defaultMessage).multilineTextAlignment(.center).foregroundStyle(.secondary)
            if showActions {
                if preferences.dataMode == .appleHealth {
                    if store.healthStatus == .notRequested {
                        Button("Connect Apple Health") { Task { await store.connectAppleHealth() } }
                            .buttonStyle(.borderedProminent)
                    } else if store.healthStatus == .requested {
                        Button("Sync Now") { Task { await store.syncHealthKit() } }.buttonStyle(.borderedProminent)
                    }
                    Button("Import a Health export") { showingImport = true }.buttonStyle(.bordered)
                } else {
                    Button("Start a sleep session") { showingRecorderSetup = true }.buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .sheet(isPresented: $showingRecorderSetup) { RecordingSetupView() }
        .sheet(isPresented: $showingImport) { NavigationStack { HealthExportImportView() } }
    }

    private var defaultMessage: String {
        switch preferences.dataMode {
        case .appleHealth:
            switch store.healthStatus {
            case .missingEntitlement:
                "This copy of the app was installed without Apple Health access (sideloading with a free Apple ID removes it). Import a Health export instead, or see Settings › Apple Health."
            case .unavailable:
                "Apple Health isn't available on this device. Import a Health export or switch to iPhone Only mode."
            case .requested:
                "No sleep records were found. If you turned off access for any category, change it in Settings › Health › Data Access & Devices › Sleep Tracker."
            default:
                "Connect Apple Health to bring in sleep recorded by your watch."
            }
        case .iPhoneOnly:
            "Start a sleep session at bedtime and place your iPhone on the mattress near your pillow."
        }
    }
}
