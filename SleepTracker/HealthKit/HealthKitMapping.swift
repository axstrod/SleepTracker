import Foundation
import HealthKit
import SleepKit

/// Converts between HealthKit objects and SleepKit value types, using HealthKit's own types and units.
enum HealthKitMapping {
    static let sleepType = HKCategoryType(.sleepAnalysis)

    static func quantityType(for kind: MetricKind) -> HKQuantityType {
        switch kind {
        case .heartRate: HKQuantityType(.heartRate)
        case .respiratoryRate: HKQuantityType(.respiratoryRate)
        case .wristTemperature: HKQuantityType(.appleSleepingWristTemperature)
        case .oxygenSaturation: HKQuantityType(.oxygenSaturation)
        case .heartRateVariability: HKQuantityType(.heartRateVariabilitySDNN)
        case .breathingDisturbances: HKQuantityType(.appleSleepingBreathingDisturbances)
        }
    }

    /// The unit each metric is read in. Oxygen saturation is read as a fraction and scaled to percent.
    static func unit(for kind: MetricKind) -> HKUnit {
        switch kind {
        case .heartRate, .respiratoryRate: HKUnit.count().unitDivided(by: .minute())
        case .wristTemperature: .degreeCelsius()
        case .oxygenSaturation: .percent()
        case .heartRateVariability: .secondUnit(with: .milli)
        case .breathingDisturbances: .count()
        }
    }

    static var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [sleepType, HKWorkoutType.workoutType()]
        for kind in MetricKind.allCases { types.insert(quantityType(for: kind)) }
        return types
    }

    static func stage(from value: Int) -> SleepStage? {
        guard let v = HKCategoryValueSleepAnalysis(rawValue: value) else { return nil }
        switch v {
        case .inBed: return .inBed
        case .awake: return .awake
        case .asleepREM: return .rem
        case .asleepCore: return .core
        case .asleepDeep: return .deep
        case .asleepUnspecified: return .asleepUnspecified
        @unknown default: return nil
        }
    }

    static func source(of sample: HKSample) -> SourceInfo {
        SourceInfo(
            name: sample.sourceRevision.source.name,
            bundleIdentifier: sample.sourceRevision.source.bundleIdentifier,
            productType: sample.sourceRevision.productType,
            provenance: .healthKit
        )
    }

    static func sleepSample(from sample: HKCategorySample) -> SleepSample? {
        guard let stage = stage(from: sample.value) else { return nil }
        return SleepSample(id: sample.uuid.uuidString, start: sample.startDate, end: sample.endDate, stage: stage, source: source(of: sample))
    }

    static func metricSample(from sample: HKQuantitySample, kind: MetricKind) -> MetricSample {
        var value = sample.quantity.doubleValue(for: unit(for: kind))
        if kind == .oxygenSaturation { value *= 100 }
        return MetricSample(id: sample.uuid.uuidString, kind: kind, start: sample.startDate, end: sample.endDate, value: value, source: source(of: sample))
    }

    static func workout(from w: HKWorkout) -> WorkoutRecord {
        WorkoutRecord(id: w.uuid.uuidString, start: w.startDate, end: w.endDate,
                      activity: String(describing: w.workoutActivityType.rawValue), sourceName: w.sourceRevision.source.name)
    }
}
