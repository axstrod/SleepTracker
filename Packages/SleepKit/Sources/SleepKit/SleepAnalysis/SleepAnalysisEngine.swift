import Foundation

/// Settings that change how nights are built.
public struct AnalysisConfiguration: Sendable {
    public var calendar: Calendar
    /// Awake segments shorter than this are still counted as awake time, but not as an awakening.
    public var minimumAwakeningDuration: TimeInterval
    /// Preferred sources, most preferred first, by `SourceInfo.preferenceKey`. Empty = automatic.
    public var sourcePreference: [String]

    public init(calendar: Calendar = .current, minimumAwakeningDuration: TimeInterval = 60, sourcePreference: [String] = []) {
        self.calendar = calendar
        self.minimumAwakeningDuration = minimumAwakeningDuration
        self.sourcePreference = sourcePreference
    }
}

/// Builds nights from raw sleep records.
///
/// Rules (documented in docs/CALCULATIONS.md):
/// 1. Records are grouped into nights by `NightID.containing(midpoint)` (noon-to-noon).
/// 2. Exact duplicates (same start, end, stage and source) are dropped.
/// 3. One primary source supplies the asleep/awake timeline, so two devices never add up.
///    Order: the user's preference, then records measured by a wearable over iPhone estimates,
///    then sources with REM/Core/Deep, then the most time asleep.
/// 4. Overlapping records from the primary source are resolved moment by moment using
///    `SleepStage.resolutionPriority`, so no time is counted twice.
/// 5. In-bed time is the union of in-bed records from all sources and the sleep span.
public struct SleepAnalysisEngine: Sendable {
    public var configuration: AnalysisConfiguration

    public init(configuration: AnalysisConfiguration = AnalysisConfiguration()) {
        self.configuration = configuration
    }

    /// All nights that contain at least some sleep, oldest first.
    public func nights(from samples: [SleepSample]) -> [SleepNight] {
        let calendar = configuration.calendar
        var groups: [NightID: [SleepSample]] = [:]
        for sample in samples where sample.duration > 0 {
            let midpoint = sample.start.addingTimeInterval(sample.duration / 2)
            groups[NightID.containing(midpoint, calendar: calendar), default: []].append(sample)
        }
        return groups.compactMap { analyzeNight(id: $0.key, samples: $0.value) }.sorted { $0.id < $1.id }
    }

    /// Builds one night, or nil when no source recorded any sleep.
    public func analyzeNight(id: NightID, samples rawSamples: [SleepSample]) -> SleepNight? {
        let samples = Self.removingDuplicates(rawSamples)
        let inBed = samples.filter { $0.stage == .inBed }.map(\.interval)
        let stageSamples = samples.filter { $0.stage != .inBed }

        let bySource = Dictionary(grouping: stageSamples, by: \.source)
        guard let primary = choosePrimarySource(bySource) else { return nil }
        let segments = Self.resolveTimeline(bySource[primary] ?? [])

        let asleepSegments = segments.filter { $0.stage.isAsleep }
        guard let onset = asleepSegments.first?.start, let finalWake = asleepSegments.last?.end else { return nil }

        var durations: [SleepStage: TimeInterval] = [:]
        for segment in segments { durations[segment.stage, default: 0] += segment.duration }
        let totalSleep = asleepSegments.reduce(0) { $0 + $1.duration }

        let awakeInside = segments.filter { $0.stage == .awake && $0.start >= onset && $0.end <= finalWake }
        let waso = awakeInside.reduce(0) { $0 + $1.duration }
        let awakenings = awakeInside.filter { $0.duration >= configuration.minimumAwakeningDuration }.count

        let timeInBed: TimeInterval? = inBed.isEmpty
            ? nil
            : IntervalMath.coveredDuration(inBed + [DateInterval(start: onset, end: finalWake)])

        let others = bySource.keys
            .filter { $0 != primary && (bySource[$0] ?? []).contains { $0.stage.isAsleep } }
            .sorted { $0.name < $1.name }

        return SleepNight(
            id: id,
            segments: segments,
            inBedIntervals: IntervalMath.union(inBed),
            primarySource: primary,
            otherSources: others,
            sleepOnset: onset,
            finalWake: finalWake,
            totalSleep: totalSleep,
            timeInBed: timeInBed,
            awakeDuringSleep: waso,
            totalAwakeRecorded: durations[.awake] ?? 0,
            awakenings: awakenings,
            stageDurations: durations
        )
    }

