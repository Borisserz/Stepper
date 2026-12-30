# Stepper — App Store Connect & ASO Launch Package (v1.0)

Submission-ready App Store Connect metadata, ASO keyword package, Universal (`6.9"` iPhone + `13"` iPad) screenshot story arc, App Privacy Nutrition Label matrix, App Review notes, and TestFlight → Phased Release checklist for **Stepper v1.0**.

> **Product Positioning:** 100% Free Universal iOS & iPadOS walking, running, and daily activity tracker (`EN` Primary + `RU` Secondary). Built with Xcode 26+ / iOS 26 SDK (`IPHONEOS_DEPLOYMENT_TARGET = 18.0`). All features unlocked for every user with zero ads and zero in-app purchases.

---

## 1. App Information & Pricing

| Field | Value |
|---|---|
| **App Name (Display Name)** | `Stepper` (`CFBundleDisplayName = Stepper`) |
| **Bundle ID (App)** | `com.borisdev.Stepper` |
| **Bundle ID (Widgets Extension)** | `com.borisdev.Stepper.Widgets` |
| **Development Team** | `LSCCP92LMG` |
| **Version / Build** | `1.0` (`CURRENT_PROJECT_VERSION = 1`) |
| **Supported Platforms** | Universal — iPhone & iPad (`TARGETED_DEVICE_FAMILY = "1,2"`, iOS/iPadOS 18.0+) |
| **Price** | **Free (No In-App Purchases)** |
| **Primary Category** | Health & Fitness |
| **Secondary Category** | Lifestyle |
| **Localizations** | English (`en-US`, Primary), Russian (`ru`) |
| **Age Rating** | `4+` (general fitness & wellness; no objectionable content) |
| **Content Rights** | Yes — does not contain unauthorized third-party content |
| **Export Compliance** | `ITSAppUsesNonExemptEncryption = NO` (standard OS HTTPS/TLS only) |
| **Marketing URL** | `https://borisserz.github.io/Stepper/` |
| **Privacy Policy URL** | `https://borisserz.github.io/Stepper/privacy-policy.html` |
| **Terms of Use URL** | `https://borisserz.github.io/Stepper/terms-of-service.html` |
| **Support URL** | `https://borisserz.github.io/Stepper/support.html` |
| **Developer Contact** | Boris Serzhanovich — `barys.serzhanovich@gmail.com` |

---

## 2. Programmatically Verified ASO Character & UTF-8 Byte Limits

Every indexed and promotional field below has been verified with Python (`len(s)` and `len(s.encode("utf-8"))`). Apple indexes **Title**, **Subtitle**, **Keywords**, and **Screenshot Captions**; words are never duplicated across Title, Subtitle, and Keywords, and keyword strings contain commas with **zero spaces**.

| Field | Limit | EN Value / Size | RU Value / Size | Status |
|---|---|---|---|---|
| **Title** | `≤ 30` chars | `29` chars (`29` B) | `29` chars (`43` B) | PASS |
| **Subtitle** | `≤ 30` chars | `30` chars (`30` B) | `28` chars (`47` B) | PASS |
| **Keywords** | `≤ 100` UTF-8 bytes | `99` chars / **`99` B** (`15` terms, `0` overlap) | `53` chars / **`98` B** (`9` terms, `0` overlap) | PASS |
| **Promotional Text** | `≤ 170` chars | `159` chars (`161` B) | `135` chars (`213` B) | PASS |
| **What's New** | `≤ 4,000` chars | `511` chars | `534` chars | PASS |
| **Full Description** | `≤ 4,000` chars | `2,747` chars | `2,906` chars | PASS |

---

## 3. English Localization (`en-US` — Primary)

### Title (`29 / 30` chars)

```text
Stepper: Walk & GPS Pedometer
```

### Subtitle (`30 / 30` chars)

```text
Daily Steps, Routes & AI Coach
```

### Keywords (`99 / 100` UTF-8 bytes — 0 spaces, 0 repeats of Title/Subtitle)

```text
fitness,run,hike,cycling,activity,calorie,distance,tracker,health,workout,streak,pace,map,widget,km
```

### Promotional Text (`159 / 170` chars)

```text
100% free step counter and GPS tracker with an interactive 3D companion, Apple Health sync, Live Activities, Widgets, and an AI Coach — every feature unlocked.
```

### Full Description (`2,747 / 4,000` chars)

