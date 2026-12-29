# StepperWatch — 1-Minute Xcode Setup Guide

`StepperWatch/` contains the complete, Swift 6–verified watchOS companion source kit (`HKWorkoutSession` + `HKLiveWorkoutBuilder`, `WCSession` Watch-priority deduplication, and WidgetKit watch-face complications).

It is intentionally kept detached from the main `Stepper` iOS scheme so CI and iOS-only Macs without a watchOS Simulator runtime can build and run `StepperTests` without errors.

## Prerequisites

1. Download the **watchOS Simulator** runtime in Xcode:
   `Xcode → Settings → Components → Platform Support → watchOS`
2. Ensure Apple Developer Team `LSCCP92LMG` is selected for automatic signing.

## Attach `StepperWatch` in Xcode (~1 minute)

1. Open `Stepper.xcodeproj` → **File → New → Target… → watchOS → App**.
   - **Product Name:** `StepperWatch`
   - **Bundle Identifier:** `com.borisdev.Stepper.watchkitapp`
   - **Watch App for Existing iOS App:** select `Stepper`
   - **Deployment Target:** `watchOS 11.0`
   - **Swift Language Version:** `Swift 6` (`SWIFT_STRICT_CONCURRENCY = complete`, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`)
2. Replace the generated template files with the ready-to-wire `StepperWatch/` sources:
   - `StepperWatch/StepperWatchApp.swift`
   - `StepperWatch/WatchWorkoutManager.swift`
   - `StepperWatch/WatchSessionPolicy.swift`
   - `StepperWatch/Info.plist`
   - `StepperWatch/StepperWatch.entitlements`
   - `StepperWatch/PrivacyInfo.xcprivacy`
3. Add `StepperShared/StepperWidgetSnapshot.swift` to the `StepperWatch` target membership (for shared `StepperSharedConstants` & `StepperWidgetSnapshot`).
4. *(Optional Complications Extension)* Add a **Widget Extension** target (`com.borisdev.Stepper.watchkitapp.Widgets`) for watchOS and include `StepperWatch/StepperWatchComplications.swift` + `StepperShared/StepperWidgetSnapshot.swift` + `group.com.borisdev.FootStepper`.
5. In **Signing & Capabilities** for `StepperWatch`:
   - Enable **HealthKit**
   - Enable **App Groups** → `group.com.borisdev.FootStepper`
   - Enable **Background Modes** → `Workout processing`

## Watch-Priority Deduplication Contract

- On iOS, `Stepper/Services/PhoneWatchBridge.swift` activates `WCSession` and tracks whether an Apple Watch `HKWorkoutSession` is active or recently overlapped.
- When Watch records an outdoor workout, **Apple Watch owns HealthKit `HKWorkout` export** and iPhone defers writing a duplicate `HKWorkout` (backed by both real-time `WCSession` state and the `>= 70%` HealthKit external overlap guard in `LiveHealthStoreProvider`).
