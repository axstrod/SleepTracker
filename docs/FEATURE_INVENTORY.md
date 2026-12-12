# Verified feature inventory

Research date: 11 December 2026. This inventory was written before implementation (steps 1–4 of the
development sequence). Every row says where the fact came from. "Not published" means Apple has not
documented it, so this app does not pretend to know it.

## 1. What Apple Watch measures during sleep

| Measurement | How Apple collects it | Hardware | Readable by a third-party app? |
|---|---|---|---|
| Sleep / wake and stages (Awake, REM, Core, Deep) | 3-axis accelerometer (gross movement and breathing motion), 30-second epochs, neural-network classifier; 2025 update uses foundation models trained on the Apple Heart and Movement Study. Core = AASM N1+N2, Deep = N3. Sessions of 1–3 h get sleep/wake only, > 3 h get full staging. [Apple white paper, Oct 2025] | Apple Watch | Yes, HealthKit `sleepAnalysis` with `asleepREM / asleepCore / asleepDeep / awake / asleepUnspecified / inBed` |
| Reported stage accuracy | 4-stage kappa 0.68 vs polysomnography (was 0.63); sleep sensitivity 96.8 %, specificity 78.9 %; wake accuracy 79 %. Vendor-reported. [white paper] | — | The app shows these as context, never as a per-night confidence |
| Sleep Score (0–100) | Duration 50 pts, Bedtime consistency 30 pts (sleep onset vs the previous 13 nights), Interruptions 20 pts (how often and how long you wake). Bands since watchOS 26.2: Very Low 0–40, Low 41–60, OK 61–80, High 81–95, Very High 96–100. Within-component formulas are **not published**. [Apple Watch User Guide; MacRumors 26.2] | Apple Watch S6+/SE2+/Ultra, iPhone 11+ on iOS 26 | **No.** Apple has no public API for the score [Apple Developer Forums "Sleep Score API access"]. This app computes its own, clearly labelled "Apple-inspired" score |
| Sleeping heart rate | Optical HR sensor | Apple Watch | Yes, `heartRate` (count/min) |
| Respiratory rate | Accelerometer, during sleep | Apple Watch | Yes, `respiratoryRate` (count/min) |
| Wrist temperature | Two temperature sensors, nightly value; Health shows deviation from a personal baseline, baseline needs ~5 nights | Series 8+ / Ultra | Yes, `appleSleepingWristTemperature` (°C). Apple's own baseline is **not** exposed, so the app computes its own baseline and labels it |
| Blood oxygen | Red/IR optical sensor, periodic background readings. US units sold after 18 Jan 2024 compute it on iPhone and show it only in Health | Series 6+ (not SE) | Yes, `oxygenSaturation` (fraction) when present |
| Heart rate variability | Optical, SDNN | Apple Watch | Yes, `heartRateVariabilitySDNN` (ms) |
| Breathing disturbances (sleep apnea notification) | Accelerometer | S9+/S10/S11/Ultra 2+ | Yes, `appleSleepingBreathingDisturbances`; the app shows the values only, never a diagnosis |
| Vitals typical range and outliers | Needs 7 nights; outlier = outside your typical range; exact range **not published**. Metrics: HR, respiratory rate, blood oxygen, wrist temperature, sleep duration [Apple support 120142] | Apple Watch | Range not readable; the app computes its own (10th–90th percentile of the last 28 nights, ≥ 7 nights) and labels it |

## 2. Sleep schedule features (iPhone Health / Sleep)

| Apple feature | Third-party equivalent | Status in this app |
|---|---|---|
| Bedtime, wake time, sleep goal, per-weekday schedules | Own schedule model | Implemented |
| Read Apple's existing Sleep schedule | **No public API** (HealthKit does not expose it) | Not possible. The app keeps its own schedule |
| Wind Down and bedtime reminders | UserNotifications, repeating calendar triggers | Implemented |
| Wake-up alarm | AlarmKit (iOS 26), needs only `NSAlarmKitUsageDescription`, no special entitlement | Implemented |
| Sleep Focus turning on at bedtime | Apps cannot turn a Focus on or off | Not possible. The app shows how to set Sleep Focus to the same times in Settings |
| Scheduled vs actual sleep, adherence | Computed from schedule + recorded nights | Implemented |

## 3. What an iPhone alone can measure (Mode A)