```text
Turn every walk, run, and daily step goal into steady momentum. Stepper is a 100% free native iOS and iPadOS pedometer, GPS route tracker, and fitness companion built around your real Apple Health data — with every feature unlocked for everyone, zero ads, and no hidden fees.

INTERACTIVE 3D COMPANION & SNEAKER STUDIO
• Meet Max, your animated 3D companion who reacts to your daily step progress and streak.
• Inspect and spin your 3D Sneaker Studio in crisp Daylight or OLED Dark mode with battery-aware rendering and Reduce Motion support.

PRECISION GPS ROUTES & MULTI-SPORT TRACKING
• Record outdoor walks, runs, hikes, and bike rides with live MapKit polylines, pace, distance, active calories, elevation gain, and real compass heading.
• Reliable background GPS recording with smart teleport filtering, multi-segment pause support, and automatic crash recovery.
• Seamless Core Motion pedometer fallback keeps your daily steps counting even when Apple Health is not connected.

WIDGETS, DYNAMIC ISLAND, CONTROL CENTER & SIRI
• Home Screen and Lock Screen widgets display your live step ring, 7-day trend, and optional ecosystem summary at a glance.
• Dynamic Island and Lock Screen Live Activities show real-time distance, pace, and duration with one-tap Pause and Resume.
• Start a walk or run instantly from Control Center, the Action Button, or Siri Shortcuts.

APPLE HEALTH & ECOSYSTEM SYNC
• Full two-way Apple Health integration with smart overlap deduplication so workouts never double-count.
• Automatic on-device ecosystem sync with FoodTracker and WorkoutTracker keeps daily activity aligned across your apps.

PROGRESS, STREAKS & VIRTUAL EXPEDITIONS
• Explore 7-day and 30-day Swift Charts analytics, your interactive Streak Calendar with hourly step breakdowns, and personal records.
• Convert your real lifetime walking distance into scenic virtual expeditions across the Alps, Camino de Santiago, Iceland, and Kyoto.

BUILT-IN AI COACH (VOICE & TEXT)
• Chat or speak with your AI Coach for practical walking, pacing, and habit guidance (generous fair-use limit of 20 messages per day).
• Privacy-first by design: sharing a brief summary of your recent activity with the AI Coach is strictly opt-in and can be toggled off anytime.

BUILT FOR IPHONE & IPAD — PRIVATE BY DESIGN
• Adaptive Universal layouts for iPhone and iPad, full English and Russian localization, Dynamic Type, and VoiceOver support.
• Start immediately in Guest mode or use Sign in with Apple for encrypted cloud workout backup. Zero cross-app tracking and one-tap in-app account deletion.

Note: Stepper and its AI Coach are intended for general fitness and wellness purposes only and are not medical devices or a substitute for professional medical advice.
```

### What's New in Version 1.0 (`511 / 4,000` chars)

```text
Stepper 1.0 — 100% free launch release.

• Daily step ring, 3D companion Max & interactive Sneaker Studio
• Live GPS tracking for walks, runs, hikes, and rides with background recording
• Home Screen & Lock Screen Widgets, Dynamic Island Live Activities, Control Center buttons, and Siri Shortcuts
• Two-way Apple Health sync and on-device FoodTracker & WorkoutTracker ecosystem integration
• Built-in AI Coach with voice input, opt-in activity context, and adaptive iPhone & iPad layouts in English and Russian
```

---

## 4. Russian Localization (`ru` — Secondary)

### Title (`29 / 30` chars)

```text
Stepper: Шагомер и GPS-трекер
```

### Subtitle (`28 / 30` chars)

```text
Шаги, маршруты, 3D и ИИ-коуч
```

### Keywords (`53` chars / `98 / 100` UTF-8 bytes — strictly `≤ 100` bytes, 0 spaces, 0 repeats)

```text
бег,ходьба,фитнес,калории,карта,темп,серия,цель,спорт
```

### Promotional Text (`135 / 170` chars)

```text
100% бесплатный шагомер и GPS-трекер с 3D-компаньоном, Apple Health, виджетами, Dynamic Island и ИИ-коучем — все функции открыты сразу.
```

### Full Description (`2,906 / 4,000` chars)

