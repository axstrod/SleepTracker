import SleepKit
import SwiftUI

/// Mode, permissions, data sources, import, recording, privacy and deletion.
struct SettingsView: View {
    @Environment(SleepDataStore.self) private var store
    @Environment(AppPreferences.self) private var preferences
    @State private var confirmDeleteAll = false
    @State private var deleteTarget: Provenance?
    @State private var errorMessage: String?

    var body: some View {
        @Bindable var preferences = preferences
        NavigationStack {
            Form {
                Section {
                    Picker("Mode", selection: $preferences.dataMode) {
                        ForEach(DataMode.allCases) { Text($0 == .iPhoneOnly ? "A · iPhone Only" : "B · Apple Health").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text(preferences.dataMode.subtitle).font(.footnote).foregroundStyle(.secondary)
                } header: { Text("Operating mode") }

                if preferences.dataMode == .appleHealth {
                    AppleHealthSection()
                } else {
                    Section {
                        NavigationLink("Start a sleep session") { RecordingSetupView() }
                        Toggle("Monitor room sound", isOn: $preferences.microphoneMonitoring)
                    } header: { Text("iPhone recording") } footer: {
                        Text("Sound monitoring keeps the app running with the screen locked. Only loudness levels are measured, on this iPhone; audio is never recorded or saved.")
                    }
                }

                Section {
                    Picker("Sleep source", selection: $preferences.preferredSourceKey) {
                        Text("Automatic").tag(String?.none)
                        ForEach(uniqueSources, id: \.preferenceKey) { source in
                            Text(source.name).tag(Optional(source.preferenceKey))
                        }
                    }
                    Stepper("Awakening ≥ \(Int(preferences.minimumAwakeningMinutes)) min", value: $preferences.minimumAwakeningMinutes, in: 0...5, step: 1)
                    Picker("Temperature", selection: $preferences.temperatureUnit) {
                        Text("Celsius").tag(TemperatureUnit.celsius)
                        Text("Fahrenheit").tag(TemperatureUnit.fahrenheit)
                    }
                } header: { Text("Analysis") } footer: {
                    Text("When more than one device recorded a night, one source is used so nothing is counted twice. Automatic prefers watch data with sleep stages.")
                }

                Section("How this app works") {
                    NavigationLink("What can be measured") { CapabilitiesView() }
                    NavigationLink("How the sleep score works") { ScoreMethodologyView() }
                }

                Section {
                    NavigationLink("Privacy") { PrivacyView() }
                    LabeledContent("Stored sleep records", value: "\(store.storedCounts.sleep)")
                    LabeledContent("Stored measurements", value: "\(store.storedCounts.metrics)")
                    LabeledContent("iPhone sessions", value: "\(store.storedCounts.sessions)")
                    Button("Delete Apple Health copies", role: .destructive) { deleteTarget = .healthKit }
                    Button("Delete imported export data", role: .destructive) { deleteTarget = .healthExport }
                    Button("Delete iPhone recordings", role: .destructive) { deleteTarget = .iPhoneEstimate }
                    Button("Delete all data", role: .destructive) { confirmDeleteAll = true }
                } header: { Text("Your data") } footer: {
                    Text("Deleting here removes the app's copies only. Records in the Apple Health app are not changed.")
                }
                if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
            }
            .navigationTitle("Settings")
            .onChange(of: preferences.dataMode) { _, _ in Task { await store.reload() } }
            .onChange(of: preferences.preferredSourceKey) { _, _ in Task { await store.reload() } }
            .onChange(of: preferences.minimumAwakeningMinutes) { _, _ in Task { await store.reload() } }
            .confirmationDialog("Delete all sleep data, measurements, recordings and your schedule from this app?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
                Button("Delete Everything", role: .destructive) { run { try await store.deleteEverything() } }
            }
            .confirmationDialog("Delete this data from the app?", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }), titleVisibility: .visible) {
                if let target = deleteTarget {
                    Button("Delete \(target.displayName) data", role: .destructive) { run { try await store.deleteData(target) } }
                }
            }
        }
    }