| Capability | Verdict |
|---|---|
| Accelerometer while the app runs | Available. iOS suspends apps in the background, so overnight recording works only while the app stays alive: screen-on bedside mode (charger), or with microphone monitoring on (audio background mode keeps the app running) |
| Sleep/wake estimate from mattress movement | Possible but **estimated**, lower accuracy than a wrist device. Shown as "Estimated asleep / awake" |
| REM / Core / Deep | **Not possible** from a phone. Shown as unavailable, never estimated |
| Heart rate, respiratory rate, SpO2, wrist temperature | **Not possible** from an iPhone overnight (the camera method needs a finger on the lens). Shown as unavailable |
| Environmental sound | Possible with explicit microphone permission. Only loudness levels are processed on-device; no audio is stored or sent |
| Sleep score | Computed from estimated data and labelled "estimated" |

## 4. What can be imported (Mode B)

| Source | What arrives | Notes |
|---|---|---|
| Apple Watch via HealthKit | Stages, HR, RR, wrist temp, SpO2, HRV, breathing disturbances | Full dashboard |
| COROS (John's Vertex) via the COROS app's Apple Health sync | Sleep Analysis and heart rate per COROS support docs. Whether COROS writes REM/Core/Deep is not documented | Handled generically: stages shown if present, otherwise "Asleep" only, and stage charts show "unavailable for this source" |
| Apple Health export file (export.xml) | Same records as HealthKit | Fallback that needs no HealthKit entitlement (see section 5) |

## 5. Installation constraint: free Apple ID + Sideloadly

- Apps signed with a free Apple ID expire after 7 days and must be re-sideloaded. Data stored in the app survives a re-install over the top of the same bundle ID.
- **HealthKit is at risk.** Apple's capability table reportedly allows HealthKit for free personal teams when Xcode signs the app, but sideloading tools re-sign with a profile that does not request the HealthKit capability, so the entitlement is dropped and iOS reports "Missing com.apple.developer.healthkit entitlement" (observed with Sideloadly in droidsam1/overreach#63, and explained for SideStore in scootsy/HIIT#16). Not yet tested on John's phone.
- Consequence: the app detects a missing HealthKit entitlement and says so. The **Health export import** gives the full Mode B dashboard without HealthKit: Health app → profile → Export All Health Data → unzip in Files → pick `export.xml` in this app. It is a manual import, not automatic sync.
- Ways to get live HealthKit sync: sign with Xcode on a Mac (free personal team), or a paid Apple Developer account.
- HealthKit background delivery needs its own entitlement; it is enabled only when signing keeps it, otherwise the app syncs whenever it is opened.

## 6. Feature status at a glance

| Feature | iPhone only (A) | Apple Health (B) |
|---|---|---|
| Sleep timeline (Awake/REM/Core/Deep) | Asleep/awake estimate only | Yes |
| Awakenings, time awake | Estimated | Yes |
| Apple-inspired sleep score | Estimated | Yes |
| Heart rate, respiratory rate, wrist temp, SpO2, HRV | Unavailable | Yes, when the source wrote them |
| Schedule, reminders, alarms, adherence | Yes | Yes |
| Trends, comparisons, insights | Yes, for collected data | Yes |

## Sources
- Apple, *Estimating Sleep Stages from Apple Watch*, Oct 2025: https://www.apple.com/kr/health/pdf/Estimating_Sleep_Stages_from_Apple_Watch_Oct_2025.pdf
- Apple Watch User Guide, *View your sleep score and sleep history*: https://support.apple.com/en-ng/guide/watch/view-your-sleep-score-and-sleep-history-apded441a669/watchos
- Apple, *Track your sleep on Apple Watch and use Sleep on iPhone*: https://support.apple.com/en-asia/108906
- Apple, *Track your overnight vitals with Apple Watch*: https://support.apple.com/120142
- MacRumors, *watchOS 26.2 updates Sleep Score ranges*: https://www.macrumors.com/2025/11/04/watchos-26-2-updates-sleep-score-ranges/
- AppleInsider, *How Sleep Score works*: https://appleinsider.com/articles/25/09/12/how-sleep-score-works-on-apple-watch-with-watchos-26
- Apple Developer Forums, *Sleep Score API access*: https://developer.apple.com/forums/thread/800403
- Apple Developer Forums, AlarmKit entitlement: https://developer.apple.com/forums/thread/797950
- COROS, *Connecting Apple Health with COROS App*: https://support.coros.com/hc/en-us/articles/360041549551
- Sideloading and HealthKit: https://github.com/droidsam1/overreach/pull/63 , https://github.com/scootsy/HIIT/pull/16
- GitHub-hosted macOS 26 runners: https://github.blog/changelog/2026-02-26-macos-26-is-now-generally-available-for-github-hosted-runners/