```text
Превратите каждую прогулку, пробежку и дневную норму шагов в устойчивую привычку. Stepper — это 100% бесплатный нативный шагомер, GPS-трекер маршрутов и фитнес-компаньон для iPhone и iPad на базе реальных данных Apple Health. Все функции открыты сразу для каждого пользователя — без рекламы и скрытых платежей.

ИНТЕРАКТИВНЫЙ 3D-КОМПАНЬОН И СТУДИЯ КРОССОВОК
• Анимированный 3D-компаньон Макс реагирует на ваш прогресс за день и текущую серию.
• Рассматривайте 3D-студию кроссовок в светлой теме Daylight или глубокой тёмной OLED-теме с бережным расходом батареи и поддержкой «Уменьшения движения».

ТОЧНЫЕ GPS-МАРШРУТЫ И ЗАПИСЬ В ФОНЕ
• Записывайте прогулки, пробежки, хайкинг и велопоездки с живой картой MapKit, темпом, дистанцией, активными калориями, набором высоты и настоящим компасом.
• Стабильный фоновый GPS с фильтрацией скачков координат, корректными паузами с разделением сегментов и автоматическим восстановлением после сбоя.
• Резервный подсчёт шагов через Core Motion продолжает учитывать активность, даже если Apple Health ещё не подключён.

ВИДЖЕТЫ, DYNAMIC ISLAND, ПУНКТ УПРАВЛЕНИЯ И SIRI
• Виджеты экрана «Домой» и экрана блокировки показывают кольцо шагов, 7-дневный тренд и сводку экосистемы.
• Live Activities на экране блокировки и в Dynamic Island отображают дистанцию, темп и время в реальном времени с кнопкой паузы и продолжения в одно касание.
• Запускайте прогулку или пробежку мгновенно из Пункта управления, кнопкой действия или голосом через Siri.

APPLE HEALTH И ЭКОСИСТЕМА ПРИЛОЖЕНИЙ
• Полная двусторонняя синхронизация с Apple Health с умной дедупликацией пересечений, исключающей двойной учёт тренировок.
• Локальная синхронизация на устройстве с FoodTracker и WorkoutTracker объединяет вашу дневную активность в единую картину.

АНАЛИТИКА, СЕРИИ И ВИРТУАЛЬНЫЕ ЭКСПЕДИЦИИ
• Графики Swift Charts за 7 и 30 дней, интерактивный календарь серий с почасовой разбивкой шагов и личные рекорды.
• Ваша реальная суммарная дистанция открывает виртуальные экспедиции по Альпам, Пути Сантьяго, Исландии и Киото.

ВСТРОЕННЫЙ ИИ-КОУЧ (ГОЛОС И ТЕКСТ)
• Общайтесь с ИИ-коучем текстом или голосом для практических советов по ходьбе, темпу и регулярности (честный дневной лимит — 20 сообщений в день).
• Приватность на первом месте: передача краткой сводки вашей активности ИИ-коучу включается только с вашего явного согласия и отключается в любой момент.

СОЗДАН ДЛЯ IPHONE И IPAD — БЕЗ СЛЕЖКИ
• Адаптивные раскладки для iPhone и iPad, полная локализация на русский и английский языки, Dynamic Type и поддержка VoiceOver.
• Начинайте сразу в гостевом режиме или войдите через Sign in with Apple для облачного бэкапа тренировок. Никакого межприложенческого трекинга и полное удаление аккаунта внутри приложения.

Важно: Stepper и встроенный ИИ-коуч предназначены исключительно для общего фитнеса и активного образа жизни, не являются медицинским прибором и не заменяют консультацию врача.
```

### What's New in Version 1.0 (`534 / 4,000` chars)

```text
Stepper 1.0 — первый релиз, 100% бесплатно.

• Кольцо дневных шагов, 3D-компаньон Макс и интерактивная 3D-студия кроссовок
• Живой GPS-трекинг прогулок, бега, хайкинга и велопоездок с записью в фоне
• Виджеты на экран «Домой» и экран блокировки, Live Activities в Dynamic Island, кнопки в Пункте управления и команды Siri
• Двусторонняя синхронизация с Apple Health и локальная связка с FoodTracker и WorkoutTracker
• Встроенный ИИ-коуч с голосовым вводом, добровольным контекстом активности и адаптивным интерфейсом для iPhone и iPad
```

---

## 5. Screenshot Story Arc (`6.9"` iPhone + `13"` iPad — EN & RU)

Because Stepper ships as a **Universal app (`TARGETED_DEVICE_FAMILY = "1,2"`)**, App Store Connect requires **both** `6.9"` iPhone screenshots and `13"` iPad screenshots per localization (`en-US` and `ru`). Smaller displays scale automatically. All screenshots MUST show actual running app UI (Guideline 2.3.3), and the first 3 slides are visible directly in App Store search results (driving ~90% of tap-to-install conversion; captions are indexed by Apple Search).

### Required Dimensions

| Device Class | Requirement | Format & Dimensions | Count |
|---|---|---|---|
| **iPhone 6.9"** (iPhone 16 Pro Max / 17 Pro Max) | **Required** (primary iPhone set) | PNG or JPEG, `1320 × 2868` px (or `1260 × 2736` px), Portrait | 6 slides per locale |
| **iPad 13"** (iPad Pro 13" M4) | **Required** (Universal `1,2`) | PNG or JPEG, `2064 × 2752` px Portrait (or `2752 × 2064` px Landscape) | 6 slides per locale |
| **App Preview Video** *(optional post-launch)* | Optional | 15–30s, H.264, muted autoplay, real screen capture | Up to 3 |

### 5.1 iPhone `6.9"` Story Arc (6 Slides)

