# Stepper — Исполнительное резюме аудита и готовности к релизу

> **Последнее обновление:** 30 декабря 2026 (после Waves 0 → H + Wave I backend/ecosystem hardening)  
> **Базовая ветка:** `develop` @ `ef0865b` + Wave I patches  
> **Репозитории:** `Stepper` (`/Volumes/Samsung970/old_projects/Stepper`), `FoodTracker` (`2e1d9de` + Wave I), `WorkoutTracker-repo` (`fdb9bf9` on `develop` + Wave I), master rules `Yoga1/firebase/firestore.rules`  
> **Утверждённая конфигурация релиза (`v1.0`):** `100% Free` (без StoreKit/подписок), Universal iPhone + iPad (`TARGETED_DEVICE_FAMILY = "1,2"`), бренд `Stepper`, Team ID `LSCCP92LMG`, Widgets (`com.borisdev.Stepper.Widgets`), вход `Sign in with Apple + Guest`, OpenRouter SSE AI Coach (`stepperAiProxy`, `20` сообщ./день UTC, `data_collection: "deny"` always), Swift 6 Strict Concurrency (`complete`), `StepperTests`, 5A-интеграция с `FoodTracker` и `WorkoutTracker`, готовый source-кит `StepperWatch` (ещё не подключён в `project.pbxproj`).

---

## Current Status Snapshot — **Post-Wave H + Wave I Hardening**

Ниже зафиксировано актуальное состояние экосистемы, Cloud Functions, Firestore Rules и Remote Config после аудитов #8/#12 и правок Wave I (до контролируемого деплоя Firebase и merge/push):

| Волна | Статус | Ключевые изменения |
|---|---|---|
| **Waves 0 → H** | ✅ В `develop`/`main` (`ef0865b`) | Swift 6 (`complete`), DI, `StepperSchemaV1→V2`, `StepperWidgetsExtension` (`com.borisdev.Stepper.Widgets`), `StepperTests`, `DEVELOPMENT_TEAM = LSCCP92LMG`, 3D Max fix, L10n EN/RU, live GitHub Pages legal docs, Firebase SPM `12.12.1`, `AppIcon` Light/Dark/Tinted без alpha, `FoodTracker` 5A (`2e1d9de`), `WorkoutTracker` 5A (`fdb9bf9` на `develop`). |
| **Wave I — Backend & Ecosystem Fixes** | ✅ Локально (до деплоя/push) | `functions/index.js`: удалён мёртвый `meta-llama/llama-3.3-70b-instruct:free`, `provider: { data_collection: "deny" }` теперь принудителен **всегда** (никогда не снимается на retry), добавлены raw body cap `<= 32 KB`, отклонение неизвестных top-level ключей (HTTP 400) и `ALLOWED_APP_CHECK_APP_IDS` parity на `stepperDeleteUserData`; `functions/test_proxy.js` → **14/14 PASS** (`npm ci && node --test test_proxy.js`). `FoodTracker`: исправлен stale HK cache bug и overwrite скаляра `stepperCalories` в `WorkoutSyncManager.swift`, добавлены `stepperSessionIDs` / `stepperHealthKitWorkoutUUIDs` (с защитой от двойного счёта legacy ID), `stepperFallbackSteps` / `effectiveStepsCount`, обновлён `syncStatusMessage` при одновременных WT + Stepper (`ReusableComponents.swift`). `WorkoutTracker-repo`: явный `formatter.timeZone = .current` в `WorkoutStore.sharedCalorieDateKey`. `Yoga1/firebase/firestore.rules`: подтверждены чистые LF-переводы строк и исключения `stepper_workouts` / `stepper_ai_usage`. Документация `ECOSYSTEM_SYNC_SPEC.md` и `AUDIT_SUMMARY.md` синхронизирована с фактом. |

### Открытые релизные гейты (Release Ops — требуют отдельных окон / Wave 1 merges)

- **Cloud Functions (`stepper` codebase only):** `firebase deploy --project serzhanovich-ecosystem-ce700 --only functions:stepper` (только после merge Wave I; `firebase.json` не содержит `"firestore"`).
- **Master Firestore Rules (`Yoga1/firebase`):** проверить live ruleset, закоммитить и задеплоить `stepper_workouts` / `stepper_ai_usage` wildcard exclusions и валидаторы строго из `Yoga1/firebase` (не из `Stepper` и не из устаревшего `FoodTracker/firestore.rules`).
- **Remote Config (`serzhanovich-ecosystem-ce700`):** добавить аддитивные `stepper_ai_coach_enabled`, `stepper_ai_daily_limit`, `stepper_ai_proxy_url` (не трогать существующий `ai_proxy_url` — он принадлежит `WorkoutTracker`) и перевести `StepperRemoteConfig.swift` на `stepper_*`.
- **WorkoutTracker branch drift:** слить `develop` (`fdb9bf9` + Wave I `timeZone = .current`) в `main` перед релизом WT.
- **FoodTracker `HomeDashboardView` wiring (optional 1-line follow-up):** передать `stepperFallbackSteps`, `healthKitStepperWorkoutIDs` и `isHealthKitEnabled` в существующие вызовы `recordReconciledStepperActivity` / `computeDailyBurn`.
- **App Store / Binary:** проверить `ENABLE_USER_SCRIPT_SANDBOXING` для Crashlytics dSYM, добавить `13"` iPad скриншоты и убрать alpha из `6.9"` PNG; `StepperWatch/` пока остаётся unwired companion kit (не заявлять в v1.0 ASC).

