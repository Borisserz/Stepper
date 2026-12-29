# Stepper — Архитектура, данные, сенсоры, Firebase, AI-коуч и безопасность

> Описана архитектура `Stepper` (`com.borisdev.Stepper`, iOS `17.0`, `SWIFT_VERSION = 5.0`, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, `0` test-таргетов), выявленные дефекты и целевое состояние после Wave 2 (`feature/ecosystem-sync-and-docs`).

---

## 1. Диаграмма архитектуры и потоков данных

```mermaid
flowchart TB
    subgraph UI["UI Layer (SwiftUI)"]
        App["footstepeRRApp (@main)"]
        Router["RootRouterView → MainTabsView"]
        Tabs["4 Redesign Tabs + AI Coach + Recorder + History"]
    end

    subgraph DI["Injected Services (@Observable / ObservableObject)"]
        AM["AccountManager"]
        SS["SettingsStore"]
        HKM["HealthKitManager\n(1 shared HKHealthStore — Wave 2)"]
        WR["WorkoutRecorder"]
        SM["SubscriptionManager (StoreKit 2)"]
        RM["RouteManager (ObservableObject)"]
        ESM["EcosystemSyncManager (Wave 2)"]
    end

    subgraph Singletons["Singletons & Duplicated Managers (Tech Debt)"]
        FS["FirestoreSyncService.shared"]
        AIC["AICoachService.shared"]
        LM["LocationManager ×3–5\n(per-view @StateObject!)"]
    end

    subgraph Storage["Local & Platform Storage"]
        SD["SwiftData\ngroup.com.borisdev.FootStepper/StepperDatabase.sqlite"]
        AG_FT["App Group: FootStepper\n(stepper_widget_snapshot_v1)"]
        AG_WT["App Group: WorkoutTracker\n(RW: stepper_activity_*, RO: workout_calories_*/water_liters_*/widget_data)"]
        HK["Apple HealthKit\n(steps RO; workouts/route/energy/dist RW)"]
        CL["CoreLocation (GPS)"]
    end

    subgraph Cloud["Cloud (disabled in 193e83d: no SPM!)"]
        FB["Firebase Auth / Firestore / App Check\n(serzhanovich-ecosystem-ce700)"]
        VAI["Vertex AI (gemini-2.5-flash)"]
    end

    App --> Router --> Tabs
    Tabs --> AM & SS & HKM & WR & SM & RM & ESM
    Tabs --> LM & AIC
    WR --> HKM & SD & FS & ESM
    HKM --> HK & ESM
    ESM --> AG_FT & AG_WT
    LM --> CL
    AM --> FB
    FS --> FB
    AIC --> VAI
```

---

## 2. Dependency Injection и управление состоянием

- **Внедрение в `footstepeRRApp.swift:4-69`:**
  - `5` сервисов `@Observable` через `.environment(...)`: `AccountManager`, `SettingsStore`, `HealthKitManager`, `WorkoutRecorder`, `SubscriptionManager` (в Wave 2 добавляется `EcosystemSyncManager`).
  - `1` legacy `ObservableObject`: `RouteManager` (`@StateObject` / `.environmentObject`).
- **Смешение парадигм:** современный `@Observable` (`AccountManager`, `SettingsStore`, `HealthKitManager`, `WorkoutRecorder`, `SubscriptionManager`, `AICoachService`) смешан с legacy `ObservableObject`/`@Published` (`LocationManager`, `RouteManager`, `SpeechManager`, `SearchDebouncer`).
- **2 глобальных синглтона в обход DI:** `FirestoreSyncService.shared` (`:26`) и `AICoachService.shared` (`:27`) — усложняют тесты и сохраняют состояние между аккаунтами.
- **Дублирование `LocationManager`:** создаётся независимо через `@StateObject` в `TodayDashboardView.swift:21`, `WalkGPSTabView.swift:20`, `RecordWorkoutView.swift:23` (плюс legacy `MainScreenView:143`, `GPSTabView:8`).
- **Дублирование `HKHealthStore`:** до Wave 2 независимые инстансы в `HealthKitManager.swift:49` и `WorkoutRecorder.swift:50`. В Wave 2 `WorkoutRecorder` переходит на единый store из `HealthKitManager`.
- **Наблюдение `scenePhase`:** в `193e83d` отслеживается только в `TodayDashboardView.swift:253` (переключение на вкладки 2–4 из фона не обновляет HK и не ставит на паузу 3D). В Wave 2 добавляется обновление `EcosystemSyncManager` на уровне корня.

---

## 3. Swift 6 и Concurrency аудит

