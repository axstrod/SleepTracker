import Foundation

/// The sleep classifications HealthKit defines in `HKCategoryValueSleepAnalysis`.
public enum SleepStage: String, Codable, Sendable, CaseIterable, Hashable {
    case inBed
    case awake
    case rem
    case core
    case deep
    case asleepUnspecified

    /// True for every stage that counts toward time asleep.
    public var isAsleep: Bool {
        switch self {
        case .rem, .core, .deep, .asleepUnspecified: true
        case .inBed, .awake: false
        }
    }

    /// True for REM, Core and Deep, which only a wearable (or another staging device) provides.
    public var isSpecificStage: Bool {
        switch self {
        case .rem, .core, .deep: true
        default: false
        }
    }

    /// When samples from the same source overlap, the stage with the higher priority wins.
    /// Specific stages are the most detailed statement about that moment, then an explicit
    /// awake record (an awake sample inside a broad "asleep" sample is an interruption),
    /// then generic asleep, then in bed.
    public var resolutionPriority: Int {
        switch self {
        case .rem, .core, .deep: 4
        case .awake: 3
        case .asleepUnspecified: 2
        case .inBed: 1
        }
    }

    public var displayName: String {
        switch self {
        case .inBed: "In Bed"
        case .awake: "Awake"
        case .rem: "REM"
        case .core: "Core"
        case .deep: "Deep"
        case .asleepUnspecified: "Asleep"
        }
    }

    /// Order used for the timeline lanes, top to bottom.
    public static let timelineOrder: [SleepStage] = [.awake, .rem, .core, .deep]
}