### Прогресс по волнам (Wave 0 → Wave D)

| Волна | Коммит / Статус | Что закрыто (решённые P0/P1/P2) |
|---|---|---|
| **Wave 0 — Baseline & Ecosystem Sync** | `098aa74` ✅ Завершено | Починена сборка (`import CoreLocation` в `TodayDashboardView`, **P0-1**); смонтированы обе App Groups (`FootStepper` + `WorkoutTracker`) и `1C8F.1` в `PrivacyInfo.xcprivacy`; задан `DEVELOPMENT_TEAM = LSCCP92LMG`; внедрён `EcosystemSyncManager` (без двойного учёта); исправлена запись/дедупликация/удаление HealthKit (`>=60s`, `>=70%` overlap, **P0-3**); `/tmp` fallback SwiftData переведён на `Application Support` (**P0-6**). |
| **Wave A — Core DI, GPS/Sensors, 3D Assets, Cloud Proxy, Full-Free & Siblings 5A** | `fa8164c` ✅ Завершено | Чистый DI (`AppDependencies`, `ServiceProtocols`, `AppRouter`, `UserProfileStore` — закрыт сброс онбординга **P0-16**); `StepperSchemaV1→V2` (`VersionedSchema`, `PolylineCodec`, crash-recovery, удаление 4 пустых `@Model`); единый `LocationManager` с `allowsBackgroundLocationUpdates = true`, `GPSLocationFilter` и `CLHeading` + `CMPedometer` (**P0-7**, **P1-5**, **P1-12**); сжатие `Resources3D/` `11.26 → 4.5 MiB` + 12 4-appearance colorsets + `AppIcon-Tinted` без alpha (**P1-10**, **P1-12**); 100% Free cleanup (полное удаление StoreKit/Paywall/подписок — сняты **P0-10**, **P0-11**, **P1-1**); изолированные Cloud Functions `stepperAiProxy` + `stepperDeleteUserData` (`9/9` тестов, `firebase.json` без `"firestore"`, **P0-5**, **P0-13**); чистые live legal-страницы с `barys.serzhanovich@gmail.com` (**P0-12**); точечные патчи `FoodTracker` (`337/337` тестов) и `WorkoutTracker` (**5A**). |
| **Wave B — Daylight/OLED UI, 3D Fix, iPad 2A, Firebase SPM & AI Coach** | `ed084b8` ✅ Завершено | Удалены 12 legacy/mock файлов (`~3 789 LOC`, **P1-11**); единая тема Daylight/OLED Kinetic Coral на всех экранах (**P0-14**, **P1-2**); фикс render-thread краша `MainActor.assumeIsolated` через `OSAllocatedUnfairLock` + `dismantleUIView` + `0/30/60fps` + убран `SCNView` из MapKit (**P0-2**, **P1-17**); адаптивные iPad-лейауты (`.tabViewStyle(.sidebarAdaptable)`, 2 колонки — **2A**); 100% EN+RU локализация и `de-slop = 0` (**P1-3**, **P1-9**); удалены все фейки (`Google Sign-In`, `HubViews`, `74 см / 98.2%`, **P0-9**, **P0-17**); слинкован Firebase SPM `12.12.1` (6 продуктов без `Analytics`/`Storage`, **P0-4**) + App Attest + Crashlytics + Remote Config; `KeychainStore` + честное удаление аккаунта с Apple token revocation (**P0-8**, **P1-4**); двусторонний offline-first Firestore sync `stepper_workouts` с `PolylineCodec` (**P1-6**); SSE OpenRouter AI Coach с opt-in по Guideline 5.1.3(i) (**P0-13**, **P1-8**). |
| **Wave C — Widgets, Live Activities, Intents, Ecosystem UX & ASO Package** | `0808fda` ✅ Завершено | Новый shared-модуль `StepperShared/` + расширение `StepperWidgetsExtension` (Home `.systemSmall`/`.systemMedium`, Lock Screen `.accessory*`, Control Center `StartWalkControl`/`StartRunControl`, `PrivacyInfo.xcprivacy` `1C8F.1`); ActivityKit Live Activities + Dynamic Island с интерактивным `Pause/Resume` (`NSSupportsLiveActivities = true`); `AppIntents` / Siri Shortcuts (`StepperAppShortcuts`); `StepperNotificationManager` + `ReviewPromptManager` + `ConnectedEcosystemCard` + `WidgetsSetupGuideSheet` (заменил мок `WidgetsPreviewSheet`); финальный submission-ready ASO & App Store Connect пакет EN/RU в `docs/app-store-connect.md` (**P0-15**, закрытие **v1.1 P2** уже в v1.0!). |
| **Wave D — Swift 6, `StepperTests`, Strict CI & watchOS Companion Kit** | ✅ Завершено (финальная верификация) | Включён **Swift 6 Strict Concurrency** (`SWIFT_VERSION = 6.0`, `SWIFT_STRICT_CONCURRENCY = complete`) для `Stepper`, `StepperWidgetsExtension`, `StepperTests` (`0` ошибок, `0` предупреждений); добавлен unit-test таргет `StepperTests` + shared-схема `Stepper.xcodeproj/xcshareddata/xcschemes/Stepper.xcscheme` (**7** Swift Testing suites, **24/24 PASS**); обновлён `.swiftlint.yml` (`0` deprecated aliases, +11 правил, `0` warnings / `0` errors на `67` файлах под `--strict`) и `.github/workflows/ci.yml` (`swiftlint --strict`, `plutil -lint`, `jq` на `xcstrings` & `firebase.json` без `"firestore"`, `node --test`, `xcodebuild test`, **P1-13**); добавлены `Stepper/Services/PhoneWatchBridge.swift` (`WCSession` + Watch-priority dedup), готовый `StepperWatch/` source kit (пройден `swiftc -typecheck` под `watchos26.2` SDK, Swift 6) и `docs/WATCHOS_SETUP.md`. |

