import SleepKit
import SwiftUI

struct SleepInsightCard: View {
    let insight: SleepInsight
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(color)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(insight.title).font(.subheadline.weight(.semibold))
                    Text(insight.detail).font(.subheadline).foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Badge(text: insight.basis == .measured ? "Based on recorded data" : "Based on iPhone estimates",
                              color: insight.basis == .measured ? .secondary : .orange)
                        if !insight.evidence.isEmpty {
                            Button(expanded ? "Hide numbers" : "Show numbers") { withAnimation { expanded.toggle() } }
                                .font(.caption)
                        }
                    }
                    if expanded {
                        ForEach(insight.evidence, id: \.self) { Text("• \($0)").font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var icon: String {
        switch insight.tone {
        case .positive: "arrow.up.heart.fill"
        case .negative: "exclamationmark.circle.fill"
        case .neutral: "lightbulb.fill"
        }
    }

    private var color: Color {
        switch insight.tone {
        case .positive: .green
        case .negative: .orange
        case .neutral: Theme.accent
        }
    }
}
