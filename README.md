# Stepper — Native iOS & iPadOS Pedometer, GPS Tracker & AI Coach

![iOS](https://img.shields.io/badge/iOS%20%7C%20iPadOS-18.0+-111827.svg?style=flat-square&logo=apple)
![Swift](https://img.shields.io/badge/Swift-6.0%20Strict%20Concurrency-F05138.svg?style=flat-square&logo=swift)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI%20%2B%20Swift%20Charts-007AFF.svg?style=flat-square)
![Price](https://img.shields.io/badge/Price-100%25%20Free%20%7C%20No%20IAP-10B981.svg?style=flat-square)

**Stepper** is a 100% free native iOS and iPadOS walking, running, hiking, cycling, and daily activity tracker built around **Apple Health**, precision **background GPS**, **Widgets & Live Activities**, an interactive **3D companion (Max) & Sneaker Studio**, and a streaming **AI Coach** — with zero ads, zero paywalls, and full English/Russian localization.

---

## Screenshots

<table align="center">
  <tr>
    <td align="center"><img src="Screenshots/1.png" width="220" alt="Stepper screen 1"></td>
    <td align="center"><img src="Screenshots/2.png" width="220" alt="Stepper screen 2"></td>
    <td align="center"><img src="Screenshots/3.png" width="220" alt="Stepper screen 3"></td>
  </tr>
  <tr>
    <td align="center"><img src="Screenshots/4.png" width="220" alt="Stepper screen 4"></td>
    <td align="center"><img src="Screenshots/5.png" width="220" alt="Stepper screen 5"></td>
    <td align="center"><img src="Screenshots/6.png" width="220" alt="Stepper screen 6"></td>
  </tr>
  <tr>
    <td align="center"><img src="Screenshots/7.png" width="220" alt="Stepper screen 7"></td>
    <td align="center"><img src="Screenshots/8.png" width="220" alt="Stepper screen 8"></td>
    <td align="center"><img src="Screenshots/9.png" width="220" alt="Stepper screen 9"></td>
  </tr>
</table>

---

## Features

- **Daylight & OLED Dark Design (`StepperDesignSystem`)**: Kinetic Coral accent, semantic 4-appearance color assets, Dynamic Type, VoiceOver labels, Reduce Motion support, and adaptive Universal layouts for iPhone and iPad (`TARGETED_DEVICE_FAMILY = "1,2"`).
- **Interactive 3D Companion & Sneaker Studio (`SceneKit`)**: Animated 3D mascot **Max** reacting to daily progress plus an interactive 3D Sneaker Studio with battery-aware rendering.
- **Live GPS & Multi-Sport Recording (`MapKit`, `CoreLocation`, `CoreMotion`)**: Outdoor walks, runs, hikes, and rides with background recording (`allowsBackgroundLocationUpdates = true` only while recording), teleport filtering, pause segments, elevation gain, live `CLHeading` compass, crash recovery, and `CMPedometer` fallback.
- **Two-Way Apple Health & Ecosystem Sync**: Reads/writes steps, distance, active energy, heart rate, walking metrics, and GPS workout routes with `>= 70%` overlap deduplication. Syncs locally via App Groups (`group.com.borisdev.FootStepper`, `group.com.borisdev.WorkoutTracker`) with **FoodTracker** and **WorkoutTracker**.
- **Widgets, Dynamic Island, Control Center & Siri (`StepperWidgetsExtension`)**: Home Screen (`.systemSmall`, `.systemMedium`), Lock Screen (`.accessoryCircular`, `.accessoryRectangular`, `.accessoryInline`), interactive Live Activities with Pause/Resume, Control Center launch buttons, and Siri Shortcuts (`stepper://` deep links).
- **Analytics, Streaks & Virtual Expeditions (`Swift Charts`)**: 7-day and 30-day charts, hourly Streak Calendar breakdowns, personal records, and real lifetime-distance expeditions (Alps, Camino de Santiago, Iceland, Kyoto).
- **Streaming AI Coach (Voice & Text)**: Powered by the isolated Firebase Cloud Function proxy `stepperAiProxy` (OpenRouter with server-side App Check, Firebase Auth, Remote Config kill-switch, and 20 messages/day UTC fair-use quota). Voice dictation uses `Speech` + `AVFoundation`. Sharing a brief activity summary requires explicit opt-in (Guideline 5.1.3(i)), and non-medical guardrails enforce Guideline 1.4.1.
- **Optional Sign in with Apple & Scoped Cloud Backup**: Core tracking works immediately in Guest mode; Sign in with Apple unlocks AI Coach and offline-first Firestore backup (`users/{uid}/stepper_workouts/*`, compressed polylines `<= 64 KB`), Keychain session storage, and in-app account deletion with Apple token revocation (`stepperDeleteUserData`, Guideline 5.1.1(v)).

---

## Architecture & Tech Stack

- **Language & Concurrency**: Swift 6.0 (`SWIFT_STRICT_CONCURRENCY = complete`, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`)
- **UI & Visualization**: SwiftUI, Swift Charts, SceneKit, MapKit, WidgetKit, ActivityKit, AppIntents
- **Persistence**: SwiftData (`VersionedSchema` V1→V2 with `PolylineCodec`), Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`), App Group `UserDefaults`
- **Backend (Isolated Codebase `stepper` on `serzhanovich-ecosystem-ce700`)**:
  - `functions/index.js`: `stepperAiProxy` (v2 HTTPS, SSE streaming, App Check + Auth + transactional UTC quota) & `stepperDeleteUserData` (v2 callable, deletes only `stepper_workouts` and `stepper_ai_usage`)
  - Firebase iOS SDKs: `FirebaseAuth`, `FirebaseFirestore`, `FirebaseAppCheck`, `FirebaseCrashlytics`, `FirebaseRemoteConfig`, `FirebaseFunctions` (zero `FirebaseAnalytics`, zero `FirebaseStorage`, zero `FirebaseAI`)
  - `firebase.json` intentionally omits `"firestore"` so Stepper never overwrites shared ecosystem Firestore rules.
- **Standalone watchOS Kit**: `StepperWatch/` contains a Swift 6-verified watchOS companion source kit (`HKWorkoutSession` + `WCSession` Watch-priority dedup + complications); see [`docs/WATCHOS_SETUP.md`](docs/WATCHOS_SETUP.md).

---

## Requirements & Local Setup

- **macOS** with **Xcode 26+** and iOS 26 SDK
- **Deployment Target**: iOS / iPadOS `18.0+`
- **Team**: Configure your own signing team in Xcode for physical-device testing (HealthKit, GPS, App Attest, Widgets, Live Activities)

```bash
git clone https://github.com/Borisserz/Stepper.git
cd Stepper
open Stepper.xcodeproj
```

### Verification Commands

```bash
# Cloud Functions unit tests
node --test functions/test_proxy.js

# SwiftLint (strict)
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swiftlint lint --config .swiftlint.yml --strict

# iOS Unit Tests (pick an available simulator UDID)
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test \
  -project Stepper.xcodeproj -scheme Stepper \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' CODE_SIGNING_ALLOWED=NO

# Validate plists & string catalogs
plutil -lint Stepper/Info.plist Stepper/PrivacyInfo.xcprivacy StepperWatch/Info.plist StepperWatch/PrivacyInfo.xcprivacy StepperWidgetsExtension/Info.plist StepperWidgetsExtension/PrivacyInfo.xcprivacy
```

---

## Documentation & Hosted Legal Pages

- [`docs/app-store-connect.md`](docs/app-store-connect.md) — App Store Connect metadata, ASO limits, App Privacy matrix & App Review notes
- [`docs/firebase-setup.md`](docs/firebase-setup.md) — Isolated Firebase Functions & App Check setup
- [`docs/firestore-master-merge-snippet.rules`](docs/firestore-master-merge-snippet.rules) — Additive Firestore rules snippet for the shared project
- [`docs/WATCHOS_SETUP.md`](docs/WATCHOS_SETUP.md) — 1-minute watchOS target setup guide

Live GitHub Pages (published from `docs/` on `main`):
- Privacy Policy: https://borisserz.github.io/Stepper/privacy-policy.html
- Terms of Service: https://borisserz.github.io/Stepper/terms-of-service.html
- Support: https://borisserz.github.io/Stepper/support.html

---

## License & Copyright

Copyright (c) 2026 Boris Serzhanovich. All rights reserved.