| Slide | Screen & Mode | EN Headline & Subcaption | RU Headline & Subcaption | Live-Screen Capture Instructions |
|---|---|---|---|---|
| **1** | **Today Dashboard** (`TodayDashboardView` + `Stepper3DStudioView`, Daylight) | **Every Step Counts**<br>Daily step ring, 3D companion Max & 100% free tracking | **Каждый шаг в цели**<br>Кольцо шагов, 3D-компаньон Макс и 100% бесплатно | Seed a realistic ~8,420 / 10,000 steps day with a 12-day streak so the Kinetic Coral ring is ~84% filled and Max stands centered in Daylight mode. |
| **2** | **Live GPS Walk & Route Map** (`WalkGPSTabView` / `RecordWorkoutView`, Daylight) | **Precision GPS Routes**<br>Live pace, distance, elevation & background tracking | **Точные GPS-маршруты**<br>Живой темп, дистанция, набор высоты и запись в фоне | Record or replay a clean 3.8 km outdoor loop with active Coral polyline, live pace (`5:42 /km`), active calories, and live compass heading indicator. |
| **3** | **Widgets & Dynamic Island** (iOS Home Screen + Lock Screen Live Activity, OLED Dark) | **Live on Every Screen**<br>Widgets, Dynamic Island, Control Center & Siri | **Всегда перед глазами**<br>Виджеты, Dynamic Island, Пункт управления и Siri | Capture a clean iOS Home/Lock Screen composite showing real `StepperWidgetsExtension` `.systemMedium` widget (7-day bars + ring) and active `StepperWorkoutActivityWidget` Live Activity with Pause/Resume control. |
| **4** | **Progress Analytics & Streak Calendar** (`ProgressAnalyticsView` + `StreakCalendarCurlSheet`, Daylight) | **See Your Momentum**<br>7 & 30-day Swift Charts and hourly step calendar | **Видьте свой прогресс**<br>Графики за 7 и 30 дней и почасовой календарь серий | Display populated 7-day Swift Charts bar view alongside real Apple Health distance/calories and an opened Streak Calendar sheet showing consistent active days (never fabricated gait metrics). |
| **5** | **Virtual Expeditions & 3D Sneaker Studio** (`ExpeditionsIslandsSheet` + `Stepper3DStudioView`, OLED Dark) | **Walk Iconic Expeditions**<br>Turn real lifetime km into scenic routes & 3D gear | **Виртуальные экспедиции**<br>Превратите реальные километры в маршруты и 3D-студию | Show real lifetime distance unlocking Alps / Camino / Iceland / Kyoto expedition cards, paired with the crisp interactive 3D Sneaker Studio in OLED Dark mode. |
| **6** | **AI Coach & Apple Health Ecosystem** (`AICoachChatView` + `ConnectedEcosystemCard`, Daylight) | **AI Coach & Apple Health**<br>Voice coaching, opt-in privacy & FoodTracker / WorkoutTracker sync | **ИИ-коуч и Apple Health**<br>Голосовой коуч, приватность и связка с FoodTracker / WorkoutTracker | Show a concise, helpful walking pacing Q&A in `AICoachChatView` with the opt-in activity context switch visible, plus a clean view of `ConnectedEcosystemCard` synced with Apple Health. |

### 5.2 iPad `13"` Story Arc (6 Slides — Decision 2A Universal)

Capture on **iPad Pro 13-inch (M4)** Simulator or physical device with `.tabViewStyle(.sidebarAdaptable)` visible to prove genuine native iPadOS craftsmanship (never stretched iPhone screens).

| Slide | Adaptive iPad Screen | EN Headline & Subcaption | RU Headline & Subcaption | Live-Screen Capture Instructions |
|---|---|---|---|---|
| **1** | **Adaptive Today Command Center** (`TodayDashboardView`, `.regular` 2-column + sidebar, Daylight) | **Built for iPad & iPhone**<br>2-column step ring, 3D companion Max & instant stats | **Создан для iPad и iPhone**<br>Двухколоночный дашборд, 3D-компаньон Макс и цели | Capture in Portrait (`2064 × 2752`) or Landscape (`2752 × 2064`) with adaptive sidebar and 2-column Today cards + 3D companion cleanly centered within readable width. |
| **2** | **Side-by-Side Live GPS Map** (`WalkGPSTabView`, split map + controls, Daylight) | **Expansive GPS Route View**<br>Full-canvas MapKit routes alongside live metrics | **Просторные GPS-карты**<br>Маршруты MapKit рядом с живыми метриками темпа | Show wide MapKit canvas with crisp multi-segment polyline next to live pace, distance, elevation, and Start/Pause controls. |
| **3** | **Widescreen Progress & Charts** (`ProgressAnalyticsView`, 2-column Swift Charts, Daylight) | **Deep Activity Insights**<br>7 & 30-day charts, hourly trends & personal records | **Глубокая аналитика**<br>Графики за 7 и 30 дней, тренды и личные рекорды | Display 2-column Swift Charts alongside real personal records (`PersonalHubView`) and Apple Health metrics. |
| **4** | **Virtual Expeditions Gallery** (`ExpeditionsIslandsSheet` + 3D Studio, OLED Dark) | **Explore Global Routes**<br>Alps, Camino, Iceland & Kyoto powered by real km | **Экспедиции по миру**<br>Альпы, Сантьяго, Исландия и Киото из ваших км | Show 2-column expedition cards illuminated against OLED Dark canvas with real lifetime distance progress bars. |
| **5** | **Full-Width AI Coach Studio** (`AICoachChatView`, Daylight) | **Voice & Text AI Coach**<br>Tailored walking advice with opt-in activity sharing | **ИИ-коуч с голосом**<br>Практичные советы по шагам и добровольный контекст | Show spacious centered chat column with streaming reply, microphone button, and explicit opt-in activity summary toggle. |
| **6** | **Ecosystem, Widgets & Privacy Hub** (`ProfileHubView` + `WidgetsSetupGuideSheet`, Daylight) | **Seamless Apple Ecosystem**<br>Apple Health, Widgets, FoodTracker & WorkoutTracker | **Единая экосистема Apple**<br>Apple Health, виджеты, FoodTracker и WorkoutTracker | Display `ProfileHubView` with `ConnectedEcosystemCard`, live `WidgetsSetupGuideSheet` preview, and clear 100% Free status. |

