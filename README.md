# Sleep Tracker

A native SwiftUI iPhone app that brings as much of the Apple Watch sleep experience to the iPhone as
the platform allows: sleep stages, an Apple-inspired sleep score, overnight vitals, schedules with
reminders and alarms, trends, comparisons and insights. Data stays on the phone.

- **Mode A · iPhone Only**: estimates asleep/awake from bed movement (optional room-sound levels).
  No stages or vitals, because a phone can't measure them.
- **Mode B · Apple Health**: reads sleep stages and overnight vitals written by Apple Watch, COROS
  or any other source, live through HealthKit or from an Apple Health export file.

See [docs/FEATURE_INVENTORY.md](docs/FEATURE_INVENTORY.md) for what is and isn't possible and why,
and [docs/CALCULATIONS.md](docs/CALCULATIONS.md) for every formula.

## Install on iPhone with Sideloadly (no Mac needed)
1. Open the latest successful run under **Actions › Build and test** and download the
   `SleepTracker-ipa` artifact (or the `latest` release once `main` is built). Unzip it to get
   `SleepTracker.ipa`.
2. In Sideloadly, connect the iPhone, drag in the .ipa, enter your Apple ID and press Start.
3. On the iPhone: Settings › General › VPN & Device Management › trust your Apple ID. Turn on
   Developer Mode if asked (Settings › Privacy & Security › Developer Mode).
4. A free Apple ID signature lasts **7 days**. Re-install the same way before it expires; your data
   is kept when you install over the existing app.

**Apple Health with a free Apple ID:** sideloading tools generally drop the HealthKit entitlement, so
live HealthKit sync may not work in a Sideloadly install. The app detects this and says so. Use
**Settings › Apple Health › Import a Health export** instead, which needs no entitlement. Live sync
works when the app is signed in Xcode (free personal team) or with a paid developer account.

Requires iOS 26 (iPhone 11 or later).

## Project layout
```
Packages/SleepKit      Calculations (Foundation only) + unit tests: swift test --package-path Packages/SleepKit
SleepTracker/
  App                  Entry point, startup, data protection
  Models               Modes and preferences
  Persistence          SwiftData models and the SampleStore actor
  HealthKit            HealthKitManager and type/unit mapping
  Services             SleepDataStore, Health export import, iPhone recorder, motion/sound capture
  SleepAnalysis        (lives in SleepKit; see above)
  Notifications        Wind Down/bedtime reminders, AlarmKit wake alarms
  ViewModels           Night selection, trends, schedule editing
  Views / Components / Charts   SwiftUI screens, cards and Swift Charts
  Utilities            Theme and formatting
  Resources            Assets, entitlements, Info.plist, privacy manifest
SleepTrackerTests      App integration tests (HealthKit mapping, persistence, reminders)
project.yml            XcodeGen spec (xcodegen generate → SleepTracker.xcodeproj)
```

## Building on a Mac
`brew install xcodegen && xcodegen generate && open SleepTracker.xcodeproj`, select your team under
Signing & Capabilities, and run on your iPhone.
