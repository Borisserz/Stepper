# Stepper — Спецификация синхронизации `Stepper ↔ FoodTracker ↔ WorkoutTracker`

> Спроектирована по результатам реверс-инжиниринга живых репозиториев `FoodTracker`, `WorkoutTracker-repo` и `Stepper` (`develop` @ `193e83d`).  
> **Инвариант безопасности:** `FoodTracker` и `WorkoutTracker` работают с `0` изменений — все записи `Stepper` строго аддитивны и изолированы префиксом `stepper_*`.

---

## 1. Контракт существующей экосистемы (`FoodTracker` и `WorkoutTracker`)

### 1.1 Идентичность, App Groups и URL-схемы

| Приложение | Bundle ID | Extensions | Team ID | App Groups | URL Scheme | `LSApplicationQueriesSchemes` | Firebase |
|---|---|---|---|---|---|---|---|
| **FoodTracker** | `com.borisdev.FoodTracker2026` | `.FoodTrackerWidgetExtension` | `LSCCP92LMG` | `group.com.borisdev.FoodTracker2026`, `group.com.borisdev.WorkoutTracker` | `foodtracker://` | `workouttracker` | `serzhanovich-ecosystem-ce700` |
| **WorkoutTracker** | `com.borisdev.WorkoutTracker` | `.statswidget2026`, `.WorkoutTimerWidget`, `.watchapp2026` | `LSCCP92LMG` | `group.com.borisdev.WorkoutTracker` | `workouttracker://` | `foodtracker` | `serzhanovich-ecosystem-ce700` |
| **Stepper** (`193e83d`) | `com.borisdev.Stepper` | *(нет)* | *(не задан)* | `group.com.borisdev.FootStepper` | *(нет)* | *(нет)* | `serzhanovich-ecosystem-ce700` |
| **Stepper** (Wave 2) | `com.borisdev.Stepper` | *(нет; v1.1 Widgets)* | `LSCCP92LMG` | `group.com.borisdev.FootStepper`, `group.com.borisdev.WorkoutTracker` | `stepper://` | `foodtracker`, `workouttracker` | `serzhanovich-ecosystem-ce700` |

### 1.2 Общая шина `group.com.borisdev.WorkoutTracker`

Darwin-уведомления (`CFNotificationCenter`) не используются ни в `FoodTracker`, ни в `WorkoutTracker`. Синхронизация: **pull-on-foreground + `WidgetCenter.shared.reloadAllTimelines()`**.

**Формат ключа даты (единый во всех 3 приложениях):** `Calendar(identifier: .gregorian)`, `Locale(identifier: "en_US_POSIX")`, `TimeZone.current`, `"yyyy-MM-dd"`.

| Ключ / файл | Тип | Владелец (Writer) | Читатели | Код-ссылки | Правило для `Stepper` |
|---|---|---|---|---|---|
| `workout_calories_yyyy-MM-dd` | `Int` (ккал) | **ТОЛЬКО `WorkoutTracker`** (пересчитывает из SwiftData, удаляет при `0`/wipe) | `FoodTracker` | WT `WorkoutStore.swift:140-188, 238, 426`; FT `WorkoutSyncManager.swift:75-77, 107-111`, `HomeDashboardView.swift:561, 627`, `ReusableComponents.swift:346-392` | **READ-ONLY** (никогда не писать — WT перезатрёт и FT удвоит ккал!) |
| `water_liters_yyyy-MM-dd` | `Double` (л; `nil` = unset, `0.0` = явный сброс) | `WorkoutTracker` ↔ `FoodTracker` (3-way sync) | WT, FT, FTWidget | WT `DashboardViewModel.swift:129-161`, `WorkoutDetailViewModel.swift:632-639`; FT `WorkoutSyncManager.swift:79-81, 145-167, 464-563`, `DataModels.swift:1053` | **READ-ONLY** |
| `widget_data` | `Data` (JSON `WidgetData`: `streak`, `weeklyTarget`, `weeklyStats:[{label,count}]`, `recoveredMuscles`, `aiTip`, `totalVolumeTons`) | `WorkoutTracker` | WT `StatsWidget` | WT `WidgetDataShared.swift:5-81`, `WidgetSyncService.swift:44-51`, `WorkoutStore.swift:147` | **READ-ONLY** (defensive decode) |
| `WorkoutDatabase.sqlite` | SwiftData | `WorkoutTracker` | `WorkoutTracker` | WT `WorkoutTrackerApp.swift:384-385` | **НЕ ТРОГАТЬ** |
| `pendingWidgetAction`, `show_foodtracker_promo_enabled` | `String`, `Bool` | `WorkoutTracker` | `WorkoutTracker` | WT `OpenWorkoutAppIntent.swift:24`, `WorkoutTrackerApp.swift:356`, `RemoteConfigManager.swift:55-57` | **НЕ ТРОГАТЬ** |

