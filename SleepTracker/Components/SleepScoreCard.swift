import SleepKit
import SwiftUI

/// Circular score with the three category bars. Tapping opens a full explanation.
struct SleepScoreCard: View {
    let record: NightRecord
    var previous: NightRecord?
    @State private var showingDetails = false

    var body: some View {
        Card(title: "Sleep Score", symbol: "moon.stars.fill") {
            badges
        } content: {
            if let score = record.score {
                HStack(alignment: .center, spacing: 20) {
                    ScoreRing(score: score.total, band: score.band)
                        .frame(width: 128, height: 128)
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(score.components, id: \.kind) { component in
                            ComponentBar(component: component)
                        }
                    }
                }
                HStack {
                    Text(score.band.displayName).font(.headline).foregroundStyle(Theme.color(for: score.band))
                    if let change = change(score) {
                        Text(change).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("How it's scored") { showingDetails = true }.font(.subheadline)
                }
            } else {
                Text("No sleep recorded for this night, so there is nothing to score.").foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showingDetails) {
            if let score = record.score { ScoreExplanationSheet(score: score, record: record) }
        }
    }

    @ViewBuilder private var badges: some View {
        if let score = record.score {
            HStack(spacing: 4) {
                if score.isEstimated { Badge(text: "Estimated", color: .orange) }
                if score.isProvisional { Badge(text: "Provisional", color: .secondary) }
            }
        }
    }

    private func change(_ score: SleepScore) -> String? {
        guard let prior = previous?.score else { return nil }
        let delta = score.total - prior.total
        return delta == 0 ? "Same as the night before" : "\(delta > 0 ? "+" : "−")\(abs(delta)) vs the night before"
    }
}

struct ScoreRing: View {
    let score: Int
    let band: ScoreBand
    var lineWidth: CGFloat = 14
    @State private var progress: Double = 0

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Theme.scoreGradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(score)").font(.system(size: 40, weight: .bold, design: .rounded)).contentTransition(.numericText())
                Text("of 100").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.9)) { progress = Double(score) / 100 } }
        .onChange(of: score) { _, new in withAnimation(.easeOut(duration: 0.6)) { progress = Double(new) / 100 } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sleep score \(score) out of 100, \(band.displayName)")
    }
}

struct ComponentBar: View {
    let component: ScoreComponent

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(component.title).font(.caption.weight(.semibold))
                Spacer()
                Text(component.isAvailable ? "\(component.roundedPoints)/\(Int(component.maxPoints))" : "—/\(Int(component.maxPoints))")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15))
                    Capsule().fill(Theme.accent.gradient)
                        .frame(width: geo.size.width * (component.isAvailable ? component.points / component.maxPoints : 0))
                }
            }
            .frame(height: 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(component.title): \(component.isAvailable ? "\(component.roundedPoints) of \(Int(component.maxPoints)) points" : "not enough data")")
    }
}

struct ScoreExplanationSheet: View {
    let score: SleepScore
    let record: NightRecord
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        ScoreRing(score: score.total, band: score.band, lineWidth: 10).frame(width: 80, height: 80)
                        VStack(alignment: .leading) {
                            Text(score.band.displayName).font(.title3.bold())
                            Text("Bands: Very Low 0–40, Low 41–60, OK 61–80, High 81–95, Very High 96–100.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                ForEach(score.components, id: \.kind) { c in
                    Section("\(c.title) · \(c.isAvailable ? "\(c.roundedPoints)" : "—") of \(Int(c.maxPoints)) points") {
                        Text(c.explanation)
                    }
                }
                Section("About this score") {
                    Text("This is an Apple-inspired score, not Apple's official Sleep Score. Apple publishes the three categories (duration 50, bedtime 30, interruptions 20 points) but not the formulas inside them, so the formulas above are this app's own and are applied the same way every night.")
                    if score.isProvisional {
                        Text("Provisional: bedtime consistency needs at least 3 earlier nights or a sleep schedule, so the total was scaled from the other two categories.")
                    }
                    if score.isEstimated {
                        Text("Estimated: this night was estimated from the iPhone's motion sensor, which is less accurate than a wearable.")
                    }
                    Text("Source: \(record.night.primarySource.name) (\(record.night.primarySource.provenance.displayName))")
                }
            }
            .navigationTitle("Sleep Score")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

struct Badge: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}
