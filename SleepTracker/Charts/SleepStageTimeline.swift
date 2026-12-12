import Charts
import SleepKit
import SwiftUI

/// Hypnogram: one lane per stage, time across. Selecting a stage dims the others; dragging shows the
/// stage at that moment.
struct SleepStageTimeline: View {
    let night: SleepNight
    @Binding var selectedStage: SleepStage?
    var compact = false
    @State private var scrubDate: Date?

    private var lanes: [SleepStage] {
        night.hasStageData ? SleepStage.timelineOrder : [.awake, .asleepUnspecified]
    }

    private func laneName(_ stage: SleepStage) -> String {
        stage == .asleepUnspecified ? (night.isEstimated ? "Asleep (est.)" : "Asleep") : stage.displayName
    }

    private var scrubSegment: StageSegment? {
        guard let scrubDate else { return nil }
        return night.segments.first { $0.start <= scrubDate && $0.end > scrubDate }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !compact {
                HStack {
                    if let segment = scrubSegment {
                        Text("\(laneName(segment.stage)) · \(Fmt.time(segment.start))–\(Fmt.time(segment.end)) · \(Fmt.duration(segment.duration))")
                    } else if let stage = selectedStage {
                        Text("\(laneName(stage)): \(Fmt.duration(night.duration(of: stage)))")
                    } else {
                        Text("\(Fmt.time(night.timelineStart)) – \(Fmt.time(night.timelineEnd))")
                    }
                }
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(.secondary)
                .animation(.none, value: scrubDate)
            }
            Chart {
                ForEach(night.segments) { segment in
                    if lanes.contains(segment.stage) {
                        RectangleMark(
                            xStart: .value("Start", segment.start),
                            xEnd: .value("End", max(segment.end, segment.start.addingTimeInterval(45))),
                            y: .value("Stage", laneName(segment.stage)),
                            height: .ratio(0.78)
                        )
                        .foregroundStyle(Theme.color(for: segment.stage).gradient)
                        .opacity(selectedStage == nil || selectedStage == segment.stage ? 1 : 0.18)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                }
                if let scrubDate {
                    RuleMark(x: .value("Time", scrubDate)).foregroundStyle(.secondary).lineStyle(StrokeStyle(lineWidth: 1, dash: [3]))
                }
            }
            .chartYScale(domain: lanes.map(laneName))
            .chartXScale(domain: night.timelineStart...night.timelineEnd)
            .chartXAxis {
                AxisMarks(values: .stride(by: .hour, count: compact ? 2 : 1)) { _ in
                    AxisGridLine().foregroundStyle(Color.secondary.opacity(0.2))
                    AxisValueLabel(format: .dateTime.hour())
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisValueLabel().font(.caption2.weight(.medium))
                }
            }
            .chartXSelection(value: $scrubDate)
            .frame(height: compact ? 110 : 190)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilitySummary)
        }
    }

    private var accessibilitySummary: String {
        let parts = lanes.map { "\(laneName($0)) \(Fmt.duration(night.duration(of: $0)))" }
        return "Sleep stages from \(Fmt.time(night.timelineStart)) to \(Fmt.time(night.timelineEnd)). " + parts.joined(separator: ", ")
    }
}