**Настройки сборки (`Stepper.xcodeproj/project.pbxproj:281-285`):** `SWIFT_VERSION = 5.0`, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, `SWIFT_APPROACHABLE_CONCURRENCY = YES`, `SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY = YES`. `SWIFT_STRICT_CONCURRENCY` **не задан** (Swift 6 mode ещё не включён).

| # | Серьёзность | Баг | Файл / строка | Механизм сбоя и фикс |
|---|---|---|---|---|
| 1 | **P0** | SceneKit render-thread crash | `Stepper3DStudioView.swift:259-289, 417-430` | `nonisolated func renderer(_:updateAtTime:)` вызывается на фоновом потоке рендера, но сразу вызывает `MainActor.assumeIsolated { ... }` → `dispatch_assert_queue` краш. Фикс: убрать `assumeIsolated`, передавать состояние через lock/atomic или `SCNTransaction`. |
| 2 | **P0** | Auth → Cloud Restore race | `AccountManager.swift:103-115` → `OnboardingAuthView.swift:39` → `footstepeRRApp.swift:185` | `handleAppleResult` запускает fire-and-forget `Task` для Firebase Auth, а UI синхронно переходит к `MainTabsView`. `pullIfNeeded` видит `currentUID == nil` и молча пропускает восстановление. Фикс: `await` авторизацию до перехода роутера. |
| 3 | **P1** | Audio-thread race & retain cycle | `stepbystepmain.swift:34-113` (`SpeechManager`) | `inputNode.installTap` (`:87-89`) захватывает `self` сильно и читает MainActor-свойство `recognitionRequest` на real-time audio-потоке; callback (`:95-102`) вызывает `stopRecording()` off-main. Фикс: weak capture + `Sendable` буфер / `@MainActor` hop (или удалить вместе с legacy). |
| 4 | **P1** | Legacy HK continuations без отмены | `HealthKitManager.swift:209-313` | `withCheckedContinuation` оборачивает callback-запросы без `withTaskCancellationHandler { ... } onCancel: { store.stop(query) }` и глотает ошибки. Фикс: перейти на async `HKStatisticsQueryDescriptor` / `HKStatisticsCollectionQueryDescriptor` / `HKSampleQueryDescriptor`. |
| 5 | **P1** | MainActor-bound StoreKit listener | `SubscriptionManager.swift:169-182` | При `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` `Task` для `Transaction.updates` наследует `@MainActor` вместо `@concurrent` и не отменяется при деинициализации. |
| 6 | **P2** | Неочищаемые таймеры | `stepbystepmain.swift:464, 1691`, `AICoreViews.swift:249` | `Timer.scheduledTimer` без `invalidate()` на `onDisappear` (в legacy-файлах на удаление). |

---

## 4. Persistence и слой данных (`SwiftData`)

- **Конфигурация контейнера (`footstepeRRApp.swift:27-45`):**
  - В `193e83d`: если App Group `group.com.borisdev.FootStepper` вернул `nil`, путь падал в `FileManager.default.temporaryDirectory` (ОС может очистить `/tmp`!). В Wave 2 заменяется на `.applicationSupportDirectory/StepperStore`.
  - При исключении `ModelContainer(...)` приложение тихо создаёт `isStoredInMemoryOnly: true` — все тренировки исчезают после перезапуска без уведомления пользователя.
- **Схема и заглушки:**
  - В продакшн-схему входят `4` пустых `@Model`-заглушки (`AppUser`, `StepLog`, `AIRoute`, `BiomechanicData`, `footstepeRRApp.swift:191-194`).
  - Нет `VersionedSchema` / `SchemaMigrationPlan` и `#Index<WorkoutSession>([\.startedAt])`.
  - `@Attribute(.unique) var id: UUID` (`WorkoutModels.swift:18`) заблокирует CloudKit, если он понадобится.
- **Баг неупорядоченных полилиний:** to-many связи SwiftData в SQLite **не гарантируют порядок**. `WorkoutHistoryView.swift:80, 153, 155, 160, 200` и `FirestoreSyncService.swift:132` итерируют `session.locations` без сортировки по `\.timestamp` — маршруты могут «прыгать».
- **Потеря и расхождение данных:**
  - `OnboardingMetricsView.swift:55` — возраст/рост/вес/активность хранятся в локальном `@State` и выбрасываются при завершении.
  - `FirestoreSyncService.pullIfNeeded` (`:64-67`) прекращает работу, если локально есть ≥1 запись — нет merge между устройствами и нет retry-очереди для неудавшихся push (`:42-48`).
  - `WorkoutDetailView.swift:143-145` — до Wave 2 удаляет только из SwiftData (не из HK/Firestore) и не вызывает `dismiss()`.
  - `AccountManager.deleteAccount()` (`:177`) чистит только 4 ключа `UserDefaults` (`dailyStepGoal`, `userHeight`, `userWeight`, `userAge`), оставляя `settings.*`, `stepper.*`, `savedUsername`, `isUserSignedIn`, `hasSeenLeagueOnboarding` и `AICoachService.shared.transcript`.