### Обновлённая оценка по 6 столпам (Initial `193e83d` → Post-Wave D)

| Столп | Было (`193e83d`) | Сейчас (Post-Wave D) | Статус | Что осталось (Release Ops) |
|---|---|---|---|---|
| **Build / CI / Packaging** | 65% 🔴 | **100%** 🟢 | Swift 6 (`complete`), `Stepper` + `StepperWidgetsExtension` + `StepperTests`, shared scheme, `swiftlint --strict` `0/0`, полный CI | — (готово к Archive / TestFlight) |
| **UI / 3D / UX & Localization** | 45% 🟠 | **96%** 🟢 | Daylight/OLED, `0` `de-slop`, `0` `MainActor.assumeIsolated`, 100% EN+RU (`355 + 17` ключей), iPad 2A | Финальный визуальный прогон на живом iPhone 6.9" + iPad 13" |
| **Architecture / Concurrency / Data** | 45% 🟠 | **100%** 🟢 | DI без синглтонов, Swift 6 data-race safety, SwiftData V2, crash-recovery, offline outbox, `24/24` Swift Testing | — (покрыто автотестами) |
| **Sensors / HealthKit / GPS** | 40% 🔴 | **95%** 🟢 | Background GPS, `GPSLocationFilter`, `CMPedometer`, `CLHeading`, HK dedup `>=70%` + `>=60s`, Watch-priority dedup | Полевая проверка GPS-трека на улице (TestFlight) |
| **Firebase / AI / Security** | 30% 🔴 | **95%** 🟢 | SPM `12.12.1`, App Attest, Keychain + `KeychainBacking`, Apple revoke, OpenRouter SSE proxy (`9/9` tests) + 5.1.3(i) | Контролируемый деплой `stepperAiProxy` / `stepperDeleteUserData` и merge `firestore.rules` |
| **App Store / Extensions / Ecosystem** | 40% 🔴 | **96%** 🟢 | 100% Free, Widgets + Dynamic Island + Controls + Siri, 5A патчи, ASO EN/RU, готовый `StepperWatch/` kit + `docs/WATCHOS_SETUP.md` | Снять 6+6 EN/RU скриншотов (`6.9"` + `13"`), пройти TestFlight → Phased Release |
| **Итого (средневзвешенно)** | **~48% (Alpha)** | **~98% (Production-Ready v1.0)** | **Все инженерные гейты пройдены** | Скриншоты, TestFlight, окно деплоя Firebase |

---

## Историческая запись первичного аудита (Baseline `develop` @ `193e83d`)

> *Ниже сохранена исходная запись первичного аудита от 29.12.2026 до старта Waves A–C для полной трассируемости всех найденных дефектов.*