    private var uniqueSources: [SourceInfo] {
        var seen = Set<String>()
        return store.availableSources.filter { seen.insert($0.preferenceKey).inserted }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            do { try await action(); errorMessage = nil } catch { errorMessage = error.localizedDescription }
        }
    }
}

struct AppleHealthSection: View {
    @Environment(SleepDataStore.self) private var store

    var body: some View {
        Section {
            LabeledContent("Status", value: statusText)
            switch store.healthStatus {
            case .notRequested:
                Button("Connect Apple Health") { Task { await store.connectAppleHealth() } }
            case .requested:
                Button(store.isSyncing ? "Syncing…" : "Sync Now") { Task { await store.syncHealthKit() } }.disabled(store.isSyncing)
                if let lastSync = store.lastSync {
                    LabeledContent("Last sync", value: lastSync.formatted(date: .abbreviated, time: .shortened))
                }
                LabeledContent("Background updates", value: store.backgroundDeliveryEnabled ? "On" : "When app opens")
                if let message = store.syncMessage { Text(message).font(.footnote).foregroundStyle(.secondary) }
            case .missingEntitlement:
                Text("This install doesn't include Apple Health access. Sideloading with a free Apple ID (for example with Sideloadly) removes it. You can still import a Health export below. Live sync needs the app signed in Xcode or with a paid developer account.")
                    .font(.footnote)
            case .unavailable:
                Text("Apple Health isn't available on this device.").font(.footnote)
            case .failed(let message):
                Text(message).font(.footnote).foregroundStyle(.red)
                Button("Try Again") { Task { await store.connectAppleHealth() } }
            }
            NavigationLink("Import a Health export") { HealthExportImportView() }
        } header: {
            Text("Apple Health")
        } footer: {
            Text("Reads sleep, heart rate, respiratory rate, wrist temperature, blood oxygen, heart rate variability and breathing disturbances. The app never writes to Apple Health. Apple Health doesn't tell apps which categories you allowed, so a category you turned off simply shows as \"no data\". Manage access in Settings › Health › Data Access & Devices.")
        }
    }

    private var statusText: String {
        switch store.healthStatus {
        case .notRequested: "Not connected"
        case .requested: "Connected"
        case .missingEntitlement: "Not available in this install"
        case .unavailable: "Unavailable"
        case .failed: "Error"
        }
    }
}

struct HealthExportImportView: View {
    @Environment(SleepDataStore.self) private var store
    @State private var importer = HealthExportImporter()
    @State private var showingPicker = false
    @State private var months = 12

    var body: some View {
        Form {
            Section("How to export") {
                Text("1. Open the Health app, tap your picture, then Export All Health Data.")
                Text("2. Save the file to Files. It's a zip file named export.zip.")
                Text("3. In Files, tap export.zip to unzip it. Open the apple_health_export folder.")
                Text("4. Come back here and choose export.xml.")
            }
            .font(.subheadline)
            Section {
                Picker("Import", selection: $months) {
                    Text("Last 3 months").tag(3)
                    Text("Last 12 months").tag(12)
                    Text("Last 2 years").tag(24)
                    Text("Everything").tag(0)
                }
                Button("Choose export.xml…") { showingPicker = true }.disabled(importer.isBusy)
            } footer: {
                Text("Only sleep records and measurements taken during or near sleep are kept. The file is read on this iPhone and is not uploaded. Importing again replaces duplicates instead of adding them twice.")
            }
            Section("Status") { status }
        }
        .navigationTitle("Import Health Export")
        .fileImporter(isPresented: $showingPicker, allowedContentTypes: [.xml]) { result in
            guard case .success(let url) = result else { return }
            Task { await importer.importFile(at: url, months: months == 0 ? nil : months, into: store) }
        }
    }