---

## 5. Сенсоры: HealthKit, CoreLocation и CoreMotion

### 5.1 HealthKit (`HealthKitManager.swift`, `WorkoutRecorder.swift`)

- **P0 — Тихий отказ записи тренировок (`193e83d`):** `writeTypes` (`HealthKitManager.swift:77-84`) запрашивал только `workoutType()` и `workoutRoute()`, **пропустив** `.activeEnergyBurned`, `.distanceWalkingRunning`, `.distanceCycling`. Вызов `builder.addSamples(samples)` (`WorkoutRecorder.swift:291`) падал с ошибкой авторизации, которую глушил пустой `catch {}` (`:302-306`). **Чинится в Wave 2** (включая per-type `.sharingAuthorized` check, `>=60s` guard, `>=70%` overlap check, `HKMetadataKeySyncIdentifier` и проброс ошибок).
- **Расчёт калорий:** до Wave 2 `WorkoutRecorder.swift:60-72` использует фиксированные ставки на 75 кг. В Wave 2 добавляется чтение `.bodyMass` из HK с fallback `75` кг.
- **Пробелы чтения и UX:**
  - Нет `HKObserverQuery` и фоновой доставки (entitlement `healthkit.background-delivery` добавляется в Wave 2).
  - Устаревание кэша в полночь (`HealthKitManager.swift:155-185`): при `nil` старые значения вчерашнего дня не сбрасываются; при `0` шагах утром `allMetricsUnavailable` (`:58-63`) ошибочно показывает баннер «Health Denied».
  - Окно истории ограничено `35` днями (`:190`) — более старые месяцы в `StreakCalendarCurlSheet` пустые.

### 5.2 CoreLocation (`Managers.swift`, `WorkoutRecorder.swift`, `RecordWorkoutView.swift`)

- **P0 — Фоновая запись GPS не работает:** `LocationManager` (`Managers.swift:5-28`) не выставляет `allowsBackgroundLocationUpdates = true`, `pausesLocationUpdatesAutomatically = false`, `activityType = .fitness` и вызывает только `requestWhenInUseAuthorization()` (несмотря на `UIBackgroundModes = location` и `NSLocationAlwaysAndWhenInUseUsageDescription` в `project.pbxproj:262, 269`).
- **Постоянный расход батареи:** каждый из 3–5 инстансов `LocationManager` запускает `kCLLocationAccuracyBest` сразу в `didChangeAuthorization` (устаревший iOS 14 API) даже на вкладках без записи и не вызывает `stopUpdatingLocation()`.
- **Потеря точек и телепорты:** `didUpdateLocations` (`:25`) берёт только `locations.last`; `WorkoutRecorder.ingest` (`:167-174`) отбрасывает jitter (`<=1m`) и телепорты (`>=200m`) из `distanceMeters`, но **всё равно добавляет их в `locations`**; `RecordWorkoutView.swift:49-52` рисует сырые неотфильтрованные координаты.
- **Пауза и crash recovery:** перемещение на паузе соединяется прямой линией и добавляет до 199 м фантомной дистанции. Активный трек живёт только в RAM — падение/убийство процесса теряет тренировку.
- **Компас:** нет `startUpdatingHeading()` — `WalkGPSTabView.swift:28` хардкодит `headingDeg = 62`.

### 5.3 CoreMotion (`CMPedometer`)

- **`0%` реализации:** ни одного `import CoreMotion` во всём проекте, несмотря на `INFOPLIST_KEY_NSMotionUsageDescription` (`project.pbxproj:265`). Нет каденса, этажей и резервного счёта шагов без HealthKit.

---

## 6. Firebase, Backend, AI Coach и безопасность

### 6.1 Состояние Firebase SPM и проекта

- **P0:** в `Stepper.xcodeproj/project.pbxproj:67-68` `packageProductDependencies = ();` — все блоки `#if canImport(FirebaseCore|Auth|Firestore|AppCheck|FirebaseAI)` вырезаются компилятором.
- **Конфиг (`Stepper/GoogleService-Info.plist`):** общий проект **`serzhanovich-ecosystem-ce700`**, `BUNDLE_ID = com.borisdev.Stepper`, `IS_ANALYTICS_ENABLED = False`, `IS_ADS_ENABLED = False`.
- В репозитории отсутствуют `firebase.json`, Cloud Functions, Crashlytics и Remote Config.

