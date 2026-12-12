import Foundation
import Observation
import SleepKit

/// Imports an Apple Health export.xml. This path needs no HealthKit entitlement, so it works even when
/// sideloading strips HealthKit from the app.
@MainActor
@Observable
final class HealthExportImporter {
    enum Phase: Equatable {
        case idle
        case reading(records: Int)
        case saving
        case finished(summary: String)
        case failed(String)
    }

    private(set) var phase: Phase = .idle

    var isBusy: Bool {
        switch phase {
        case .reading, .saving: true
        default: false
        }
    }

    /// - Parameter months: how far back to import (nil = everything).
    func importFile(at url: URL, months: Int?, into store: SleepDataStore) async {
        phase = .reading(records: 0)
        let since = months.flatMap { Calendar.current.date(byAdding: .month, value: -$0, to: .now) }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        let progress: @Sendable (Int) -> Void = { [weak self] count in
            Task { @MainActor in self?.phase = .reading(records: count) }
        }
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try HealthExportParser.parse(url: url, since: since, progress: progress)
            }.value
            phase = .saving
            try await store.importHealthExport(result)
            let nights = SleepAnalysisEngine().nights(from: result.sleepSamples).count
            phase = .finished(summary: Self.summary(result, nights: nights, months: months))
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func reset() { phase = .idle }

    /// Explains what was found, including why nothing was imported when that happens.
    static func summary(_ r: HealthExportResult, nights: Int, months: Int?) -> String {
        var lines: [String] = []
        lines.append("Read \(r.recordsScanned.formatted()) records from the file.")
        if r.sleepRecordsInFile == 0 {
            lines.append("The export contains no sleep records at all, so there was nothing to import. Check in the Health app under Browse › Sleep that sleep data exists, and that your watch app is allowed to write Sleep (Settings › Health › Data Access & Devices).")
        } else {
            let sources = r.sleepSources.sorted { $0.value > $1.value }.map { "\($0.key) (\($0.value))" }.joined(separator: ", ")
            lines.append("Sleep records in the file: \(r.sleepRecordsInFile.formatted()) from \(sources).")
            if let newest = r.newestSleepRecord {
                lines.append("Newest sleep record: \(newest.formatted(date: .abbreviated, time: .shortened)).")
            }
            if r.sleepSamples.isEmpty, let months {
                lines.append("None are from the last \(months) months, so none were imported. Choose a longer period or Everything.")
            }
        }
        lines.append("Imported \(r.sleepSamples.count.formatted()) sleep records covering \(nights) nights and \(r.metricSamples.count.formatted()) overnight measurements.")
        if r.unreadableRecords > 0 { lines.append("Skipped \(r.unreadableRecords) records that couldn't be read.") }
        return lines.joined(separator: "\n")
    }
}
