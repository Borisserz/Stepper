# Stepper — Спецификация синхронизации `Stepper ↔ FoodTracker ↔ WorkoutTracker`

> Актуализировано по состоянию живых репозиториев `Stepper` (post-Wave H / Wave I), `FoodTracker` (`develop` @ `2e1d9de` + Wave I fixes) и `WorkoutTracker-repo` (`develop` @ `fdb9bf9` + Wave I fixes).  
> **Инвариант безопасности:** `Stepper` владеет исключительно префиксом `stepper_*` в общем контейнере `group.com.borisdev.WorkoutTracker`, подколлекциями `users/{uid}/stepper_workouts` и `users/{uid}/stepper_ai_usage` в Firestore, codebase `stepper` в Cloud Functions и ключами `stepper_*` в Remote Config.

---

## 1. Контракт экосистемы (`FoodTracker`, `WorkoutTracker`, `Stepper`)

### 1.1 Идентичность, App Groups и URL-схемы

| Приложение / Target | Bundle ID | Team ID | App Groups | HealthKit | URL Scheme / `LSApplicationQueriesSchemes` | Firebase |
|---|---|---|---|---|---|---|
| **Stepper** | `com.borisdev.Stepper` | `LSCCP92LMG` | `group.com.borisdev.FootStepper`, `group.com.borisdev.WorkoutTracker` | Yes + BG delivery | `stepper://` / `foodtracker`, `workouttracker` | `serzhanovich-ecosystem-ce700` |
| **StepperWidgetsExtension** | `com.borisdev.Stepper.Widgets` | `LSCCP92LMG` | `group.com.borisdev.FootStepper`, `group.com.borisdev.WorkoutTracker` | No | — | — |
| **StepperTests** | `com.borisdev.StepperTests` | `LSCCP92LMG` | *(host)* | — | — | — |
| **StepperWatch** *(source kit, ещё не в `project.pbxproj`)* | *(unwired)* | *(unwired)* | `group.com.borisdev.FootStepper` | Yes (no BG) | — | — |
| **FoodTracker** | `com.borisdev.FoodTracker2026` | `LSCCP92LMG` | `group.com.borisdev.FoodTracker2026`, `group.com.borisdev.WorkoutTracker` | Yes | `foodtracker://` / `workouttracker`, `stepper` | `serzhanovich-ecosystem-ce700` |
| **FoodTrackerWidgetExtension** | `com.borisdev.FoodTracker2026.FoodTrackerWidgetExtension` | `LSCCP92LMG` | `group.com.borisdev.FoodTracker2026`, `group.com.borisdev.WorkoutTracker` | No | — | — |
| **WorkoutTracker** | `com.borisdev.WorkoutTracker` | `LSCCP92LMG` | `group.com.borisdev.WorkoutTracker` | Yes | `workouttracker://` / `foodtracker`, `stepper` | `serzhanovich-ecosystem-ce700` |
| **StatsWidget** | `com.borisdev.WorkoutTracker.statswidget2026` | `LSCCP92LMG` | `group.com.borisdev.WorkoutTracker` | No | — | — |
| **WorkoutTimerWidget** | `com.borisdev.WorkoutTracker.WorkoutTimerWidget` | `LSCCP92LMG` | *(inherited)* | No | — | — |
| **WorkoutTrackerWatch** | `com.borisdev.WorkoutTracker.watchapp2026` | `LSCCP92LMG` | `group.com.borisdev.WorkoutTracker` | Yes + BG delivery | — | — |

Team ID (`LSCCP92LMG`) и App Group identifiers консистентны во всех подключённых таргетах.

### 1.2 Общая шина `group.com.borisdev.WorkoutTracker`

Синхронизация выполняется через **Darwin notifications + pull-on-foreground + `WidgetCenter.shared.reloadTimelines()`**:

| Darwin notification (`CFNotificationCenterGetDarwinNotifyCenter`) | Публикует | Наблюдают | Назначение |
|---|---|---|---|
| `com.borisdev.ecosystem.stepper.updated` | **Stepper** (сразу после записи `stepper_activity_yyyy-MM-dd` и при очистке) | `FoodTracker`, `WorkoutTracker` | Мгновенно обновить шаги, `stepGoal`, активные ккал и тренировки Stepper |
| `com.borisdev.ecosystem.workout.updated` | **WorkoutTracker** | `Stepper`, `FoodTracker` | Мгновенно обновить `workout_calories_*`, `water_liters_*`, `widget_data` |
| `com.borisdev.ecosystem.food.updated` | **FoodTracker** | `Stepper`, `WorkoutTracker` | Мгновенно обновить общие данные питания/воды (`water_liters_*`) |

**Триггеры публикации `stepper_activity_yyyy-MM-dd` в Stepper:**
1. Обновления шагов HealthKit (`refreshAll`, `HKObserverQuery`) с защитой `max(healthKitSteps, pedometerLiveSteps)` (кроме сброса в полночь).
2. Живые обновления `CMPedometer` с умным throttling (`>= 2s` **или** `|Δsteps| >= 5`).
3. Изменение `dailyStepGoal` (Settings / Profile / Onboarding).
4. Сохранение или удаление GPS-тренировки Stepper (`WorkoutRecorder` / `WorkoutHistoryView`).
5. Переходы `scenePhase`: `.active` (полный refresh), `.inactive` и `.background` (немедленный flush перед переключением на `FoodTracker` / `WorkoutTracker`).

**Контракт deep links для перехода в Stepper:**
- `stepper://today` (и fallback `stepper://`) → открывает вкладку Today и запускает мгновенное обновление HealthKit + экосистемы.
- `stepper://steps` → открывает вкладку Today, прокручивает к hero-карточке с кольцом шагов, запускает мгновенное обновление и показывает лёгкую подсветку кольца (с учётом `accessibilityReduceMotion`) и лёгкий haptic.

**Единый формат ключа даты во всех 3 приложениях:** `Calendar(identifier: .gregorian)`, `Locale(identifier: "en_US_POSIX")`, `TimeZone.current`, `"yyyy-MM-dd"`.  
*(Wave I: в `WorkoutTracker-repo/WorkoutTracker/DataLayer/Repositories/WorkoutStore.swift` `sharedCalorieDateKey` теперь явно выставляет `formatter.timeZone = .current`.)*

| Ключ / файл | Тип | Владелец (Writer) | Читатели | Правило для `Stepper` |
|---|---|---|---|---|
| `workout_calories_yyyy-MM-dd` | `Int` (ккал) | **ТОЛЬКО `WorkoutTracker`** | `FoodTracker`, `Stepper` | **READ-ONLY** (никогда не писать!) |
| `water_liters_yyyy-MM-dd` | `Double` (л; `nil` = unset, `0.0` = явный сброс) | `WorkoutTracker` ↔ `FoodTracker` | WT, FT, FTWidget, `Stepper` | **READ-ONLY** |
| `widget_data` | `Data` (JSON `WidgetData`) | `WorkoutTracker` | WT `StatsWidget`, `Stepper` | **READ-ONLY** (defensive decode) |
| `stepper_activity_yyyy-MM-dd` | `Data` (JSON `StepperDailyActivityPayload`, ротация 35 дней) | **ТОЛЬКО `Stepper`** | `FoodTracker`, `WorkoutTracker` | **WRITE (Stepper-only)** |
| `WorkoutDatabase.sqlite` | SwiftData | `WorkoutTracker` | `WorkoutTracker` | **НЕ ТРОГАТЬ** |
| `pendingWidgetAction`, `show_foodtracker_promo_enabled` | `String`, `Bool` | `WorkoutTracker` | `WorkoutTracker` | **НЕ ТРОГАТЬ** |

> Контейнер `group.com.borisdev.FootStepper` (`StepperDatabase.sqlite`, `stepper_widget_snapshot_v1`) приватен для `Stepper` и `StepperWidgetsExtension`.  
> Контейнер `group.com.borisdev.FoodTracker2026` приватен для `FoodTracker` и `FoodTrackerWidgetExtension`.