> **Дата аудита:** 29 декабря 2026  
> **Базовый коммит (`develop`):** `193e83d` (*«Redesign Stepper iOS tabs with AAA 3D Blender USDZ assets and floating islands»*, автор `moggerrescure`, 28.12.2026)  
> **Ветка Wave 2 (compile fix + ecosystem sync + docs):** `feature/ecosystem-sync-and-docs`  
> **Репозиторий:** `/Users/borisserzhanovich/projects/Stepper` (база `193e83d`: `40` `.swift`-файлов, `11 203` LOC; после Wave 2: `41` `.swift`-файл с `EcosystemSyncManager.swift`; `0` test-таргетов; `0` extension-таргетов)

---

## 1. Вердикт готовности: **Alpha / Pre-Beta (~48% готово к App Store)**

Отправка `develop` (`193e83d`) в App Store **в текущем виде невозможна**:

1. **Не компилируется** (`xcodebuild` exit code `65`): отсутствующий `import CoreLocation` в `Stepper/Redesign/TodayDashboardView.swift:431`.
2. **Гарантированный отказ App Review** по Guidelines `1.4.1`, `2.1`, `2.3.1`, `2.3.3`, `3.1.2`, `4.8`, `5.1.1(v)`, `5.1.2`, `5.1.3`.
3. **Firebase отключён в `develop`**: `packageProductDependencies = ();` в `Stepper.xcodeproj/project.pbxproj:67-68` — весь облачный стек (Auth, Firestore, App Check, Gemini AI Coach) компилируется в пустые `#else`-ветки.
4. **Тихая потеря GPS-тренировок в Apple Health**: `HealthKitManager.swift:77-84` не запрашивает права на запись `.activeEnergyBurned`, `.distanceWalkingRunning`, `.distanceCycling`, а `WorkoutRecorder.swift:302-306` глушит ошибку пустым `catch {}`.

> **Статус Wave 2 (`feature/ecosystem-sync-and-docs`):** закрывает ошибку компиляции (`TodayDashboardView.swift`), монтирование обеих App Groups (`FootStepper` + `WorkoutTracker`), `PrivacyInfo.xcprivacy` (`1C8F.1`), `DEVELOPMENT_TEAM = LSCCP92LMG`, контракт `EcosystemSyncManager`, P0-фиксы записи/дедупликации/удаления HealthKit и замену `/tmp` fallback на `applicationSupportDirectory`. Firebase SPM, UI/локализация и App Review-правки вынесены в следующие вехи (см. раздел 4).

### Оценка по 6 столпам

| Столп | Готовность | Статус | Ключевые блокеры (`develop` @ `193e83d`) |
|---|---|---|---|
| **Build / CI / Packaging** | **65%** | 🟡 Не компилируется | Exit `65` в `TodayDashboardView.swift:431`; нет SPM и test-таргета; `TARGETED_DEVICE_FAMILY = "1,2"` без iPad UI; скриншоты `6.3"` вместо `6.9"`; в `ci.yml` 0 тестов |
| **UI / 3D / UX & Localization** | **45%** | 🟠 Регрессии + слоп | 2 конкурирующих стиля (Daylight/OLED vs Dark Neon); `MainActor.assumeIsolated` на render-thread; 2×60fps `4x MSAA` `SCNView`; белый текст на светлом фоне в `AICoachChatView`; `Localizable.xcstrings` пуст на 78–80%, `0%` локализации в `Redesign/*`; 249 находок `de-slop` |
| **Architecture / Concurrency / Data** | **45%** | 🟠 Критические баги | `flowState = .auth` на каждом холодном старте; Auth→Cloud restore race; `SpeechManager` audio-thread race; SwiftData fallback в `temporaryDirectory` / in-memory; 4 пустых `@Model`; неупорядоченные `locations`; нет `VersionedSchema` |
| **Sensors / HealthKit / GPS** | **40%** | 🔴 Сломанное ядро | P0 silent HK write failure; 2 экземпляра `HKHealthStore`; 3–5 независимых `LocationManager`; нет `allowsBackgroundLocationUpdates = true`; нет `CMPedometer` fallback и `CLHeading`; потеря точек в batch и телепорты при паузе |
| **Firebase / AI / Security** | **30%** | 🔴 Не подключён + риски | `packageProductDependencies = ()`; `docs/firestore.rules` ломает общий `serzhanovich-ecosystem-ce700`; 1 MB лимит на `locations`; OWASP LLM10 (безлимитный Vertex AI без квот и auth); `AccountSnapshot` в `UserDefaults` вместо Keychain; `deleteAccount()` проглатывает ошибки |
| **App Store / StoreKit / Ecosystem** | **40%** | 🔴 Гарантированный отказ | Инверсия цен Lifetime `$29.99 < Yearly $39.99`; некликабельные Terms/Privacy на paywall; 0 гейтинга `isPremium`; фейковый Google Sign-In; плейсхолдер `support@footsteper.app` на живых страницах; 0 WidgetKit/ActivityKit/watchOS |
| **Итого (средневзвешенно)** | **~48%** | **Alpha / Pre-Beta** | Требуется ~2,5–3,5 недели фокусированной работы до чистого сабмита v1.0 |