### 5.3 Live-Screen Capture Protocol

1. **Clean Status Bar (Simulator):** Run `xcrun simctl status_bar booted override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4` before capturing.
2. **Two Separate Locale Passes:** Capture all 6 iPhone (`6.9"`) + 6 iPad (`13"`) screenshots in English (`en-US`), then switch Stepper's in-app Language Picker to Russian (`ru`) and re-capture all 12 screens so UI text matches localized captions 100%.
3. **Real Data Only:** Never show empty `0` dashboards, placeholder strings, or synthetic gait numbers. Keep all visible numbers realistic and consistent across slides.
4. **Caption Typography:** High-contrast headline (`>= 60pt` on `1320px` canvas) over clean Daylight `#F7F7F5` or OLED `#0B0C10` canvas with Kinetic Coral accent (`#FF5A3C`), leaving actual app UI unobstructed.

---

## 6. App Privacy ("Nutrition Label") Matrix

This matrix mirrors **`Stepper/PrivacyInfo.xcprivacy`** and **`StepperWidgetsExtension/PrivacyInfo.xcprivacy`** verbatim. Declarations, runtime network traffic, and `docs/privacy-policy.md` are 100% aligned.

### 6.1 Tracking & ATT Declaration

- **`NSPrivacyTracking`:** `false` (both `Stepper` and `StepperWidgetsExtension`)
- **`NSPrivacyTrackingDomains`:** `[]` (empty)
- **App Tracking Transparency (ATT):** **NOT used and NOT prompted** (Stepper performs zero cross-app or cross-website tracking and links zero advertising or behavioral analytics SDKs — omitted `FirebaseAnalytics` and `FirebaseStorage`).

### 6.2 Data Collected (`Stepper/PrivacyInfo.xcprivacy`)

| App Store Connect Category | Data Type (`PrivacyInfo.xcprivacy`) | Linked to User? | Used for Tracking? | Purpose | Actual Runtime Source |
|---|---|---|---|---|---|
| **Location** | Precise Location (`NSPrivacyCollectedDataTypePreciseLocation`) | **Yes** | No | App Functionality | MapKit route polyline, distance, pace & elevation during GPS workouts (stored locally & optionally synced as compressed polyline when signed in) |
| **Health & Fitness** | Fitness (`NSPrivacyCollectedDataTypeFitness`) | **Yes** | No | App Functionality | Steps, distance, active energy, workouts via HealthKit / Core Motion |
| **Health & Fitness** | Health (`NSPrivacyCollectedDataTypeHealth`) | **Yes** | No | App Functionality | Heart rate, walking metrics & body weight read from Apple Health solely for workout calorie accuracy and progress charts |
| **User Content** | Other User Content (`NSPrivacyCollectedDataTypeOtherUserContent`) | **Yes** | No | App Functionality | AI Coach text prompts (and optional user-consented activity summary sent to `stepperAiProxy`) |
| **User Content** | Audio Data (`NSPrivacyCollectedDataTypeAudioData`) | **No** | No | App Functionality | Transient voice dictation for AI Coach via `SpeechManager`; transcribed on demand and never stored |
| **Contact Info** | Email Address (`NSPrivacyCollectedDataTypeEmailAddress`) | **Yes** | No | App Functionality | Optional Sign in with Apple (or Apple Private Relay email) |
| **Contact Info** | Name (`NSPrivacyCollectedDataTypeName`) | **Yes** | No | App Functionality | Optional Sign in with Apple display name |
| **Identifiers** | User ID (`NSPrivacyCollectedDataTypeUserID`) | **Yes** | No | App Functionality | Optional Sign in with Apple / Firebase Auth UID for scoped cloud backup (`users/{uid}/stepper_workouts/*`) |
| **Diagnostics** | Crash Data (`NSPrivacyCollectedDataTypeCrashData`) | **No** | No | App Functionality | Firebase Crashlytics zero-PII crash reports (`90`-day retention) |

