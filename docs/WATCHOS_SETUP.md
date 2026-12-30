# StepperWatch — Apple Watch App & Complications

`StepperWatch` (standalone `HKWorkoutSession` + `HKLiveWorkoutBuilder` companion) and `StepperWatchWidgetsExtension` (watch-face complications + Smart Stack 7-day trend widget) are wired directly into `Stepper.xcodeproj` and embedded in `Stepper.app` for App Store / TestFlight / device builds.

## Targets

| Target | Bundle ID | Product | Minimum OS |
|---|---|---|---|
| `StepperWatch` | `com.borisdev.Stepper.watchkitapp` | Watch App | watchOS 11.0 |
| `StepperWatchWidgetsExtension` | `com.borisdev.Stepper.watchkitapp.Widgets` | WidgetKit Extension | watchOS 11.0 |

## Screens & Flows

1. **Idle (vertical paging):**
   - **Today Ring** — OLED Titanium step ring, streak pill, distance/kcal, 1-tap Walk start.
   - **Workout Launcher** — Walk, Run, Hike, Ride quick-start cards with iPhone/Watch sync status.
   - **7 Days & Goal** — Weekly capsule trend chart, average steps, and +/- 500 step-goal adjuster synced back to iPhone.
2. **Active Workout (horizontal paging, center page default):**
   - **Controls** — 2×2 grid: Pause/Resume, End & Save, Split/Lap counter, Water Lock.
   - **Live Metrics (AOD-aware)** — Hero elapsed clock, BPM + Heart Rate Zone badge (`Z1`–`Z5`), Distance + live pace, kcal + live steps.
   - **Zones & Splits** — 5-segment Heart Rate Zone bar + recent split laps.
3. **Post-Workout Summary:** Celebration card with duration, distance, avg pace, kcal, avg HR, and Apple Health save status (`>= 60s`).
4. **Complications & Smart Stack:** `.accessoryCircular`, `.accessoryCorner`, `.accessoryRectangular`, `.accessoryInline`, plus 7-day Smart Stack widget.

## Building & Testing

- **Full watchOS build (device & simulator SDKs):**
  `xcodebuild build -scheme StepperWatch -destination 'generic/platform=watchOS' CODE_SIGNING_ALLOWED=NO`
- **iOS unit tests (works with or without watchOS Simulator runtime installed):**
  `./scripts/test-ios-sim.sh`
  When watchOS Simulator runtime is absent, the script temporarily bypasses `Embed Watch Content` in a trap-protected copy and restores `project.pbxproj` cleanly on exit.

## Watch-Priority Deduplication Contract

- `Stepper/Services/PhoneWatchBridge.swift` activates `WCSession` on iOS and tracks Watch workout state (with an 8-hour stale safety timeout).
- When Apple Watch records an outdoor workout, **Watch owns HealthKit `HKWorkout` export** and iPhone defers writing a duplicate `HKWorkout` (backed by both real-time `WCSession` state and the `>= 70%` HealthKit overlap guard in `LiveHealthStoreProvider`).