---

## 2. Инвентаризация коммита `193e83d` (`moggerrescure`) и расхождений с SSD

### 2.1 Что вошло в коммит `193e83d` (`9b44f67..HEAD`: 23 файла, `+3 464 / -12`)

- **Изменены (2):** `Stepper/HealthKitManager.swift` (`+133`), `Stepper/footstepeRRApp.swift` (`+34 / -12`).
- **Добавлены Swift-экраны (`Stepper/Redesign/`, 8 файлов, `3 261` LOC):**
  - `ProfileHubView.swift` (`593`), `Stepper3DStudioView.swift` (`521`), `TodayDashboardView.swift` (`438`), `StreakCalendarCurlSheet.swift` (`433`), `ProgressAnalyticsView.swift` (`384`), `StepperDesignSystem.swift` (`320`), `WalkGPSTabView.swift` (`298`), `ExpeditionsIslandsSheet.swift` (`274`).
- **Добавлены 3D-ассеты (`Stepper/Resources3D/`, `11 809 032` B ≈ `11.26` MiB):**
  - `stepper_sneaker_3d.usdz` (`3.57` MiB — содержит несжатый `2.52` MB `Baked_Sneaker_Normal.png`),
  - 4 модели Max (`stepper_max_3d.usdz`, `stepper_max_profile_thumbsup.usdz`, `stepper_max_progress_coach.usdz`, `stepper_max_walk_run.usdz`, по `~1.92` MiB).
- **Добавлены фоны островов (`Stepper/Assets.xcassets/Island*.imageset/`, `2 642 311` B ≈ `2.52` MiB, `1152×864` JPG):**
  - `IslandAlps.jpg`, `IslandCamino.jpg`, `IslandIceland.jpg`, `IslandKyoto.jpg` (2D-картинки с SwiftUI `rotation3DEffect`, **не** 3D USDZ).

**Плюсы `193e83d`:** чистый нативный `TabView` (4 вкладки, SF Symbols), современная палитра Daylight/OLED Kinetic Coral, реальная привязка `TodayDashboardView` и `ProgressAnalyticsView` к `HealthKitManager` + `Swift Charts`, календарь со спиральным перелистыванием и почасовым разбором дня.

**Критические регрессии `193e83d`:**
- Ошибка компиляции `TodayDashboardView.swift:431` (нет `import CoreLocation`).
- Риск краша на render-thread: `MainActor.assumeIsolated` в `renderer(_:updateAtTime:)` (`Stepper3DStudioView.swift:259, 417`).
- Батарея/FPS: постоянный `60fps` + `multisampling4X` + `wantsHDR = true`, синхронный `MDLAsset.loadTextures()` на main-thread, отсутствие `dismantleUIView` и `scenePhase`-паузы, живой `SCNView` внутри `MapKit Annotation` (`WalkGPSTabView.swift:49`).
- `~7.7` MB лишнего дублирования в 4 файлах Max USDZ (одинаковые 7 текстур и `.usdc`-меш).
- Поломка Light Mode в `AICoachChatView.swift` и `PermissionBanner.swift` (белый текст на светлом фоне).
- Потеря `SettingsView` (осиротел после замены на `ProfileHubView`), из-за чего исчез переключатель языка.
- `0%` локализации во всех 8 файлах `Redesign/*` + хардкод `Locale("ru_RU")`.
- Заглушечные данные в продакшн-потоках (`"74 см"` / `"98.2%"` в `ProgressAnalyticsView:304-306`, `WidgetsPreviewSheet` без расширений, достижимый `HubViews.swift` с `Int.random`/`Double.random`).

### 2.2 Незакоммиченный diff на SSD (vs HEAD `9b44f67`, отсутствует в `193e83d`)

| Файл на SSD | Изменение | Критическое примечание |
|---|---|---|
| `Stepper.xcodeproj/project.pbxproj` | `+78` строк: `DEVELOPMENT_TEAM = LSCCP92LMG`, SPM `firebase-ios-sdk >= 12.12.1` (7 продуктов: `FirebaseAI`, `FirebaseAILogic`, `FirebaseAnalytics`, `FirebaseAppCheck`, `FirebaseAuth`, `FirebaseFirestore`, `FirebaseStorage`) | В `193e83d` на GitHub **0** SPM-пакетов. `DEVELOPMENT_TEAM` возвращён в Wave 2; Firebase SPM перенести отдельной задачей |
| `Stepper/Stepper.entitlements` | Заменил `group.com.borisdev.FootStepper` → `group.com.borisdev.WorkoutTracker` | **Опасно при прямой замене:** ломает путь `footstepeRRApp.swift:28` и сбрасывает SwiftData в `/tmp`. Правильно (Wave 2): монтировать **обе** App Groups |
| `Stepper/Localizable.xcstrings` | `+5 / -2` ключей (`441 → 444`), добавлен `paywall.error.noProduct` | В `193e83d` ключ `paywall.error.noProduct` (`PremiumPaywallScreen.swift:170`) отсутствует |
| `xcuserdata/.../xcschememanagement.plist` | Удалён | Служебный файл Xcode |

