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
            phase = .finished(summary: "Imported \(result.sleepSamples.count) sleep records covering \(nights) nights and \(result.metricSamples.count) overnight measurements.")
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func reset() { phase = .idle }
}