> **Extension Privacy (`StepperWidgetsExtension/PrivacyInfo.xcprivacy`):** Declares `NSPrivacyTracking = false`, empty `NSPrivacyCollectedDataTypes`, and Required Reason API `1C8F.1` only. The widget extension never makes network calls and only reads on-device App Group snapshots.

### 6.3 Required Reason APIs Declared

| API Category | Reason Code(s) | Target(s) | Justification |
|---|---|---|---|
| `NSPrivacyAccessedAPICategoryUserDefaults` | `CA92.1`, `1C8F.1` | `Stepper` (`CA92.1`, `1C8F.1`), `StepperWidgetsExtension` (`1C8F.1`) | App-own preferences (`CA92.1`) and shared App Group suites `group.com.borisdev.FootStepper` & `group.com.borisdev.WorkoutTracker` for Widgets and on-device sister-app sync (`1C8F.1`). |
| `NSPrivacyAccessedAPICategoryFileTimestamp` | `C617.1` | `Stepper` | Reading file timestamps inside app container (SwiftData store, offline sync outbox, 3D cache). |
| `NSPrivacyAccessedAPICategoryDiskSpace` | `E174.1` | `Stepper` | Checking available storage before persisting local workouts and cached 3D assets. |
| `NSPrivacyAccessedAPICategorySystemBootTime` | `35F9.1` | `Stepper` | Measuring monotonic elapsed workout duration and throttling Live Activity / GPS updates accurately. |

### 6.4 Verified `Info.plist` Permission Usage Strings

| Key | Configured String (`project.pbxproj`) |
|---|---|
| `NSHealthShareUsageDescription` | *"Stepper reads your steps, distance, active energy, exercise time, step length, walking asymmetry, body weight, workouts, and heart rate from Apple Health to track your daily progress and calculate accurate workout calories."* |
| `NSHealthUpdateUsageDescription` | *"Stepper writes completed GPS workouts, active energy, distance, and routes to Apple Health so they sync cleanly across your fitness apps."* |
| `NSLocationWhenInUseUsageDescription` | *"Stepper uses your location to track your route on the map and calculate distance and pace during workouts."* |
| `NSMotionUsageDescription` | *"Stepper uses motion data to count your daily steps and detect activity type when Apple Health is unavailable."* |
| `NSMicrophoneUsageDescription` | *"Stepper uses the microphone so you can talk to the AI Coach by voice."* |
| `NSSpeechRecognitionUsageDescription` | *"Stepper transcribes what you say to the AI Coach so it can answer your training questions."* |

---

## 7. App Review Information & Ready-to-Paste Review Notes

### Contact & Access Fields

| Field | Value |
|---|---|
| **First Name** | Boris |
| **Last Name** | Serzhanovich |
| **Email** | `barys.serzhanovich@gmail.com` |
| **Phone Number** | *(Enter developer mobile number directly in App Store Connect portal — intentionally omitted from public git)* |
| **Sign-in Required** | **No for core tracking** — Guest Mode unlocks all tracking, 3D, GPS, widgets, HealthKit, and analytics immediately. **AI Coach** and cloud workout backup require Sign in with Apple (no demo credentials needed; any Apple ID works). |

### Ready-to-Paste `Notes for App Review`