> Контейнер `group.com.borisdev.FoodTracker2026` (`FoodDatabase.sqlite`, `useMetricSystem`, `lastWidgetStoreMutationAt`, `wt_last_synced_water_*`, `pending_hk_water_*`) приватен для `FoodTracker` — `Stepper` его **не** монтирует (принцип минимальных привилегий).

### 1.3 HealthKit-контракт `FoodTracker` и `WorkoutTracker`

- **FoodTracker** (`FoodTracker/Services/HealthKitManager.swift`):
  - **Reads** (`:137-141, 188`): `.bodyMass`, `.stepCount`, `.activeEnergyBurned`, `workoutType()`.
  - **Writes** (`:142-147, 193`): `.dietaryWater`, `.dietaryEnergyConsumed`, `.activeEnergyBurned`, `.bodyMass`, `workoutType()` (бренд `"FoodTracker"`, `:393`).
  - **Классификация (`:453-509`):** `fetchExternalWorkoutBreakdown` отделяет `com.borisdev.WorkoutTracker*` / бренд `"AI Workout"` (`workoutTrackerCalories`) от **всех остальных внешних `HKWorkout`** (`otherExternalCalories` — сюда **автоматически попадает `com.borisdev.Stepper`**!).
  - **Формула (`WorkoutSyncManager.swift:624-643`):**
    ```swift
    wtAndSharedWorkouts = max(0, max(workoutTrackerCalories, hkWorkoutTrackerCalories))
    externalWorkouts    = wtAndSharedWorkouts + max(0, otherExternalWorkoutCalories)
    totalWorkouts       = max(0, localActivityCalories) + externalWorkouts
    activeBurn          = isHealthKitEnabled
        ? max(max(0, hkTotalActiveCalories), totalWorkouts)
        : totalWorkouts
    ```
  - **Guideline 5.1.3(i):** `FoodTracker` исключает HK `activeCaloriesBurned` из AI-промптов (`AICoachViewModel.swift:83, 122`, `NutritionMath.swift:368`).
- **WorkoutTracker** (`WorkoutTracker/CoreLogic/Managers/HealthKitManager.swift`, `WatchWorkoutManager.swift`):
  - **Reads** (`:54`): `.bodyMass`, `.heartRate`, `.activeEnergyBurned`, `.stepCount`, `.dietaryWater`, `.heartRateVariabilitySDNN`, `.restingHeartRate`, `.sleepAnalysis`.
  - **Writes** (`:50-53`): `.bodyMass`, `workoutType()`, `.activeEnergyBurned`, `.dietaryWater`, `.distanceWalkingRunning` (бренд `"AI Workout"`, guard `>= 60s` `:245`). Watch-приложение сохраняет `HKLiveWorkoutBuilder` и подавляет дублирующую запись на iPhone (`:74-96`).

---

## 2. Архитектура интеграции `Stepper` (Wave 2)

```mermaid
flowchart LR
    subgraph Stepper["Stepper (com.borisdev.Stepper)"]
        WR["WorkoutRecorder\n(>=60s, <70% overlap,\nper-type auth, 3 UUIDs)"]
        HKM["HealthKitManager\n(1 HKHealthStore)"]
        ESM["EcosystemSyncManager"]
    end

    subgraph Bus["Shared Bus"]
        HK["Apple HealthKit\n(brand='Stepper', SyncID)"]
        AG_WT["group.com.borisdev.WorkoutTracker\nstepper_activity_yyyy-MM-dd"]
        AG_FS["group.com.borisdev.FootStepper\nstepper_widget_snapshot_v1"]
    end

    subgraph Siblings["Sibling Apps (0 changes)"]
        FT["FoodTracker\n(otherExternalCalories + max formula)"]
        WT["WorkoutTracker\n(workout_calories_*, water_liters_*, widget_data)"]
    end

    WR --> HKM --> HK
    HKM --> ESM
    WR --> ESM
    ESM -->|write ONLY stepper_*| AG_WT
    ESM -->|write snapshot| AG_FS
    AG_WT -->|READ-ONLY| ESM
    HK --> FT
    HK --> WT
```

### 2.1 Entitlements и Privacy (`Stepper`)

