import SwiftData
import SwiftUI

@main
struct SleepTrackerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var preferences: AppPreferences
    @State private var store: SleepDataStore
    @State private var recorder: SleepSessionRecorder
    @State private var selection = NightSelection()
    private let container: ModelContainer?
    private let startupError: String?

    init() {
        // Create Application Support (where SwiftData keeps its store) with the right protection first.
        DataProtection.apply()
        let preferences = AppPreferences()
        var container: ModelContainer?
        var startupError: String?
        do {
            container = try SampleStore.makeContainer()
        } catch {
            // Fall back to memory so the app still opens and can explain the problem.
            startupError = "Stored data couldn't be opened (\(error.localizedDescription)). Changes this session won't be saved."
            container = try? SampleStore.makeContainer(inMemory: true)
        }
        let sampleStore = SampleStore(modelContainer: container!)
        let store = SleepDataStore(preferences: preferences, sampleStore: sampleStore)
        _preferences = State(initialValue: preferences)
        _store = State(initialValue: store)
        _recorder = State(initialValue: SleepSessionRecorder(store: store))
        self.container = container
        self.startupError = startupError
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(preferences)
                .environment(store)
                .environment(recorder)
                .environment(selection)
                .overlay(alignment: .top) {
                    if let startupError {
                        Text(startupError).font(.footnote).padding(10).background(.red.opacity(0.9), in: RoundedRectangle(cornerRadius: 10)).foregroundStyle(.white).padding()
                    }
                }
                .task { await launch() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await recorder.checkForInterruptedSessions()
                if preferences.dataMode == .appleHealth, store.healthStatus == .requested { await store.syncHealthKit() }
            }
        }
    }

    private func launch() async {
        await store.reload()
        await store.refreshHealthStatus()
        if store.healthStatus == .requested {
            store.startObservingHealth()
            if preferences.dataMode == .appleHealth { await store.syncHealthKit() }
        }
        await recorder.checkForInterruptedSessions()
    }
}

/// Keeps the app's files encrypted while still letting an overnight session save data with the screen locked.
enum DataProtection {
    static func apply() {
        let fm = FileManager.default
        guard let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        try? fm.createDirectory(at: support, withIntermediateDirectories: true)
        try? fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: support.path)
        if let items = try? fm.contentsOfDirectory(at: support, includingPropertiesForKeys: nil) {
            for item in items {
                try? fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: item.path)
            }
        }
    }
}