```text
Thank you for reviewing Stepper v1.0! Stepper is a 100% free Universal iPhone & iPad walking, running, and daily activity tracker with no in-app purchases and no ads.

1. SIGN IN WITH APPLE & GUEST MODE (NO DEMO LOGIN REQUIRED):
   - Tap "Continue as Guest" on the welcome screen to immediately test all core features: Today step ring & 3D companion Max, 3D Sneaker Studio, Live GPS workout recording, Progress charts, Streak Calendar, Virtual Expeditions, Home/Lock Screen Widgets, Dynamic Island Live Activities, Control Center buttons, and Siri Shortcuts.
   - Sign in with Apple is optional for core tracking, and is required for **AI Coach** and encrypted cloud backup of GPS workouts to Cloud Firestore (for App Check & fair-use quota enforcement). No third-party social logins are used.

2. APPLE HEALTH (HEALTHKIT) READ/WRITE & DEDUPLICATION:
   - Stepper reads daily steps, distance, active energy, body weight, heart rate, walking metrics, and workout history from Apple Health, with Core Motion (CMPedometer) as an automatic fallback when HealthKit is unavailable.
   - Completed GPS workouts (>= 60 seconds) are written to Apple Health with metadata brand="Stepper", distance, active energy, and GPS route. Before writing or aggregating, Stepper runs >= 70% time-overlap deduplication against existing Apple Health workouts (such as Apple Watch recordings) so activity is never double-counted.
   - On-device App Groups (group.com.borisdev.FootStepper and group.com.borisdev.WorkoutTracker) power Stepper's widgets and read-only daily activity sync with our sister apps (FoodTracker and WorkoutTracker) with zero double-counting.

3. BACKGROUND LOCATION FOR GPS WORKOUTS:
   - UIBackgroundModes = ["location"] and allowsBackgroundLocationUpdates = true are activated ONLY while the user is actively recording an outdoor GPS walk, run, hike, or ride, so routes continue tracking accurately when the screen locks. When no workout is active, LocationManager enters .idle mode with GPS completely off.

4. LIVE ACTIVITIES, WIDGETS, CONTROL CENTER & SIRI SHORTCUTS:
   - Starting any GPS workout starts a Dynamic Island & Lock Screen Live Activity (NSSupportsLiveActivities = true) with live distance, pace, timer, and interactive Pause/Resume via TogglePauseWorkoutIntent.
   - Home Screen (.systemSmall, .systemMedium) and Lock Screen (.accessoryCircular, .accessoryRectangular, .accessoryInline) widgets read live snapshots from group.com.borisdev.FootStepper.
   - Control Center widgets ("Start Walk", "Start Run") and Siri Shortcuts (StepperAppShortcuts: "Start a walk in Stepper", "Show today's steps in Stepper") deep-link directly into the app via stepper://.

5. NON-MEDICAL FITNESS DISCLAIMER (GUIDELINE 1.4.1):
   - Stepper and its AI Coach provide general fitness and wellness tracking only. Neither the app nor the AI Coach makes medical claims, diagnoses conditions, or substitutes for professional medical advice.

6. OPT-IN AI COACH ACTIVITY CONTEXT (GUIDELINE 5.1.3(i)):
   - By default, the AI Coach receives ONLY the message typed or dictated by the user (hasConsentedToActivityContext = false).
   - Sharing a brief, non-PII daily activity summary (today's steps, goal, 7-day average, streak, recent Stepper workout summaries) requires an explicit in-app opt-in toggle and can be revoked at any time. The AI Coach works normally without health context when declined.
   - AI requests route through our Firebase Cloud Function proxy protected by Firebase App Check (App Attest) + Firebase Authentication, with a server-enforced fair-use quota of 20 messages/day (UTC). No AI API keys are bundled in the app.

7. ZERO TRACKING / NO ATT PROMPT:
   - NSPrivacyTracking is false across both the main app and widget extension. Stepper collects zero advertising identifiers and performs zero cross-app or cross-website tracking, so no ATT prompt is displayed.

8. IN-APP ACCOUNT DELETION WITH APPLE TOKEN REVOCATION (GUIDELINE 5.1.1(v)):
   - Signed-in users can permanently delete their account and cloud data via Profile -> Account & Legal -> Delete Account.
   - The flow re-authenticates if needed, revokes the Sign in with Apple authorization token, executes our scoped Cloud Function (stepperDeleteUserData) to delete users/{uid}/stepper_workouts/* and users/{uid}/stepper_ai_usage/* (preserving sibling app Firestore collections), deletes the shared Firebase Auth user (after clearly warning that doing so signs the user out and removes login access to existing cloud data in sibling Serzhanovich apps such as FoodTracker and WorkoutTracker), and only on cloud success purges all local SwiftData workouts, Keychain credentials, UserDefaults, AI chat history, and Stepper App Group state. If cloud deletion fails (e.g., offline), an explicit error is shown and the app never reports false success.
```

---

## 8. TestFlight → Phased Release Verification & Submission Checklist

### 8.1 Build, Entitlements & Binary Gate (Blocking Checks)

- [ ] Built and archived with **Xcode 26+** and **iOS 26 SDK** (mandatory for App Store Connect uploads after April 28, 2026).
- [ ] Release configuration uses `DEBUG_INFORMATION_FORMAT = dwarf-with-dsym` and runs guarded `"Upload Crashlytics dSYMs"` phase cleanly.
- [ ] `Stepper.app/Info.plist` contains `CFBundleDisplayName = Stepper`, `NSSupportsLiveActivities = true`, `UIBackgroundModes = ["location"]`, `ITSAppUsesNonExemptEncryption = NO`, and `CFBundleURLSchemes = ["stepper"]`.
- [ ] `Stepper.app/PlugIns/StepperWidgetsExtension.appex` is embedded and signed with `com.borisdev.Stepper.Widgets`.
- [ ] Entitlements verified on App IDs in Apple Developer Portal:
  - `com.borisdev.Stepper`: Sign in with Apple, HealthKit (+ Background Delivery), App Attest (`production`), App Groups (`group.com.borisdev.FootStepper`, `group.com.borisdev.WorkoutTracker`).
  - `com.borisdev.Stepper.Widgets`: App Groups (`group.com.borisdev.FootStepper`, `group.com.borisdev.WorkoutTracker`).