### 6.2 Аудит `docs/firestore.rules` и лимита 1 MB

- **Критическая коллизия (`docs/firestore.rules:15-28`):** файл содержит `match /{document=**} { allow read, write: if false; }` и в `docs/firebase-setup.md:44-46` предлагает **перезаписать** правила проекта. Деплой этого файла **сломает продакшн** `FoodTracker`, `WorkoutTracker`, `FitRPG` и `Yoga1`! Кроме того, текущие общие правила (`FoodTracker/firestore.rules`) не содержат `match /users/{userId}/workouts/{sessionId}`, из-за чего синк Stepper получит `PERMISSION_DENIED`.
- **Рейтинг безопасности правил (`2/10`):**
  1. **Critical:** отсутствие изоляции / риск перезаписи общих правил `serzhanovich-ecosystem-ce700`.
  2. **Major (Storage Abuse):** нет лимитов размера документа, числа полей, длины строк и размера массива `locations`.
  3. **Moderate (Type Safety):** нет проверок типов (`is string`, `is number`, `is timestamp`, `is list`) и границ (`distanceMeters >= 0`, `elapsedSeconds >= 0`).
  4. **Minor (Update Bypass):** объединённый `allow read, write` позволяет менять неизменяемые `id` и `startedAt`.
- **1 MB document overflow (`FirestoreSyncService.swift:132-141`):** все GPS-точки пишутся сырыми объектами (6 полей + `Timestamp`) в один массив `locations`. Тренировка на 2.5–3 часа (`~10 000+` точек) превысит лимит Firestore 1 MB. **Фикс:** Google Encoded Polyline, subcollection чанков или Cloud Storage.

### 6.3 Auth, App Check и AI Coach (OWASP LLM10)

- **SIWA / Account Deletion (`FirebaseAuthBridge.swift:69-77`, `AccountManager.swift:159-185`):** nonce корректный (`SecRandomCopyBytes` + `SHA256`, мелкий дефект: в алфавите `chars` на `:86` пропущена `W`). Нет re-authentication перед `delete()` (падает с `requiresRecentLogin`), нет вызова Apple `revokeToken(withAuthorizationCode:)`. Гостевой режим не создаёт Firebase Anonymous Auth.
- **App Check (`FirebaseBootstrap.swift:44-53`):** в Release используется `DeviceCheckProviderFactory()` — рекомендован переход на **`AppAttestProviderFactory`** (iOS 14+).
- **AI Coach (`AICoachService.swift:45-97`):** модель `gemini-2.5-flash` через `FirebaseAI.firebaseAI(backend: .vertexAI())`, без стриминга.
  - **P0 OWASP LLM10 (нелимитированный биллинг):** нет проверки auth/подписки, нет суточной квоты, нет `GenerationConfig(maxOutputTokens:)`, нет лимита длины `prompt`.
  - Нет инъекции реального контекста HealthKit/тренировок (при этом важно соблюдать Guideline `5.1.3(i)` и не отправлять лишние мед-данные без согласия).
  - `offlineFallback` (`:51, :96`) добавляется прямо в `transcript` и уходит в Gemini на следующем запросе; `transcript` не очищается при logout.
- **Хранение секретов и PII:**
  - Захардкоженных API-ключей/токенов в исходниках **нет** (чисто). Все 4 `print(...)` обёрнуты в `#if DEBUG` (лучше мигрировать на `os.Logger` с `.private`).
  - **P1:** `AccountSnapshot` (`userID`, `displayName`, `email`) хранится в `UserDefaults.standard` (`AccountManager.swift:51, 189-194`) вместо **Keychain** — прямое расхождение с `docs/privacy-policy.md`.

---

## 7. Статус расширений платформы

| Расширение / API | Статус | Факт / пробел |
|---|---|---|
| **WidgetKit** | Отсутствует | Нет target; `WidgetsPreviewSheet` (`ProfileHubView.swift:492`) — статичный мокап |
| **ActivityKit** (Live Activities / Dynamic Island) | Отсутствует | Нет `ActivityAttributes`, нет `NSSupportsLiveActivities` |
| **watchOS** | Отсутствует | Нет Watch target, нет `WatchConnectivity`, нет `HKWorkoutSession` |
| **CoreMotion / `CMPedometer`** | Отсутствует | `0` импортов при наличии `NSMotionUsageDescription` |
| **CoreML / Vision** | Отсутствует | `0` моделей (упоминания остались только в legacy `CaloriePromoSheet`) |
| **Siri / AppIntents** | Отсутствует | Нет `AppIntents` / Shortcuts |
| **UserNotifications** | Отсутствует | `SettingsStore.notificationsEnabled` (`ProfileHubView.swift:408`) не подключён |
