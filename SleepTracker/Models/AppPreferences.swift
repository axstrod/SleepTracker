import Foundation
import Observation
import SleepKit

/// The two clearly separated operating modes.
enum DataMode: String, CaseIterable, Identifiable, Sendable {
    /// Mode A: only what this iPhone records (motion, optional sound). Estimates only.
    case iPhoneOnly
    /// Mode B: records imported from Apple Health (Apple Watch, COROS or any other source).
    case appleHealth

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iPhoneOnly: "iPhone Only"
        case .appleHealth: "Apple Health"
        }
    }

    var subtitle: String {
        switch self {
        case .iPhoneOnly: "Estimates sleep from your iPhone on the mattress. No sleep stages or vital signs."
        case .appleHealth: "Uses sleep and overnight vitals recorded by your watch and saved in Apple Health."
        }
    }

    var symbol: String {
        switch self {
        case .iPhoneOnly: "iphone"
        case .appleHealth: "heart.text.square"
        }
    }

    /// Which stored records belong to this mode.
    func includes(_ provenance: Provenance) -> Bool {
        switch self {
        case .iPhoneOnly: provenance == .iPhoneEstimate
        case .appleHealth: provenance == .healthKit || provenance == .healthExport
        }
    }
}

enum TemperatureUnit: String, CaseIterable, Identifiable, Sendable {
    case celsius, fahrenheit
    var id: String { rawValue }
    var symbol: String { self == .celsius ? "°C" : "°F" }
}

/// Small preferences kept in UserDefaults. Health data itself is kept in SwiftData.
@MainActor
@Observable
final class AppPreferences {
    private let defaults: UserDefaults

    var dataMode: DataMode { didSet { defaults.set(dataMode.rawValue, forKey: Keys.mode) } }
    var hasCompletedOnboarding: Bool { didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.onboarding) } }
    /// Preferred sleep source (`SourceInfo.preferenceKey`), or nil for automatic.
    var preferredSourceKey: String? { didSet { defaults.set(preferredSourceKey, forKey: Keys.source) } }
    var temperatureUnit: TemperatureUnit { didSet { defaults.set(temperatureUnit.rawValue, forKey: Keys.temperature) } }
    var microphoneMonitoring: Bool { didSet { defaults.set(microphoneMonitoring, forKey: Keys.microphone) } }
    /// Awake periods shorter than this are not counted as awakenings.
    var minimumAwakeningMinutes: Double { didSet { defaults.set(minimumAwakeningMinutes, forKey: Keys.awakening) } }
    /// Detect snoring and coughs with on-device sound recognition (needs sound monitoring).
    var recognizeSounds: Bool { didSet { defaults.set(recognizeSounds, forKey: Keys.recognize) } }
    var smartAlarmEnabled: Bool { didSet { defaults.set(smartAlarmEnabled, forKey: Keys.smartAlarm) } }
    /// Latest wake time, minutes after midnight.
    var smartAlarmEndMinutes: Int { didSet { defaults.set(smartAlarmEndMinutes, forKey: Keys.smartEnd) } }
    var smartAlarmWindowMinutes: Int { didSet { defaults.set(smartAlarmWindowMinutes, forKey: Keys.smartWindow) } }
    /// Tags the user created, in addition to the built-in ones.
    var customTags: [HabitTag] {
        didSet { defaults.set(try? JSONEncoder().encode(customTags), forKey: Keys.customTags) }
    }

    var allTags: [HabitTag] { HabitTag.builtIn + customTags }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        dataMode = DataMode(rawValue: defaults.string(forKey: Keys.mode) ?? "") ?? .appleHealth
        hasCompletedOnboarding = defaults.bool(forKey: Keys.onboarding)
        preferredSourceKey = defaults.string(forKey: Keys.source)
        temperatureUnit = TemperatureUnit(rawValue: defaults.string(forKey: Keys.temperature) ?? "")
            ?? (Locale.current.measurementSystem == .us ? .fahrenheit : .celsius)
        microphoneMonitoring = defaults.bool(forKey: Keys.microphone)
        minimumAwakeningMinutes = defaults.object(forKey: Keys.awakening) as? Double ?? 1
        recognizeSounds = defaults.object(forKey: Keys.recognize) as? Bool ?? true
        smartAlarmEnabled = defaults.bool(forKey: Keys.smartAlarm)
        smartAlarmEndMinutes = defaults.object(forKey: Keys.smartEnd) as? Int ?? 7 * 60
        smartAlarmWindowMinutes = defaults.object(forKey: Keys.smartWindow) as? Int ?? 30
        customTags = defaults.data(forKey: Keys.customTags).flatMap { try? JSONDecoder().decode([HabitTag].self, from: $0) } ?? []
    }

    private enum Keys {
        static let mode = "dataMode"
        static let onboarding = "hasCompletedOnboarding"
        static let source = "preferredSourceKey"
        static let temperature = "temperatureUnit"
        static let microphone = "microphoneMonitoring"
        static let awakening = "minimumAwakeningMinutes"
        static let recognize = "recognizeSounds"
        static let smartAlarm = "smartAlarmEnabled"
        static let smartEnd = "smartAlarmEndMinutes"
        static let smartWindow = "smartAlarmWindowMinutes"
        static let customTags = "customTags"
    }
}

/// Sync bookkeeping kept in UserDefaults.
enum SyncState {
    private static let anchorKey = "healthKitSleepAnchor"
    private static let fetchedKey = "healthKitMetricNights"
    private static let lastSyncKey = "healthKitLastSync"

    static var sleepAnchor: Data? {
        get { UserDefaults.standard.data(forKey: anchorKey) }
        set { UserDefaults.standard.set(newValue, forKey: anchorKey) }
    }

    /// Wake days (reference timestamps) whose overnight metrics were already fetched.
    static var metricNightsFetched: Set<Double> {
        get { Set(UserDefaults.standard.array(forKey: fetchedKey) as? [Double] ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: fetchedKey) }
    }

    static var lastSync: Date? {
        get { UserDefaults.standard.object(forKey: lastSyncKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: lastSyncKey) }
    }

    static var workoutsSyncedUntil: Date? {
        get { UserDefaults.standard.object(forKey: "healthKitWorkoutsUntil") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "healthKitWorkoutsUntil") }
    }

    static func reset() {
        UserDefaults.standard.removeObject(forKey: "healthKitWorkoutsUntil")
        UserDefaults.standard.removeObject(forKey: anchorKey)
        UserDefaults.standard.removeObject(forKey: fetchedKey)
        UserDefaults.standard.removeObject(forKey: lastSyncKey)
    }
}