- **`Stepper/Stepper.entitlements`:** сохраняется `group.com.borisdev.FootStepper` (чтобы существующий `StepperDatabase.sqlite` не потерялся!) **+** добавляется `group.com.borisdev.WorkoutTracker` + `com.apple.developer.healthkit.background-delivery = true`.
- **`Stepper.xcodeproj/project.pbxproj` + `Stepper/Info.plist`:** `DEVELOPMENT_TEAM = LSCCP92LMG` (обязателен одинаковый Team ID для App Groups); `INFOPLIST_FILE = Stepper/Info.plist` подключает частичный plist (объединяется с `GENERATE_INFOPLIST_FILE = YES`, исключён из Copy Bundle Resources) с URL scheme `stepper://` и `LSApplicationQueriesSchemes = ["foodtracker", "workouttracker"]`.
- **`Stepper/PrivacyInfo.xcprivacy`:** причина **`1C8F.1`** добавлена в `NSPrivacyAccessedAPICategoryUserDefaults` рядом с `CA92.1`.

### 2.2 JSON-схемы `EcosystemSyncManager`

#### 1) `stepper_activity_yyyy-MM-dd` → `group.com.borisdev.WorkoutTracker` (ротация > 35 дней)

```swift
nonisolated struct StepperDailyActivityPayload: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1
    static let keyPrefix = "stepper_activity_"

    let schemaVersion: Int
    let dateKey: String                // "yyyy-MM-dd" (Gregorian, en_US_POSIX, TimeZone.current)
    let updatedAt: Date
    let steps: Int                     // HK кумулятивные шаги дня (read-only mirror)
    let stepGoal: Int
    let distanceMeters: Double         // HK дистанция ходьбы/бега за день
    let activeCaloriesBurned: Int      // HK активные ккал за день
    let stepperWorkoutCalories: Int    // ТОЛЬКО GPS-тренировки Stepper за dateKey
    let stepperWorkoutCount: Int
    let stepperWorkoutDistanceMeters: Double
    let stepperWorkoutIDs: [String]    // UUID HKWorkout для точной дедупликации
    let streakDays: Int
    let sourceBundleID: String         // "com.borisdev.Stepper"
}
```

#### 2) `stepper_widget_snapshot_v1` → `group.com.borisdev.FootStepper`

Компактный снимок текущего дня для будущих расширений `WidgetKit` / `ActivityKit` (v1.1), с вызовом `WidgetCenter.shared.reloadAllTimelines()`.

#### 3) Безопасная очистка `clearStepperEcosystemState()`

При выходе или удалении аккаунта удаляются **только** ключи с префиксом `stepper_` (`stepper_activity_*`, `stepper_widget_snapshot_v1`). Ключи `workout_calories_*`, `water_liters_*`, `widget_data` никогда не затрагиваются.

### 2.3 Жизненный цикл тренировки и удаление по 3 UUID

- **`WorkoutRecorder`:**
  1. Использует общий `HKHealthStore` из `HealthKitManager`.
  2. Считает MET-калории по `.bodyMass` из HealthKit (fallback `75` кг).
  3. **Guard `>= 60s`:** короткие тесты `< 60` сек не экспортируются в HealthKit.
  4. **Overlap-проверка `>= 70%`:** перед записью ищет внешние `HKWorkout`, перекрывающие `>= 70%` интервала `[startedAt, endedAt]`. При совпадении (например, запись шла с Apple Watch или `WorkoutTracker`) запись в HK пропускается, фиксируется `healthKitSyncSkippedReason = "overlapping_external_workout"`.
  5. **Per-type auth:** добавляет energy/distance samples только при `authorizationStatus(for:) == .sharingAuthorized`.
  6. **Метаданные:** `HKMetadataKeyWorkoutBrandName: "Stepper"`, `HKMetadataKeySyncIdentifier: "com.borisdev.Stepper.workout.\(session.id.uuidString)"`, `HKMetadataKeySyncVersion: 1`.
  7. **Ошибки наружу:** пустой `catch {}` заменяется на сохранение и отображение ошибки.
  8. **Удаление по 3 UUID:** на `WorkoutSession` сохраняются `healthKitWorkoutUUID`, `healthKitEnergySampleUUID`, `healthKitDistanceSampleUUID`. При удалении в `WorkoutHistoryView`/`WorkoutDetailView` удаляются все 3 объекта из HK, пересчитывается `stepper_activity_yyyy-MM-dd` и вызывается `dismiss()`.

---

## 3. Доказательство 0 двойного счёта (шаги, калории, тренировки)