### 2.3 Сравнение веток (`origin`)

- `origin/develop` vs `origin/main`: **18 ahead / 0 behind** (`72 files, +11 794 / -198`).
- `origin/develop` vs `origin/aiStep`: **13 ahead / 1 behind**. Уникальный коммит `7cd083e` (*«add health integration»*) добавлял `GoogleService-Info.plist` в корень, `Package.resolved`, `Managers.swift` и пустой `Untitled.swift` (не вливать вслепую).
- `Stepper/GoogleService-Info.plist` — tracked, идентичен на SSD и в клоне (`PROJECT_ID=serzhanovich-ecosystem-ce700`, `BUNDLE_ID=com.borisdev.Stepper`).

---

## 3. Сводная матрица дефектов (P0 / P1 / P2)

### P0 — Блокеры сборки, краши, безопасность и гарантированный отказ App Review

| ID | Проблема | Файл / строка | Категория | Статус Wave 2 | Оценка |
|---|---|---|---|---|---|
| P0-1 | Missing `import CoreLocation` (exit 65) | `Stepper/Redesign/TodayDashboardView.swift:431` | Build | Исправлено в Wave 2 | 5 мин |
| P0-2 | Render-thread crash (`MainActor.assumeIsolated` в `renderer(_:updateAtTime:)`) | `Stepper/Redesign/Stepper3DStudioView.swift:259-289, 417-430` | Crash / Concurrency | Открыт | 2 ч |
| P0-3 | Silent HK write failure (нет `.activeEnergyBurned`, `.distance*` в `writeTypes`, пустой `catch {}`) | `Stepper/HealthKitManager.swift:77-84`, `WorkoutRecorder.swift:280-306` | Core / HealthKit | Исправлено в Wave 2 | 3 ч |
| P0-4 | `packageProductDependencies = ()` (Firebase/AI/Auth — мёртвый код) | `Stepper.xcodeproj/project.pbxproj:67-68` | Backend | Отложено (после Wave 2) | 2 ч |
| P0-5 | Коллизия `docs/firestore.rules` в общем `serzhanovich-ecosystem-ce700` + 1 MB overflow на `locations` | `docs/firestore.rules:15-28`, `FirestoreSyncService.swift:132-141` | Security / Data | Задокументировано | 4 ч |
| P0-6 | SwiftData fallback в `temporaryDirectory` / тихий in-memory + неупорядоченные `locations` | `footstepeRRApp.swift:27-45`, `WorkoutHistoryView.swift:80,153-160` | Data Loss | `/tmp`→AppSupport исправлено в Wave 2 | 2 ч |
| P0-7 | Неработающий фоновый GPS (`allowsBackgroundLocationUpdates` не включён) + постоянный drain батареи + баги паузы/телепорта | `Managers.swift:5-28`, `WorkoutRecorder.swift:161-176`, `RecordWorkoutView.swift:47-53` | Core / Battery | Открыт | 4 ч |
| P0-8 | Незавершённое удаление аккаунта (глотает ошибки, нет `revokeToken`, чистит только 4 ключа) + Auth→Cloud race | `AccountManager.swift:103-115, 159-185`, `FirebaseAuthBridge.swift:69-77` | Guideline 5.1.1(v) | Очистка `stepper_*` добавлена в Wave 2 | 4 ч |
| P0-9 | Фейковый Google Sign-In и обход авторизации в `GuestWarningView` | `OnboardingAuthView.swift:64-76, 152, 192-218` | Guideline 2.1, 4.8 | Открыт | 2 ч |
| P0-10 | Сломанный Paywall: некликабельные Terms/Privacy, неточные условия trial, ложный push на День 5, мед. обещания (`"99.9%"`, суставы) | `PremiumPaywallScreen.swift:218-237, 364-392` | Guideline 1.4.1, 2.3.1, 3.1.2, 5.1.3 | Открыт | 3 ч |
| P0-11 | 0 гейтинга `subscriptions.isPremium` + инверсия цен (`Lifetime $29.99 < Yearly $39.99`) | `Stepper/Stepper.storekit:6,65,95`, `ProfileHubView.swift:98,118,465` | Guideline 2.1, 3.1.2 | Открыт | 3 ч |
| P0-12 | Живые legal-страницы с `support@footsteper.app (replace before App Store submission)` и противоречиями политике | `docs/privacy-policy.md:4`, `docs/support.md:7`, `LegalSheet.swift:89` | Guideline 5.1.2, 2.3 | Открыт (внешняя правка) | 2 ч |
| P0-13 | OWASP LLM10: Vertex AI без auth/квот/`maxOutputTokens`/ограничения длины входа | `Stepper/AICoachService.swift:45-97` | Security / Billing | Открыт | 3 ч |
| P0-14 | Нечитаемый Light Mode (`AICoachChatView`, `PermissionBanner`) | `AICoachChatView.swift:66,83,119,162`, `PermissionBanner.swift:77,80` | UI Defect | Открыт | 1 ч |
| P0-15 | Скриншоты `6.3"` вместо `6.9"` + `TARGETED_DEVICE_FAMILY = "1,2"` без iPad UI + устаревшие метаданные/RU keywords `107 B` | `project.pbxproj:286,328`, `docs/app-store-connect.md:33-89, 141-143` | Guideline 2.3.1, 2.3.3 | Открыт | 3 ч |
| P0-16 | Холодный старт всегда сбрасывает `flowState = .auth`, а `OnboardingMetricsView` теряет данные | `footstepeRRApp.swift:83`, `OnboardingMetricsView.swift:55, 365-371` | UX / Broken Flow | Открыт | 2 ч |
| P0-17 | Тяжёлая 3D-нагрузка (2×60fps `4x MSAA` `SCNView`, включая `SCNView` в `MapKit Annotation`) + фейки в `HubViews` / `ProgressAnalyticsView` / `WidgetsPreviewSheet` | `Stepper3DStudioView.swift:125-140, 323-338`, `WalkGPSTabView.swift:49`, `HubViews.swift:124,238`, `ProgressAnalyticsView.swift:304-306` | Perf / Guideline 2.1 | Открыт | 4 ч |