### 1.3 JSON-схема `stepper_activity_yyyy-MM-dd`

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
    let stepperWorkoutCalories: Int    // ТОЛЬКО тренировки Stepper за dateKey
    let stepperWorkoutCount: Int
    let stepperWorkoutDistanceMeters: Double
    let stepperWorkoutIDs: [String]    // Legacy HKWorkout UUIDs
    // Wave I additive reconciliation IDs (decoded with decodeIfPresent in FoodTracker):
    let stepperSessionIDs: [String]              // Канонические session.id.uuidString
    let stepperHealthKitWorkoutUUIDs: [String]   // Явные HKWorkout.uuid.uuidString
    let streakDays: Int
    let sourceBundleID: String         // "com.borisdev.Stepper"
}
```

### 1.4 HealthKit-контракт `Stepper ↔ FoodTracker ↔ WorkoutTracker`

- **FoodTracker (`2e1d9de` + Wave I):**
  - `HealthKitManager.fetchExternalWorkoutBreakdown(for:)` классифицирует внешние `HKWorkout` в 3 непересекающихся ведра:
    1. `workoutTrackerCalories` (`com.borisdev.WorkoutTracker*` / бренд `"AI Workout"`)
    2. `stepperCalories` + `stepperWorkoutIDs` (`com.borisdev.Stepper*` / бренд `"Stepper"`, извлекает suffix из `HKMetadataKeySyncIdentifier` `"com.borisdev.Stepper.workout.<session.id>"` с fallback на `workout.uuid.uuidString`)
    3. `otherExternalCalories` (Apple Watch и прочие внешние источники)
  - `WorkoutSyncManager.reconciledStepperCalories`:
    - при наличии полных канонических `stepperSessionIDs` (count == `stepperWorkoutCount`), непустых `healthKitStepperWorkoutIDs` и строгом отсутствии пересечений с `stepperSessionIDs`, `stepperHealthKitWorkoutUUIDs` и legacy `stepperWorkoutIDs` — суммирует `appGroup + hk` (чтобы смешанные local-only + HK тренировки не терялись);
    - во всех остальных случаях (пересечение ID или legacy payload без `stepperSessionIDs`) — использует `max(appGroup, hk)` (строго **0** двойного счёта).
  - **Wave I cache fix (`WorkoutSyncManager.swift`):** в `reconciledStepperCaloriesByDateKey` кешируются **только** положительные HK-калории (`healthKitStepperCalories`); при `isHealthKitEnabled == false` или `healthKitStepperCalories == 0` запись удаляется (удалённые в Stepper тренировки больше не «залипают»); скалярные `stepperCalories` и `todayStepperSteps` обновляются только при совпадении `date` с `referenceDate`.
  - **Wave I steps fallback:** `computeDailyBurn` принимает опциональный `stepperFallbackSteps: Int? = nil`, а `effectiveStepsCount(...)` возвращает шаги Stepper из App Group при отключённом HealthKit.
  - **Wave I UI copy (`ReusableComponents.swift`):** при `isHealthKitEnabled == false` и одновременном наличии `workoutTrackerAppGroupCalories > 0 && stepperCalories > 0` `syncStatusMessage` явно упоминает и Workout Tracker, и Stepper.
- **WorkoutTracker (`fdb9bf9` на `develop`, ожидает merge в `main` + Wave I):**
  - В `SisterAppsCatalog` добавлен Stepper (`stepper://`), в `WorkoutTracker/Info.plist` добавлена схема `"stepper"` в `LSApplicationQueriesSchemes`.
  - В `WorkoutStore.swift` `sharedCalorieDateKey` явно задаёт `formatter.timeZone = .current`.

---

## 2. Архитектура интеграции `Stepper` (Live post-Wave H / Wave I)

