import SwiftUI

struct OnboardingView: View {
    @Environment(AppPreferences.self) private var preferences
    @Environment(SleepDataStore.self) private var store
    @State private var page = 0
    @State private var mode: DataMode = .appleHealth

    var body: some View {
        TabView(selection: $page) {
            welcome.tag(0)
            privacy.tag(1)
            modeChoice.tag(2)
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .indexViewStyle(.page(backgroundDisplayMode: .always))
        .screenBackground()
    }

    private var welcome: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "moon.stars.fill").font(.system(size: 72)).foregroundStyle(Theme.scoreGradient)
            Text("Sleep Tracker").font(.largeTitle.bold())
            Text("Sleep stages, an Apple-inspired sleep score, overnight vitals, schedules and trends, built from your own recorded data.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal, 32)
            Spacer()
            Button("Continue") { withAnimation { page = 1 } }.buttonStyle(.borderedProminent).controlSize(.large)
            Spacer().frame(height: 60)
        }
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            Image(systemName: "lock.shield.fill").font(.system(size: 56)).foregroundStyle(Theme.accent)
            Text("Your data stays on this iPhone").font(.title.bold())
            Label("Sleep and health records are stored only on this device. Nothing is uploaded, and there are no analytics or ads.", systemImage: "iphone")
            Label("Nothing is invented. When a measurement isn't available, the app says so instead of estimating it.", systemImage: "checkmark.seal")
            Label("Estimates from the iPhone's sensors are always labelled as estimates.", systemImage: "tag")
            Label("You can delete everything at any time in Settings.", systemImage: "trash")
            Spacer()
            Button("Continue") { withAnimation { page = 2 } }.buttonStyle(.borderedProminent).controlSize(.large).frame(maxWidth: .infinity)
            Spacer().frame(height: 60)
        }
        .padding(.horizontal, 28)
    }

    private var modeChoice: some View {
        VStack(spacing: 16) {
            Spacer()
            Text("How will you track sleep?").font(.title.bold())
            ForEach(DataMode.allCases) { option in
                Button { mode = option } label: {
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: option.symbol).font(.title2).frame(width: 32)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(option == .iPhoneOnly ? "Mode A · iPhone Only" : "Mode B · Apple Health").font(.headline)
                            Text(option.subtitle).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                        }
                        Spacer()
                        Image(systemName: mode == option ? "checkmark.circle.fill" : "circle").foregroundStyle(Theme.accent)
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
            }
            Text("You can switch modes later in Settings.").font(.footnote).foregroundStyle(.secondary)
            Spacer()
            Button(mode == .appleHealth ? "Connect Apple Health" : "Get Started") {
                preferences.dataMode = mode
                preferences.hasCompletedOnboarding = true
                Task {
                    if mode == .appleHealth { await store.connectAppleHealth() }
                    await store.reload()
                }
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
            Spacer().frame(height: 60)
        }
        .padding(.horizontal, 24)
    }
}