    // MARK: - Steps

    static func removingDuplicates(_ samples: [SleepSample]) -> [SleepSample] {
        struct Key: Hashable { let start: Date; let end: Date; let stage: SleepStage; let source: SourceInfo }
        var seen = Set<Key>()
        var result: [SleepSample] = []
        for sample in samples {
            if seen.insert(Key(start: sample.start, end: sample.end, stage: sample.stage, source: sample.source)).inserted {
                result.append(sample)
            }
        }
        return result
    }

    func choosePrimarySource(_ bySource: [SourceInfo: [SleepSample]]) -> SourceInfo? {
        let candidates = bySource.filter { $0.value.contains { $0.stage.isAsleep } }
        guard !candidates.isEmpty else { return nil }

        for key in configuration.sourcePreference {
            // Prefer the live copy over an exported copy of the same source.
            let matches = candidates.keys.filter { $0.preferenceKey == key }
            if let best = matches.sorted(by: { $0.provenance == .healthKit && $1.provenance != .healthKit }).first {
                return best
            }
        }

        func rank(_ source: SourceInfo) -> (Int, Int, Int, TimeInterval) {
            let samples = candidates[source] ?? []
            let measured = source.provenance.isMeasuredByWearable ? 1 : 0
            let staged = samples.contains { $0.stage.isSpecificStage } ? 1 : 0
            let live = source.provenance == .healthKit ? 1 : 0
            let asleep = IntervalMath.coveredDuration(samples.filter { $0.stage.isAsleep }.map(\.interval))
            return (measured, staged, live, asleep)
        }
        return candidates.keys.max { a, b in
            let ra = rank(a), rb = rank(b)
            if ra != rb { return ra < rb }
            return a.name > b.name // deterministic tie-break
        }
    }

    /// Splits time at every record boundary and keeps the highest-priority stage covering each piece,
    /// then merges neighbouring pieces with the same stage. Gaps with no record stay gaps.
    public static func resolveTimeline(_ samples: [SleepSample]) -> [StageSegment] {
        let usable = samples.filter { $0.stage != .inBed && $0.duration > 0 }
        guard !usable.isEmpty else { return [] }
        let boundaries = Array(Set(usable.flatMap { [$0.start, $0.end] })).sorted()
        let sortedSamples = usable.sorted { $0.start < $1.start }

        var pieces: [StageSegment] = []
        var active: [SleepSample] = []
        var nextIndex = 0
        for i in 0..<(boundaries.count - 1) {
            let a = boundaries[i], b = boundaries[i + 1]
            while nextIndex < sortedSamples.count && sortedSamples[nextIndex].start <= a {
                active.append(sortedSamples[nextIndex])
                nextIndex += 1
            }
            active.removeAll { $0.end <= a }
            let covering = active.filter { $0.start <= a && $0.end >= b }
            // Highest priority wins; between equal priorities the later-starting (more nested) record wins.
            guard let winner = covering.max(by: { a, b in
                if a.stage.resolutionPriority != b.stage.resolutionPriority {
                    return a.stage.resolutionPriority < b.stage.resolutionPriority
                }
                return a.start < b.start
            }) else { continue }
            if let last = pieces.last, last.stage == winner.stage, last.end == a {
                pieces[pieces.count - 1].end = b
            } else {
                pieces.append(StageSegment(start: a, end: b, stage: winner.stage))
            }
        }
        return pieces
    }
}