```mermaid
flowchart LR
    subgraph Stepper["Stepper + StepperWidgetsExtension"]
        WR["WorkoutRecorder\n(>=60s, >=70% overlap guard,\nper-type auth, 3 UUIDs)"]
        HKM["HealthKitManager\n(1 HKHealthStore)"]
        ESM["EcosystemSyncManager"]
        W["StepperWidgetsExtension\n(Home / Lock / Control / Live Activity)"]
    end

    subgraph Bus["Shared Bus"]
        HK["Apple HealthKit\n(brand='Stepper', SyncID)"]
        AG_WT["group.com.borisdev.WorkoutTracker\nstepper_activity_yyyy-MM-dd"]
        AG_FS["group.com.borisdev.FootStepper\nstepper_widget_snapshot_v1"]
    end

    subgraph Siblings["Sibling Apps (5A Integrated)"]
        FT["FoodTracker (2e1d9de + Wave I)\n(stepperCalories + cache clear +\nID-safe reconcile + steps fallback)"]
        WT["WorkoutTracker (fdb9bf9 + Wave I)\n(SisterAppsCatalog + stepper:// +\nexplicit timeZone.current)"]
    end

    WR --> HKM --> HK
    HKM --> ESM
    WR --> ESM
    ESM -->|write ONLY stepper_*| AG_WT
    ESM -->|write snapshot| AG_FS
    AG_FS --> W
    AG_WT -->|READ-ONLY| ESM
    HK --> FT
    AG_WT -->|READ-ONLY stepper_*| FT
    HK --> WT
```

### 2.1 Жизненный цикл тренировки, overlap-guard и удаление по 3 UUID

- `WorkoutRecorder`:
  1. Общий `HKHealthStore` из `HealthKitManager`.
  2. Расчёт MET-калорий по `.bodyMass` из HealthKit (fallback `75` кг).
  3. **Guard `>= 60s`:** короткие сессии `< 60` сек не экспортируются в HealthKit.
  4. **Overlap-guard `>= 70%`:** перед экспортом проверяются внешние `HKWorkout`, перекрывающие `>= 70%` интервала `[startedAt, endedAt]`. При совпадении (например, параллельная запись с Apple Watch или `WorkoutTracker`) экспорт в HK пропускается (`healthKitSyncSkippedReason = "overlapping_external_workout"`).
  5. **Per-type auth & metadata:** `HKMetadataKeyWorkoutBrandName: "Stepper"`, `HKMetadataKeySyncIdentifier: "com.borisdev.Stepper.workout.\(session.id.uuidString)"`, `HKMetadataKeySyncVersion: 1`.
  6. **Удаление по 3 UUID:** удаляются `healthKitWorkoutUUID`, `healthKitEnergySampleUUID`, `healthKitDistanceSampleUUID` (+ прикреплённый `HKWorkoutRoute`), пересчитывается `stepper_activity_yyyy-MM-dd`, удаляется `users/{uid}/stepper_workouts/{sessionID}` в Firestore.
- **Очистка при выходе / удалении аккаунта (`clearStepperEcosystemState()`):** удаляет **только** ключи `stepper_*` в обоих App Groups; `workout_calories_*`, `water_liters_*`, `widget_data` никогда не затрагиваются.

---

## 3. Доказательство 0 двойного счёта

| Метрика | Источник истины | Механизм защиты | Результат |
|---|---|---|---|
| **Шаги (`.stepCount`)** | Apple HealthKit | Все 3 приложения — READ-ONLY потребители `.stepCount`; App Group fallback активен только когда HealthKit отключён. | **0** двойных шагов |
| **Фоновые калории** | Apple HealthKit | `Stepper` никогда не пишет фоновые/шаговые `.activeEnergyBurned`. | **0** фантомных ккал |
| **GPS-тренировки → `FoodTracker`** | HealthKit + App Group | `Stepper` не пишет `workout_calories_*`. В `FoodTracker` работает раздельная классификация `stepperCalories` + `reconciledStepperCalories` (`max(...)` при пересечении/legacy IDs). | **0** двойных ккал |
| **Одновременная тренировка Watch/WT + Stepper** | Внешний `HKWorkout` | Overlap-guard `>= 70%` блокирует дубликат при записи в HK. *(Важно: учитывать при проверке `hasExternalWorkoutOverlap` prefix `com.borisdev.Stepper.` для будущего `StepperWatch`.)* | **0** дубликатов тренировок |
| **Удаление тренировки** | SwiftData + 3 UUID + Wave I cache fix | Удаляются 3 HK UUID, пересчитывается `stepper_activity_*`, удаляется Firestore doc, а `FoodTracker` сбрасывает per-day HK-кэш при `0` / HK off. | **0** «призрачных» ккал |