- [ ] `plutil -lint` passes on `Stepper/Info.plist`, `Stepper/Stepper.entitlements`, `Stepper/PrivacyInfo.xcprivacy`, `StepperWidgetsExtension/Info.plist`, `StepperWidgetsExtension/StepperWidgets.entitlements`, and `StepperWidgetsExtension/PrivacyInfo.xcprivacy`.
- [ ] All 4 live GitHub Pages URLs return HTTP `200` with `barys.serzhanovich@gmail.com` and zero placeholder text (`index`, `privacy-policy`, `terms-of-service`, `support`).
- [ ] App Icon (`1024 × 1024`) includes Light, Dark, and alpha-free Tinted variants (`hasAlpha: no`).
- [ ] Zero third-party tracking SDKs (`NSPrivacyTracking = false`, no ATT prompt).

### 8.2 TestFlight Internal Testing (Day 1–2 — Physical iPhone + Physical iPad)

- [ ] Upload Release archive via **Xcode Organizer → Distribute App → App Store Connect**.
- [ ] Install on at least one physical **iPhone (`6.9"` class)** and one physical **iPad (`13"` class)** from TestFlight Internal group.
- [ ] Verify cold start onboarding flow (Guest mode + Sign in with Apple), confirming returning launches go directly to `MainTabsView` without resetting onboarding.
- [ ] Verify **Daylight** and **OLED Dark** themes + **EN** and **RU** language switching across every tab and sheet (zero clipped text, zero unreadable contrast, Dynamic Type XXL legible).
- [ ] Verify **3D Studio** (`Max` + `Sneaker`) smoothness, battery behavior (0 fps when backgrounded or Reduce Motion enabled), and zero crashes on tab switching.
- [ ] Record a 2+ minute outdoor GPS walk with the screen locked → confirm route continuity, Dynamic Island & Lock Screen Live Activity updates, interactive Pause/Resume button, HealthKit write (`brand="Stepper"`), and zero duplicate calorie count in Apple Health / FoodTracker.
- [ ] Add Home Screen (`.systemSmall` & `.systemMedium`), Lock Screen (`.accessoryCircular` & `.accessoryRectangular`), and Control Center (`Start Walk` / `Start Run`) widgets → verify live data updates and `stepper://` deep-link launches.
- [ ] Test Siri Shortcuts (`GetTodayStepsIntent`, `StartWalkIntent`).
- [ ] Test **AI Coach**: confirm default opt-out (`hasConsentedToActivityContext = false`), opt-in toggle, SSE streaming, microphone voice input, error retry banner, and fair-use quota messaging.
- [ ] Test **Profile → Account & Legal → Delete Account** end-to-end with a Sign in with Apple test account → confirm shared-login warning, Apple token revocation, cloud cleanup (`stepper_workouts` + `stepper_ai_usage`), full local wipe, and preserved sibling app Firestore collections.

### 8.3 TestFlight External Beta (Day 3–5)

- [ ] Submit build for **Beta App Review** with TestFlight "What to Test" notes (Guest + SIWA, outdoor GPS + Live Activity, Widgets, AI Coach).
- [ ] Run with external testers for 48–72 hours; monitor **Firebase Crashlytics** (target: `>= 99.5%` crash-free sessions, `0` P0 crashes, `0` Cloud Function `5xx` spikes in `stepperAiProxy`).
- [ ] Verify `6.9"` iPhone (6 EN + 6 RU) and `13"` iPad (6 EN + 6 RU) screenshots are uploaded and crisp in App Store Connect.

### 8.4 App Store Submission & 7-Day Phased Release Rollout

Select **Release this version using Phased Release** in App Store Connect upon approval so any unexpected field issue can be paused immediately:

| Rollout Day | Cumulative User Share | Monitoring Gate |
|---|---|---|
| **Day 1** | **1%** | Watch Crashlytics crash-free rate (`>= 99.5%`), App Check rejection rate, `stepperAiProxy` latency & `429` rates. |
| **Day 2** | **2%** | Review initial user feedback, HealthKit sync reports, and Widget refresh stability. |
| **Day 3** | **5%** | Confirm zero regressions on iOS 18 & iOS 26 devices across iPhone & iPad. |
| **Day 4** | **10%** | Verify OpenRouter proxy spend stays within daily budget envelope. |
| **Day 5** | **20%** | Check App Store ratings & reply promptly to any user reviews in App Store Connect. |
| **Day 6** | **50%** | Confirm sustained crash-free stability before full exposure. |
| **Day 7** | **100%** | Full release live (users manually searching/updating receive v1.0 immediately on any day). |

> **Pause Trigger:** Immediately pause Phased Release in App Store Connect if Crashlytics crash-free sessions drop below `99.0%`, if any `AccountDeletion` or `HealthKit` data-loss bug is reported, or if `stepperAiProxy` returns elevated `5xx` errors.