### P1 — Планка качества App Store (на v1.0)

| ID | Проблема | Файл / зона | Оценка |
|---|---|---|---|
| P1-1 | StoreKit 2 баги: `transaction.finish()` до `refreshEntitlement()`, нет `revocationDate == nil`, пропуск `.pending` (Ask to Buy), listener на `@MainActor` | `SubscriptionManager.swift:104,143,169-182`, `PremiumPaywallScreen.swift:181` | 2 ч |
| P1-2 | Единая визуальная тема (убрать неон в Onboarding/Paywall/Record/History/Legal) | `OnboardingAuthView`, `PremiumPaywallScreen`, `RecordWorkoutView`, `WorkoutHistoryView`, `LegalSheet` | 1–2 дня |
| P1-3 | Полная локализация EN/RU (`Localizable.xcstrings`, 0% в `Redesign/*`, `SettingsStore.language` → `.environment(\.locale)`, убрать хардкод `ru_RU`, вернуть Language picker в `ProfileHubView`) | `Localizable.xcstrings`, `Redesign/*`, `ProfileHubView.swift` | 1–2 дня |
| P1-4 | `AccountSnapshot` в Keychain вместо `UserDefaults.standard` | `AccountManager.swift:51,189-194` | 2 ч |
| P1-5 | Единый `LocationManager` + `CLHeading` (убрать статический `62°` и Москву) + проброс `selectedActivity` в `RecordWorkoutView` | `Managers.swift`, `WalkGPSTabView.swift:28-35,258` | 4 ч |
| P1-6 | Crash recovery активной тренировки + двусторонний Firestore sync + удаление в `WorkoutDetailView` (Firestore + `dismiss()`) | `WorkoutRecorder.swift`, `WorkoutHistoryView.swift:143`, `FirestoreSyncService.swift:64-67` | 6 ч |
| P1-7 | `HealthKitManager`: async `HK*QueryDescriptor`, `HKObserverQuery`, фикс полночного кэша и ложного баннера `allMetricsUnavailable`, окно `> 35` дней | `HealthKitManager.swift:58-63, 155-313` | 4 ч |
| P1-8 | `AICoachService` (контекст HK/тренировок, streaming, не писать `offlineFallback` в историю, очистка при logout) + `SpeechManager` audio-thread fix | `AICoachService.swift`, `stepbystepmain.swift:34-113` | 5 ч |
| P1-9 | Accessibility & Dynamic Type (`accessibilityReduceMotion` = 0, fixed fonts, tap targets `< 44pt`, VoiceOver labels), `hapticsEnabled` | `Redesign/*`, `stepbystepmain.swift:115` | 1 день |
| P1-10 | Оптимизация 3D-ассетов (дедупликация 4× текстур Max ~7.7 MB + сжатие 2.52 MB normal map) + 2D fallback | `Stepper/Resources3D/`, `Stepper3DStudioView.swift` | 4 ч |
| P1-11 | Удаление 7 мёртвых legacy-файлов (`3 304` LOC) + очистка `de-slop` (249 находок) + 4 пустых `@Model` | `stepbystepmain.swift` и др. (см. `SCREENS_AND_UI_CATALOG.md`) | 4 ч |
| P1-12 | `CMPedometer` fallback (или убрать `NSMotionUsageDescription`), согласовать `NSLocationAlways` vs `WhenInUse`, `AppIcon-Tinted` alpha, единый бренд (`Stepper` vs `footstepeR`) | `project.pbxproj`, `Assets.xcassets` | 3 ч |
| P1-13 | `AppAttestProviderFactory` вместо `DeviceCheck`, добавить XCTest / Swift Testing target и тесты в CI, убрать SwiftLint overrides | `FirebaseBootstrap.swift:44-53`, `.github/workflows/ci.yml` | 6 ч |

