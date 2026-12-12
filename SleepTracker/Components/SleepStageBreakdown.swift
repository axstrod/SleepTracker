import SleepKit
import SwiftUI

/// Time and share of sleep in each stage. Tapping a row selects that stage (and highlights it in the timeline).
struct SleepStageBreakdown: View {
    let night: SleepNight
    @Binding var selectedStage: SleepStage?

    private var stages: [SleepStage] {
        night.hasStageData ? [.awake, .rem, .core, .deep] : [.awake, .asleepUnspecified]
    }

    var body: some View {
        VStack(spacing: 10) {
            ForEach(stages, id: \.self) { stage in
                Button {
                    withAnimation(.snappy) { selectedStage = selectedStage == stage ? nil : stage }
                } label: {
                    row(stage)
                }
                .buttonStyle(.plain)
            }
            if !night.hasStageData {
                Label(night.isEstimated
                      ? "REM, Core and Deep can't be measured by an iPhone, so they are not shown."
                      : "\(night.primarySource.name) didn't record sleep stages for this night, so REM, Core and Deep are unavailable.",
                      systemImage: "info.circle")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func row(_ stage: SleepStage) -> some View {
        let duration = night.duration(of: stage)
        let share: Double? = stage == .awake ? night.percentAwake : night.percentOfSleep(stage)
        let isSelected = selectedStage == stage
        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 3).fill(Theme.color(for: stage)).frame(width: 6, height: 28)
            Text(stage == .asleepUnspecified && night.isEstimated ? "Asleep (est.)" : stage.displayName)
                .font(.subheadline.weight(.medium))
            Spacer()
            Text(Fmt.duration(duration)).font(.subheadline.monospacedDigit())
            Text(share.map(Fmt.percent) ?? "—")
                .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
        .padding(.vertical, 4).padding(.horizontal, 8)
        .background(isSelected ? Theme.color(for: stage).opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stage.displayName), \(Fmt.duration(duration))\(share.map { ", \(Fmt.percent($0))" } ?? "")")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
