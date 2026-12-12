import SleepKit
import SwiftUI

/// The app's visual language: a night-sky palette with one colour per sleep stage.
enum Theme {
    static let accent = Color(red: 0.42, green: 0.40, blue: 0.95)
    static let accentSecondary = Color(red: 0.30, green: 0.72, blue: 0.95)

    static func color(for stage: SleepStage) -> Color {
        switch stage {
        case .awake: Color(red: 1.00, green: 0.50, blue: 0.42)
        case .rem: Color(red: 0.36, green: 0.82, blue: 0.96)
        case .core: Color(red: 0.25, green: 0.48, blue: 0.98)
        case .deep: Color(red: 0.42, green: 0.27, blue: 0.86)
        case .asleepUnspecified: Color(red: 0.40, green: 0.56, blue: 0.96)
        case .inBed: Color.gray.opacity(0.35)
        }
    }

    static func color(for metric: MetricKind) -> Color {
        switch metric {
        case .heartRate: Color(red: 1.0, green: 0.33, blue: 0.40)
        case .respiratoryRate: Color(red: 0.32, green: 0.78, blue: 0.85)
        case .wristTemperature: Color(red: 1.0, green: 0.62, blue: 0.25)
        case .oxygenSaturation: Color(red: 0.36, green: 0.66, blue: 1.0)
        case .heartRateVariability: Color(red: 0.62, green: 0.45, blue: 0.98)
        case .breathingDisturbances: Color(red: 0.45, green: 0.75, blue: 0.55)
        }
    }

    static func symbol(for metric: MetricKind) -> String {
        switch metric {
        case .heartRate: "heart.fill"
        case .respiratoryRate: "lungs.fill"
        case .wristTemperature: "thermometer.medium"
        case .oxygenSaturation: "drop.fill"
        case .heartRateVariability: "waveform.path.ecg"
        case .breathingDisturbances: "wind"
        }
    }

    static func color(for band: ScoreBand) -> Color {
        switch band {
        case .veryLow: Color(red: 1.0, green: 0.42, blue: 0.40)
        case .low: Color(red: 1.0, green: 0.65, blue: 0.30)
        case .ok: Color(red: 0.95, green: 0.82, blue: 0.30)
        case .high: Color(red: 0.40, green: 0.80, blue: 0.62)
        case .veryHigh: Color(red: 0.36, green: 0.78, blue: 0.96)
        }
    }

    static var scoreGradient: AngularGradient {
        AngularGradient(colors: [accentSecondary, accent, Color(red: 0.62, green: 0.40, blue: 0.95), accentSecondary], center: .center)
    }

    /// The soft gradient behind each screen.
    static var backgroundGradient: LinearGradient {
        LinearGradient(colors: [accent.opacity(0.18), Color(.systemGroupedBackground).opacity(0)], startPoint: .top, endPoint: .center)
    }
}

/// Rounded card container used by every dashboard section.
struct Card<Content: View, Accessory: View>: View {
    var title: String?
    var symbol: String?
    var tint: Color = Theme.accent
    @ViewBuilder var accessory: () -> Accessory
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if title != nil || symbol != nil {
                HStack(spacing: 6) {
                    if let symbol { Image(systemName: symbol).foregroundStyle(tint) }
                    if let title { Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(tint) }
                    Spacer(minLength: 0)
                    accessory()
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

extension Card where Accessory == EmptyView {
    init(title: String? = nil, symbol: String? = nil, tint: Color = Theme.accent, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.symbol = symbol
        self.tint = tint
        self.accessory = { EmptyView() }
        self.content = content
    }
}

/// Screen background used by each tab.
struct ScreenBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(alignment: .top) {
                ZStack(alignment: .top) {
                    Color(.systemGroupedBackground)
                    Theme.backgroundGradient.frame(height: 360)
                }
                .ignoresSafeArea()
            }
    }
}

extension View {
    func screenBackground() -> some View { modifier(ScreenBackground()) }
}