---

## 4. Общий Firebase (`serzhanovich-ecosystem-ce700`)

### 4.1 Firestore Security Rules (master: `Yoga1/firebase/firestore.rules`)

- `Stepper/firebase.json` намеренно содержит **только** `"functions"` (`codebase: "stepper"`) и **НЕ содержит `"firestore"`**.
- Единый источник master-правил — `/Users/borisserzhanovich/projects/Yoga1/firebase/firestore.rules` (исключения `subcollection != 'stepper_workouts' && subcollection != 'stepper_ai_usage'` в wildcard `users/{userId}/{subcollection}/{document=**}` + валидаторы `isValidStepperWorkout`).
- Коллекции Stepper:
  - `users/{userId}/stepper_workouts/{sessionId}` — owner-only CRUD, строгий `UUID`, `activityRaw in ["walk", "run", "hike", "ride"]`, `encodedPolyline <= 65536`, неизменяемые `id` и `createdAt`.
  - `users/{userId}/stepper_ai_usage/{dayKey}` — owner-only read (`^\d{4}-\d{2}-\d{2}$`), `allow write: if false;` (только Admin SDK Cloud Functions).
- **Удаление данных:** `stepperDeleteUserData` удаляет **только** `users/{uid}/stepper_workouts/*` и `users/{uid}/stepper_ai_usage/*` батчами по `450`, никогда не трогает корневой `users/{uid}` или коллекции соседних приложений.

### 4.2 Cloud Functions (`functions/index.js`, codebase: `stepper`)

- **`stepperAiProxy`** (v2 HTTPS, `us-central1`, `nodejs22`, `256MiB`, `60s`, `maxInstances: 10`, secret `OPENROUTER_API_KEY`):
  - Проверка `X-Firebase-AppCheck` (`ALLOWED_APP_CHECK_APP_IDS`) и `Authorization: Bearer <ID token>` (`checkRevoked: true`).
  - **Wave I hardening:** лимит raw request body **`<= 32 KB`** (`MAX_RAW_BODY_BYTES = 32 * 1024`) и отклонение неизвестных top-level ключей с HTTP `400` (`ALLOWED_TOP_LEVEL_KEYS = {messages, contextSummary, locale}`).
  - **Wave I OpenRouter hardening:** удалена мёртвая модель `meta-llama/llama-3.3-70b-instruct:free`; цепочка: `google/gemma-4-31b-it:free`, `google/gemma-4-26b-a4b-it:free`, затем budget fallback `deepseek/deepseek-chat`, `google/gemini-2.5-flash-lite`.
  - **Privacy invariant:** `provider: { data_collection: "deny" }` включён **ВСЕГДА** на каждом запросе и никогда не снимается на retry.
- **`stepperDeleteUserData`** (v2 callable, `us-central1`, `enforceAppCheck: true`):
  - **Wave I hardening:** добавлена проверка `ALLOWED_APP_CHECK_APP_IDS` (`verifyCallableAppCheckAppId`) с паритетом относительно `stepperAiProxy`.
- Тесты: `cd functions && npm ci && node --test test_proxy.js` → **14/14 PASS**.

### 4.3 Remote Config (namespaced `stepper_*`)

- **Запрещено** использовать общий ключ `ai_proxy_url` — в проекте `serzhanovich-ecosystem-ce700` он уже занят `WorkoutTracker` (`vertexproxy-...`).
- Аддитивные ключи для Stepper:
  - `stepper_ai_coach_enabled` (`true`)
  - `stepper_ai_daily_limit` (`20`)
  - `stepper_ai_proxy_url` (`https://us-central1-serzhanovich-ecosystem-ce700.cloudfunctions.net/stepperAiProxy`)
- Server-side kill-switch и переопределение моделей/лимита дополнительно управляются через Firestore `config/stepper_ai_settings` (кеш `60s`).
