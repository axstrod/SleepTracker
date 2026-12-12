import Charts
import SleepKit
import SwiftUI

/// Snoring, coughs and loud moments picked up by the iPhone during the night.
struct SoundCard: View {
    let report: SoundReport
    let night: SleepNight?

    var body: some View {
        Card(title: "Sounds", symbol: "waveform", tint: .teal) {
            Badge(text: "iPhone microphone", color: .teal)
        } content: {
            HStack(alignment: .top, spacing: 20) {
                if report.snoringAnalysed {
                    Stat(label: "Snoring", value: Fmt.duration(report.snoringTime))
                    if let night, let share = report.snoringShare(of: night) {
                        Stat(label: "Of time asleep", value: Fmt.percent(share))
                    }
                    Stat(label: "Coughs", value: "\(report.coughs)")
                }
                Stat(label: "Loud moments", value: "\(report.loudEvents.count)")
            }
            Chart {
                ForEach(report.snoringPeriods) { p in
                    RectangleMark(xStart: .value("Start", p.start), xEnd: .value("End", p.end))
                        .foregroundStyle(Color.teal.opacity(0.2))
                }
                ForEach(report.levels, id: \.start) { e in
                    if let level = e.soundLevel {
                        LineMark(x: .value("Time", e.start), y: .value("dBFS", level))
                            .foregroundStyle(Color.teal)
                            .interpolationMethod(.monotone)
                    }
                }
                ForEach(report.loudEvents, id: \.self) { t in
                    PointMark(x: .value("Time", t), y: .value("dBFS", report.levels.first { $0.start == t }?.soundPeak ?? 0))
                        .foregroundStyle(.orange)
                        .symbolSize(20)
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis { AxisMarks(values: .stride(by: .hour, count: 2)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.hour()) } }
            .frame(height: 120)
            .accessibilityLabel("Room sound level through the night with \(report.snoringPeriods.count) snoring periods")
            if !report.snoringAnalysed {
                Text("Only loudness was measured. Turn on snoring detection when you start a session.").font(.footnote).foregroundStyle(.secondary)
            }
            Text("Shaded: snoring. Orange: moments 15 dB or more above the room's usual level. Detected on this iPhone by Apple's built-in sound recognition; no audio is saved. Snoring detection isn't a medical test.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}