    @ViewBuilder private var status: some View {
        switch importer.phase {
        case .idle: Text("Ready").foregroundStyle(.secondary)
        case .reading(let records): HStack { ProgressView(); Text("Reading… \(records.formatted()) records scanned") }
        case .saving: HStack { ProgressView(); Text("Saving…") }
        case .finished(let summary): Label(summary, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed(let message): Label(message, systemImage: "xmark.octagon.fill").foregroundStyle(.red)
        }
    }
}

struct PrivacyView: View {
    var body: some View {
        List {
            Section("What is collected") {
                Text("Sleep records and overnight measurements you allow the app to read from Apple Health, or that you import from a Health export.")
                Text("In iPhone Only mode: movement readings from the motion sensor while a session is running, and, if you turn it on, room loudness levels. Audio is never recorded or stored.")
                Text("Your sleep schedule and app preferences.")
            }
            Section("Where it goes") {
                Text("Everything is stored on this iPhone in the app's private storage, protected by iOS file encryption. Nothing is sent to any server. The app contains no analytics, advertising or tracking code and makes no network requests.")
            }
            Section("Your control") {
                Text("Change Apple Health access in Settings › Health › Data Access & Devices. Change microphone or notification access in Settings › Apps. Delete the app's data in Settings › Your data, or delete the app to remove everything.")
            }
        }
        .navigationTitle("Privacy")
    }
}

struct CapabilitiesView: View {
    var body: some View {
        List {
            Section("Needs a wearable (Mode B)") {
                row("Sleep stages: REM, Core, Deep", "Apple Watch classifies stages from wrist motion in 30-second periods. A phone on the mattress can't.")
                row("Heart rate, respiratory rate, HRV", "Measured by watch sensors and read from Apple Health.")
                row("Wrist temperature", "Apple Watch Series 8 or later, or Ultra.")
                row("Blood oxygen", "Apple Watch Series 6 or later (not SE). Some US models compute it on iPhone; it still appears in Apple Health.")
                row("Breathing disturbances", "Apple Watch Series 9 or later, Ultra 2 or later.")
            }
            Section("iPhone alone (Mode A)") {
                row("Estimated asleep / awake", "From movement with the phone on the bed. Less accurate than a watch, always labelled as an estimate.")
                row("Awakenings, time awake, sleep score", "Derived from the estimate and labelled as estimated.")
                row("Room sound levels", "Optional. Loudness only, processed on the device.")
                row("Schedule, reminders, alarm, trends", "Fully supported.")
            }
            Section("Not possible for any app") {
                row("Apple's official Sleep Score", "Apple provides no API for it. This app calculates its own Apple-inspired score.")
                row("Reading the Health app's Sleep schedule", "Not exposed to apps. Set your schedule here.")
                row("Turning Sleep Focus on or off", "Apps can't change Focus. Schedule it in Settings › Focus.")
                row("Apple's vitals baselines", "Not exposed. This app computes its own from your recorded nights.")
            }
            Section("COROS and other watches") {
                Text("COROS can save sleep and heart rate to Apple Health from the COROS app (Profile › Settings › Apple Health). Stages appear only if the source writes them; otherwise nights show as Asleep without REM/Core/Deep.")
            }
        }
        .navigationTitle("What can be measured")
    }

    private func row(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(detail).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct ScoreMethodologyView: View {
    var body: some View {
        List {
            Section {
                Text("Apple publishes the structure of its Sleep Score: Duration up to 50 points, Bedtime consistency up to 30 points and Interruptions up to 20 points, with the bands Very Low (0–40), Low (41–60), OK (61–80), High (81–95) and Very High (96–100). Apple doesn't publish how points are given inside each category, so this app uses the transparent rules below. It is an Apple-inspired score, not Apple's.")
            }
            Section("Duration · 50") { Text("50 × time asleep ÷ your sleep goal, capped at 50. Example: 6 h against an 8 h goal = 37.5 points.") }
            Section("Bedtime · 30") { Text("Compares when you fell asleep with your average over the previous 13 nights (a circular average, so 23:50 and 00:10 average to midnight). Within 15 minutes = 30 points; 2 hours or more = 0; linear in between. With fewer than 3 earlier nights it compares with your scheduled bedtime; with no schedule either, this part is skipped and the score is marked provisional.") }
            Section("Interruptions · 20") { Text("Starts at 20. Each awakening of at least 1 minute between falling asleep and final wake costs 1 point (up to 10). Each 5 minutes awake after the first 5 costs 1 point (up to 10).") }
            Section("Sleep stages") { Text("Like Apple's, the score doesn't use REM, Core or Deep time.") }
        }
        .navigationTitle("Sleep Score")
    }
}
