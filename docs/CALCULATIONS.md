# How every number is calculated

All calculations live in `Packages/SleepKit` and are covered by unit tests in
`Packages/SleepKit/Tests`. Nothing is estimated unless the screen says "estimated".

## Nights
- A night is identified by the day you woke up. Every sleep record whose midpoint falls between
  noon the day before and noon that day belongs to it (local time; DST handled by the calendar, so
  durations are real elapsed seconds).
- Exact duplicate records (same start, end, stage, source) are dropped.
- **One primary source per night** supplies the asleep/awake timeline so two devices never add up.
  Order: your chosen source (Settings › Analysis), then wearable data over iPhone estimates, then
  sources with REM/Core/Deep, then live HealthKit over an export, then the most time asleep. Other
  sources are listed as "also recorded by".
- Overlapping records from that source are resolved moment by moment: REM/Core/Deep beat Awake,
  Awake beats a generic "Asleep" record, and "Asleep" beats In Bed. Between two specific stages the
  later-starting record wins. Gaps stay gaps.

## Per-night values
| Value | Definition |
|---|---|
| Sleep onset | Start of the first asleep period |
| Final wake | End of the last asleep period |
| Time asleep | Sum of REM + Core + Deep + Asleep (unspecified) |
| Awake after sleep onset | Awake time between onset and final wake |
| Awakenings | Awake periods ≥ 1 min (configurable) between onset and final wake |
| Time in bed | Union of In Bed records from any source and the onset→wake span. Only when an In Bed record exists |
| Efficiency | Time asleep ÷ time in bed (only with time in bed) |
| Continuity | Time asleep ÷ (final wake − onset) |
| Stage % | Stage time ÷ time asleep; Awake % = awake ÷ (asleep + awake). Not shown for unstaged nights |

## Apple-inspired sleep score (0–100)
Apple publishes the categories and maximum points; the inner formulas below are this app's own.
- **Duration (50)**: 50 × time asleep ÷ goal, capped at 50.
- **Bedtime (30)**: |sleep onset − circular mean onset of up to 13 earlier nights within 14 days|.
  ≤ 15 min → 30, ≥ 120 min → 0, linear between. With < 3 earlier nights the scheduled bedtime is
  used; with no schedule the part is skipped and the total is scaled from 70 to 100 ("provisional").
- **Interruptions (20)**: 20 − min(10, awakenings) − min(10, max(0, awake minutes − 5) ÷ 5).
- Bands (watchOS 26.2): Very Low 0–40, Low 41–60, OK 61–80, High 81–95, Very High 96–100.

## Overnight vitals
- Samples overlapping onset→final wake (wrist temperature and breathing disturbances ±2 h, because
  they are written as one value per sleep period). Duplicates removed. Average, min, max.
- Wrist-temperature baseline: median of up to 60 earlier nightly values, needs 5.
- Typical range: 10th–90th percentile of up to 28 earlier nightly averages, needs 7.

## Trends and comparisons
- W and M charts show one point per night; 6M averages per week; Y and All per month.
- Clock times (onset, wake) use circular means; consistency is the circular standard deviation.
- Comparisons: last night vs the night before; last 7 days vs the 7 before; this calendar month vs
  last month; last 7 days vs the 90 days before them.

## Insights
Rules need at least 4 nights in each period and a minimum change: 20 min of sleep, 15 min of onset
variability, 1 awakening or 10 min awake, 3 BPM heart rate (vs 90-day average, 7+ nights), 1 br/min
respiratory rate, 0.5 °C wrist temperature, 60 % of nights below goal, 30 min average schedule
deviation. Insights describe changes and never diagnose.

## iPhone-only estimate (Mode A)
Per 30-second epoch: mean and peak user acceleration from Core Motion (10 Hz). Active if mean >
max(0.003 g, 3 × the night's 25th percentile) or peak > 0.05 g; epochs with no readings (app
suspended) count as active/unknown. Asleep if ≤ 1 active epoch within ±2 min. Onset = first asleep
run ≥ 10 min; final wake = end of last asleep run ≥ 5 min; asleep runs < 1.5 min inside the night
become awake and awake runs < 1 min become asleep. Never produces stages. Unvalidated, labelled as
an estimate.