| Метрика | Источник истины | Механизм защиты от двойного счёта | Результат |
|---|---|---|---|
| **Шаги (`.stepCount`)** | Apple HealthKit | `Stepper`, `FoodTracker` и `WorkoutTracker` являются **READ-ONLY** потребителями `.stepCount`. `Stepper` никогда не пишет `.stepCount`. | **0** двойных шагов |
| **Фоновые калории** | Apple HealthKit | `Stepper` **никогда** не пишет фоновые/шаговые `.activeEnergyBurned`. Запись идёт только внутри явной GPS-сессии (`>= 60s`). | **0** фантомных ккал |
| **GPS-тренировки → `FoodTracker`** | Apple HealthKit + формула `max(...)` | `Stepper` **не пишет** `workout_calories_*`. Его `HKWorkout` (`com.borisdev.Stepper`) попадает в `otherExternalCalories`. `FoodTracker` считает `externalWorkouts = max(wtAppGroup, hkWT) + otherExternal`, затем `activeBurn = max(hkTotalActiveCals, local + externalWorkouts)`. | **0** двойных ккал |
| **GPS + Apple Watch / `WorkoutTracker`** | Внешний `HKWorkout` | Overlap-дедупликация `>= 70%` блокирует вторую запись `HKWorkout`; `HKMetadataKeySyncIdentifier` гарантирует идемпотентность повторов. | **0** дубликатов тренировок |
| **Удаление тренировки** | SwiftData + 3 UUID | Удаление `WorkoutSession` удаляет `HKWorkout`, `energySample`, `distanceSample` и пересчитывает `stepper_activity_yyyy-MM-dd`. | **0** «призрачных» ккал |

---

## 4. Изоляция общего Firebase (`serzhanovich-ecosystem-ce700`)

- **Запрещено:** деплоить текущий `docs/firestore.rules` целиком — он содержит `match /{document=**} { allow read, write: if false; }` и отключит `FoodTracker`, `WorkoutTracker`, `FitRPG` и `Yoga1`.
- **Безопасное вливание:** добавить блок `match /workouts/{sessionId}` внутрь **master-файла** `firestore.rules` общего проекта (не трогая соседние правила) с проверкой схемы, типов и границ:
  ```javascript
  match /users/{userId}/workouts/{sessionId} {
    allow read, delete: if request.auth != null && request.auth.uid == userId;
    allow create: if request.auth != null
                  && request.auth.uid == userId
                  && request.resource.data.keys().hasAll(['id', 'startedAt', 'distanceMeters', 'elapsedSeconds'])
                  && request.resource.data.distanceMeters is number
                  && request.resource.data.distanceMeters >= 0
                  && request.resource.data.elapsedSeconds is number
                  && request.resource.data.elapsedSeconds >= 0;
    allow update: if request.auth != null
                  && request.auth.uid == userId
                  && request.resource.data.id == resource.data.id
                  && request.resource.data.startedAt == resource.data.startedAt;
  }
  ```
- **Удаление аккаунта:** `AccountManager` должен явно предупреждать, что Firebase Auth UID общий для экосистемы, либо (для мягкого отключения только `Stepper`) удалять только `users/{uid}/workouts/*` и локальные `stepper_*`-данные, не стирая корневой документ `users/{uid}` с подколлекциями других приложений.

---

## 5. Матрица изменений: 0 правок в соседях vs опциональные улучшения

| Направление | Работает сразу при `0` правках в `FoodTracker` / `WorkoutTracker`? | Опциональные правки (требуют отдельного аппрува) |
|---|---|---|
| GPS-тренировки и активные ккал `Stepper` → расход дня в `FoodTracker` | **Да** (через HK `otherExternalCalories`, `0` двойного счёта) | `FoodTracker` (`HealthKitManager.swift:453-508`, `ReusableComponents.swift:364-376`): подписать источник `"Stepper"` вместо `"Apple Watch Workouts"` |
| Шаги во всех 3 приложениях | **Да** (общий HK read-only) | — |
| Вес тела (`bodyMass`) из `FoodTracker`/`WorkoutTracker` → MET в `Stepper` | **Да** (через HK read) | — |
| Калории зала (`workout_calories_*`), вода (`water_liters_*`), серия (`widget_data`) → read-only в `Stepper` | **Да** (через `group.com.borisdev.WorkoutTracker`) | — |
| Fallback `Stepper → FoodTracker` без HealthKit | Нет (опционально) | `FoodTracker` (`WorkoutSyncManager.swift`): читать `stepper_activity_*` с дедупликацией по `stepperWorkoutIDs` |
| Кросс-промо и deep-links `stepper://` | Нет (односторонне из `Stepper`) | Добавить `"stepper"` в `LSApplicationQueriesSchemes` (`FoodTracker/Info.plist:36-39`, `WorkoutTracker/Info.plist:114-117`) и плитку в `SisterAppsCatalog.swift:18-46` после выдачи App Store ID |
| Облачный бэкап `Stepper` в Firestore | Нет (после SPM + правил) | Влить `match /users/{userId}/workouts/{sessionId}` в master `firestore.rules` проекта `serzhanovich-ecosystem-ce700` |