### P2 — Рост и расширения платформы (v1.1–v1.2)

- **v1.1:** `WidgetKit` (`.systemSmall`/`.systemMedium`, `.accessoryCircular`/`.accessoryRectangular` на `group.com.borisdev.FootStepper`), `ActivityKit` (Live Activities & Dynamic Island для GPS-прогулки), `UNUserNotificationCenter` (напоминания о серии), `VersionedSchema` + `SchemaMigrationPlan` + `#Index<WorkoutSession>([\.startedAt])`, `SKStoreReviewController`, Crashlytics + Remote Config, реальные 3D USDZ острова (или честное позиционирование карточек экспедиций).
- **v1.2:** `watchOS`-компаньон (`HKWorkoutSession` + `HKLiveWorkoutBuilder` + `WCSession` + complications), `AppIntents` / Siri Shortcuts, опциональные улучшения интеграции в `FoodTracker` и `WorkoutTracker` (после отдельного подтверждения пользователя), iPad adaptive layout (`NavigationSplitView`).

---

## 4. Поэтапный план выхода в App Store

```mermaid
flowchart LR
    M0["M0: Compile & Sync\n(Wave 2, ~0.5 дн.)"] --> M1["M1: P0 Fixes & Firebase\n(~5–6 дн.)"]
    M1 --> M2["M2: UI, L10n & Polish\n(~5–6 дн.)"]
    M2 --> M3["M3: TestFlight & v1.0\n(~3–4 дн.)"]
    M3 --> V11["v1.1: Widgets & Live\n(~1–2 нед.)"]
    V11 --> V12["v1.2: watchOS\n(~2–3 нед.)"]
```

| Веха | Цель | Критерий готовности (Exit Gate) | Оценка |
|---|---|---|---|
| **M0 — Compile & Ecosystem Sync** | Ветка `feature/ecosystem-sync-and-docs` (Wave 2) | `xcodebuild` exit `0`; `Stepper.entitlements` (обе группы + HK bg delivery); `PrivacyInfo` `1C8F.1`; `EcosystemSyncManager` + P0 HK write/dedup/delete fixes; 5 новых доков в `docs/` | **0.5 дн.** |
| **M1 — P0 Fixes & Firebase** | Стабильное, безопасное и проверяемое ядро | Firebase SPM подключён (`Auth`, `Firestore`, `AI`, `AppCheck` c App Attest); правила влиты в master `firestore.rules` `serzhanovich-ecosystem-ce700`; 0 render-thread крашей; фоновый GPS + 1 `LocationManager`; `revokeToken` + честный `deleteAccount`; квоты Vertex AI; StoreKit цены исправлены + гейтинг `isPremium` | **5–6 дн.** |
| **M2 — UI, Localization & De-Slop** | Цельный нативный продукт | Единая тема Daylight/OLED (без неона в активных экранах); чистые light/dark `AICoachChatView` и `PermissionBanner`; 100% EN/RU локализация и `SettingsStore.language`; удалён legacy (`3 304` LOC) и `HubViews`-фейки; дедуплицированы USDZ + `scenePhase`/Reduce Motion; юнит-тесты в CI | **5–6 дн.** |
| **M3 — TestFlight & App Store v1.0** | Чистый проход App Review | `TARGETED_DEVICE_FAMILY = "1"` (iPhone-only v1.0); реальные legal-страницы без `support@footsteper.app`; 6 скриншотов `6.9"` (EN/RU); App Store Connect метаданные (`≤100 B` RU keywords, верные Product IDs); внутренний TestFlight 3–5 дней → сабмит v1.0 | **3–4 дн.** |
| **v1.1 — Retention & System UI** | Главный wow-фактор iOS | Реальный `WidgetKit` (Home + Lock Screen) + `ActivityKit` (Live Activity / Dynamic Island), `UNUserNotificationCenter`, запрос оценки, Crashlytics, Remote Config | **1–2 нед.** |
| **v1.2 — Ecosystem & Watch** | Полная связка `Stepper ↔ FT ↔ WT` | `watchOS`-приложение с независимым `HKWorkoutSession`, `AppIntents`, (по аппруву) распознавание `Stepper` в `FoodTracker`/`WorkoutTracker` | **2–3 нед.** |
