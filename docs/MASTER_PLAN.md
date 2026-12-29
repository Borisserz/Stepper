# Stepper — Мастер-план доработки до продуктового максимума (App Store Featured Level)

## Approved Decision Log (2026-12-29)

Зафиксированные Борисом решения, определяющие реализацию всех волн:

- **1A — Бэкенд AI-коуча:** Изолированная Firebase Cloud Function codebase `"stepper"` (`stepperAiProxy` + `stepperDeleteUserData`) в `serzhanovich-ecosystem-ce700` поверх существующего `OPENROUTER_API_KEY` (`:free` primary + бюджетный `deepseek/deepseek-chat` fallback, SSE-стриминг, App Check + Firebase Auth + строгая серверная квота `20` сообщ./день UTC, `firebase.json` строго без ключа `"firestore"`).
- **2A — Поддержка iPad:** Universal (`TARGETED_DEVICE_FAMILY = "1,2"`) с адаптивными iPad-лейаутами.
- **3A — Провайдеры входа и бренд:** Только **Sign in with Apple + Guest** (без Google Sign-In), единый публичный бренд **`Stepper`** (`CFBundleDisplayName = Stepper`, без `footstepeR`/`footstepeRR` в UI и legal-документах).
- **4 = Full Free — Монетизация и поддержка:** Приложение **100% Free** (StoreKit 2, подписки, paywall, `SubscriptionManager`, `PremiumPaywallScreen`, `Stepper.storekit` и `docs/storekit-setup.md` полностью удалены; все функции открыты всем пользователям; fair-use лимит AI-коуча `20` сообщ./день). Официальный email поддержки: **`barys.serzhanovich@gmail.com`**.
- **5A — Интеграция с соседними приложениями:** Точечные патчи в `FoodTracker` (отдельная строка `"Stepper"` в `BurnedDetailsCard`, чтение `stepper_activity_*` с нулевым двойным счётом, `stepper://` в `LSApplicationQueriesSchemes`) и `WorkoutTracker` (карточка `Stepper` в `SisterAppsCatalog` + `stepper://`).

---

## Goal Description

Довести iOS-приложение **Stepper** (`/Users/borisserzhanovich/projects/Stepper`, текущая база: `feature/ecosystem-sync-and-docs` поверх коммита коллеги `193e83d`) от стадии **Alpha / Pre-Beta (~48%)** до флагманского продукта уровня App Store Featured, глубоко интегрированного в экосистему `Stepper ↔ FoodTracker ↔ WorkoutTracker` (`serzhanovich-ecosystem-ce700`, общая App Group `group.com.borisdev.WorkoutTracker`).

План закрывает 100% найденных на аудите `P0 / P1 / P2` проблем и выводит продукт на максимум по 6 направлениям:
1. **Ядро и сенсоры:** чистый DI без синглтонов, `@Observable`, реальный фоновый GPS с фильтрацией телепортов и crash-recovery, `CMPedometer` live-стрим, `CLHeading` компас, версионированный SwiftData V2, `Swift 6` strict concurrency.
2. **Визуальный крафт и 3D:** единая дизайн-система **Daylight / OLED Kinetic Coral** на всех экранах (минус ~3 789 LOC мёртвого и фейкового неон-кода), фикс краша SceneKit (`MainActor.assumeIsolated`), сжатие `Resources3D/` с `11.26 MiB` до `~2.65 MiB`, 100% EN+RU локализация, Dynamic Type, a11y, `de-slop = 0`.
3. **Бэкенд, AI-коуч и безопасность:** безопасное подключение к общему `serzhanovich-ecosystem-ce700` (App Attest, Crashlytics, Remote Config, изолированные `stepper_workouts` + Encoded Polyline без риска задеть `FoodTracker`/`WorkoutTracker`/`FitRPG`/`Yoga1`), защищённый AI-коуч без неконтролируемого биллинга (OWASP LLM10) и в строгом соответствии с Guideline 5.1.3(i), Keychain, честное удаление аккаунта с Apple `/auth/revoke`.
4. **Монетизация и App Review:** исправленная тарифная сетка StoreKit 2, честное разделение Free vs Pro, кликабельные юридические ссылки, обновлённые страницы `borisserz.github.io/Stepper/`.
5. **Системные расширения Apple и экосистема:** WidgetKit (Home + Lock Screen + Control Center), ActivityKit (Live Activities + Dynamic Island с Pause/Resume), Siri/App Intents, умные локальные уведомления, `ConnectedEcosystemCard` и deep-link переходы между `Stepper`, `FoodTracker` и `WorkoutTracker`.
6. **Тесты, CI/CD, watchOS и ASO-релиз:** таргет `StepperTests` (8 Swift Testing сьютов), строгий CI/SwiftLint, компаньон `StepperWatch` (`HKWorkoutSession` + Watch-priority дедупликация), полный ASO-пакет EN+RU и пайплайн скриншотов.

```mermaid
flowchart LR
    W0["Wave 0\nGit Commit Baseline"] --> W1["Wave 1\nCore DI, GPS,\nSwiftData V2"]
    W1 --> W2["Wave 2\nUI/3D Unification,\nL10n, De-Slop"]
    W1 --> W3["Wave 3\nFirebase, AI Coach,\nAuth, StoreKit 2"]
    W2 --> W4["Wave 4\nWidgets, Live Activities,\nIntents, Ecosystem UX"]
    W3 --> W4
    W4 --> W5["Wave 5\nSwift 6 Strict,\nStepperTests, CI"]
    W5 --> W6["Wave 6\nStepperWatch,\nASO & App Store"]
```

---

## User Review Required

> [!CAUTION]
> **Изоляция общей Firebase-экосистемы (`serzhanovich-ecosystem-ce700`):**
> - Файл `Stepper/firebase.json` **НЕ должен** содержать секцию `"firestore"` (как в `FoodTracker/firebase.json`), чтобы команда деплоя из Stepper физически не могла перезаписать продовые правила `FoodTracker`, `WorkoutTracker`, `FitRPG` и `Yoga1`.
> - Коллекция Stepper выносится в изолированный неймспейс `users/{userId}/stepper_workouts/{sessionId}` (вместо общего `workouts`), а аддитивный блок правил вливается **только** в мастер-файл `firestore.rules` после твоего явного подтверждения окна деплоя.

> [!WARNING]
> **Соседние приложения (`FoodTracker` и `WorkoutTracker`):**
> - Все базовые сценарии синхронизации шагов, калорий и тренировок работают при **0 изменениях** в `FoodTracker` и `WorkoutTracker`.
> - Опциональные точечные патчи (чтобы `FoodTracker` подписывал тренировки как `"Stepper"` вместо `"Apple Watch Workouts"`, и карточка Stepper в `WorkoutTracker/SisterAppsCatalog.swift`) вынесены отдельно и **не будут применяться без твоего явного «да»**.

> [!IMPORTANT]
> **Удаление ~3 789 LOC устаревшего и фейкового кода:**
> - Из проекта будут полностью удалены 7 мёртвых legacy-файлов (`stepbystepmain.swift`, `SettingsView.swift`, `Views&Map.swift`, `AICoreViews.swift`, `LiveTrackingViews.swift`, `WeatherCyberSheet.swift`, `LeagueViews.swift`) и 5 файлов с неоновыми моками (`HubViews.swift`, `Components.swift`, `CyberShared.swift`, `Models & Data.swift`, `App & Theme.swift`) после безопасного переноса `SpeechManager`, `ActivityType`, `Haptics` и контролов настроек.
> - Все фейковые элементы (`Int.random` клубы/квесты, фейковый 4-секундный радар, хардкод походки `74 см / 98.2%`, макет `WidgetsPreviewSheet`, фиктивный Google Sign-In) заменяются реальными функциями.

---

## Open Questions *(Resolved — see Approved Decision Log above: `1A, 2A, 3A, 4=Full Free, 5A`)*

Историческая фиксация 5 развилок, по которым приняты решения **`1A, 2A, 3A, 4 = Full Free, 5A`**:

1. **Бэкенд AI-коуча:**
   - **1A (Рекомендую):** Изолированная Cloud Function `"stepper"` (`stepperAiProxy`) в `serzhanovich-ecosystem-ce700` поверх уже существующего `OPENROUTER_API_KEY` (SSE-стриминг, серверные квоты Free 5 / Pro 50 сообщ./день, Remote Config kill-switch, ~\$0.0001/запрос, нулевой риск счёта Vertex AI).
   - **1B:** Прямой `FirebaseAI` (`gemini-2.5-flash-lite`) без деплоя функции (быстрее старт, но квоты только клиентские).
2. **Поддержка iPad в v1.0:**
   - **2A (Продуктовый максимум сразу):** Оставить Universal (`1,2`), реализовать адаптивный iPad-интерфейс (`.tabViewStyle(.sidebarAdaptable)`, 2-колоночные `Today`/`Progress`/`Walk` и `13"` скриншоты).
   - **2B (Быстрый чистый v1.0):** `TARGETED_DEVICE_FAMILY = "1"` (iPhone-only) для v1.0, iPad-лейауты в v1.1.
3. **Провайдеры входа и бренд:**
   - **3A (Рекомендую):** Только **Sign in with Apple + Guest**, единый бренд **`Stepper`** (`CFBundleDisplayName = Stepper`, `Stepper Pro`, ренейм `footstepeRRApp` → `StepperApp`, внутренний App Group `group.com.borisdev.FootStepper` сохраняем).
   - **3B:** Добавить реальный `GoogleSignIn-iOS` SDK (паритет с `FoodTracker`) + бренд `Stepper`.
4. **Монетизация (Lifetime) и e-mail поддержки:**
   - **4A (Рекомендую):** Тарифы `Monthly \$4.99` / `Yearly \$29.99` (7d trial, ~50% экономии) / `Lifetime \$59.99` (с fair-use 50 AI сообщ./день); уточни email для `borisserz.github.io/Stepper/` (например, `steppersupport@gmail.com` или единый developer support email).
   - **4B:** Только подписки (`Monthly \$4.99` + `Yearly \$29.99`) без Lifetime.
5. **Опциональные мини-патчи соседних приложений (`FoodTracker` / `WorkoutTracker`):**
   - **5A (Рекомендую):** Включить мини-патч `FoodTracker` (лейбл `"Stepper"` в `BurnedDetailsCard` + `stepper://` в `LSApplicationQueriesSchemes`) и `WorkoutTracker` (`SisterAppsCatalog`) в Wave 4 / после получения App Store ID.
   - **5B:** Не трогать `FoodTracker` и `WorkoutTracker` вообще (100% через HealthKit `otherExternalCalories`).

---

## Proposed Changes

### Архитектура целевого состояния

```mermaid
flowchart TB
    subgraph Extensions["Apple Platform Extensions"]
        W["StepperWidgetsExtension\nHome / Lock / Control Center"]
        LA["ActivityKit\nLive Activity + Dynamic Island"]
        SI["AppIntents / Siri"]
        WA["StepperWatch + Complications\n(Wave 6)"]
    end

    subgraph App["Stepper iOS App (Swift 6 Strict)"]
        DI["AppDependencies (Zero Singletons)\n@Observable Root Container"]
        UI["Unified Daylight/OLED Kinetic Coral UI\nOnboarding • Paywall • 4 Tabs • Coach • Recorder"]
        R3D["Stepper3DAssetCache + SceneKit\nOSAllocatedUnfairLock • 30/60fps • ~2.65 MiB"]
        CORE["Sensors & Engine\nLocationManager • PedometerService • WorkoutRecorder"]
        DATA["SwiftData V2 (Application Support)\nVersionedSchema • #Index • PolylineCodec"]
        SYNC["EcosystemSyncManager\nFootStepper + WorkoutTracker App Groups"]
        HK["HealthKitManager (Single HKHealthStore)\nAsync Descriptors • >=60s • >=70% Overlap Dedup"]
        AUTH["AccountManager + Keychain\nSIWA + Apple /auth/revoke"]
        STORE["SubscriptionManager (StoreKit 2)\nEntitlementFeature Gating"]
    end

    subgraph Cloud["Shared Ecosystem: serzhanovich-ecosystem-ce700"]
        FS["Firestore: users/{uid}/stepper_workouts/*\nEncoded Polyline <= 64KB"]
        CF["Cloud Function (codebase: stepper)\nstepperAiProxy (OpenRouter + AppAttest + Quotas)"]
        RC["Remote Config + Crashlytics + App Attest"]
    end

    subgraph Siblings["Sibling Apps (Shared App Group + HealthKit)"]
        FT["FoodTracker\nreads HK otherExternal + stepper_activity_*"]
        WT["WorkoutTracker\nwrites workout_calories_* / water_liters_* / widget_data"]
    end

    UI --> DI
    UI --> R3D
    DI --> CORE & DATA & SYNC & HK & AUTH & STORE
    CORE --> HK & DATA & LA
    SYNC <--> W
    SYNC <--> Siblings
    HK <--> Siblings
    WA <--> HK
    AUTH & DATA --> FS
    DI --> CF & RC
    SI --> DI
```

---

### Wave 0 — Фиксация текущей базы (Git Hygiene)

Перед рефакторингом фиксируем проверенную базу интеграции экосистемы и 5 документов (`feature/ecosystem-sync-and-docs`) локальным коммитом, оставляя `develop` чистым до финального слияния (push в GitHub — только по отдельному запросу).

---

### Wave 1 — Ядро, DI, SwiftData V2, GPS и сенсоры

Убираем все синглтоны (`.shared`), объединяем состояние на `@Observable`, чиним жизненный цикл онбординга, делаем промышленный фоновый GPS с защитой от телепортов и падений, подключаем `CMPedometer` и `CLHeading`.

#### [NEW] `Stepper/Core/ServiceProtocols.swift`
Протоколы `HealthStoreProviding` (единственный `HKHealthStore`), `PedometerProviding`, `EcosystemSyncing`, `WorkoutCloudSyncing` (работает только со `Sendable` `WorkoutSessionDTO`), `AICoachServing` для полной тестируемости.

#### [NEW] `Stepper/Core/AppDependencies.swift`
`@MainActor @Observable final class AppDependencies` с `AppDependencies.live()` и `AppDependencies.mock(...)`. Владеет `ModelContainer`, `storageStatus` (`.persistent` | `.inMemoryFallback(reason:)` — без тихой потери данных), `SettingsStore`, `UserProfileStore`, `EcosystemSyncManager`, `FirestoreSyncService`, `AICoachService`, `HealthKitManager`, `LocationManager`, `PedometerService`, `WorkoutRecorder`, `SubscriptionManager`, `AccountManager`, `AppRouter`.

#### [NEW] `Stepper/Core/AppRouter.swift` & `Stepper/Core/UserProfileStore.swift`
- `AppRouter`: персистентное состояние онбординга (`hasCompletedOnboarding`), возвращающийся пользователь сразу попадает в `MainTabsView` (фикс бага `footstepeRRApp.swift:83`).
- `UserProfileStore`: сохраняет и отдаёт `age`, `heightCm`, `weightKg`, `activityLevel`, `dailyStepGoal` (фикс `OnboardingMetricsView`, который сейчас выбрасывал введённые метрики).

#### [NEW] `Stepper/Core/PolylineCodec.swift` & `Stepper/Models/StepperSchema.swift`
- `GooglePolylineCodec` (encode/decode координат, точность `1e-5`): сокращает размер маршрута 20k точек с >2 MB до ~65 KB.
- `StepperSchemaV1` → `StepperSchemaV2` (`VersionedSchema` + `StepperMigrationPlan`), `#Index<WorkoutSession>([\.startedAt])`, добавляет поля `updatedAt`, `elevationGainMeters`, `encodedPolyline`, `segmentBreaksJSON` (индексы разрывов пауз, чтобы на карте не рисовались прямые линии через паузы), `isInProgress` (для crash-recovery). Удаляет 4 пустых `@Model` (`GoalItem`, `AchievementItem` и др.).

#### [NEW] `Stepper/Services/LocationManager.swift`, `GPSLocationFilter.swift`, `PedometerService.swift`
- Единый `@MainActor @Observable LocationManager` (заменяет 3 дублирующихся `@StateObject` в `TodayDashboardView`, `WalkGPSTabView`, `RecordWorkoutView`):
  - Режимы: `.idle` (GPS выключен, 0% батареи), `.mapPreview` (`kCLLocationAccuracyNearestTenMeters` только пока открыт Tab 2), `.recording` (`kCLLocationAccuracyBest`, `allowsBackgroundLocationUpdates = true`, `pausesLocationUpdatesAutomatically = false`).
  - Реальные обновления компаса `CLHeading` → `headingDegrees` (убираем захардкоженные `62°`).
- `GPSLocationFilter`: пакетная обработка всего массива `locations`, отброс точек до добавления по `horizontalAccuracy > 30m`, возрасту `> 10s` и телепорту (скорость > 15 m/s для walk/run/hike или > 30 m/s для ride).
- `PedometerService` (`CMPedometer`): живой стрим шагов/каденса/этажей в foreground (`max(hkSteps, pedometer.liveTodaySteps)`) — реально оправдывает `NSMotionUsageDescription`.

#### [NEW] `Stepper/Redesign/WorkoutRecoverySheet.swift`
Модальное окно восстановления/отмены незавершённой GPS-тренировки при перезапуске после крэша (чекпоинт в SwiftData каждые 20 сек или 25 точек).

#### [MODIFY] `Stepper/WorkoutModels.swift`, `WorkoutRecorder.swift`, `HealthKitManager.swift`, `EcosystemSyncManager.swift`, `StepperApp.swift` (ex `footstepeRRApp.swift`)
- `WorkoutModels.swift`: `sortedLocations` (сортировка по `\.timestamp`), `routeSegments: [[CLLocationCoordinate2D]]`, `WorkoutSessionDTO: Sendable`.
- `WorkoutRecorder.swift`: batch GPS ingest, сегменты пауз, чекпоинты в SwiftData, передача `initialActivity: ActivityType` из `WalkGPSTabView`, расчёт набора высоты (`elevationGainMeters`).
- `HealthKitManager.swift`: подписка на `NSCalendarDayChanged` (автообновление в полночь), реальный запрос суммарной дистанции за всё время (`lifetimeDistanceMeters` для Expeditions вместо окна 35 дней), фикс ложного баннера `allMetricsUnavailable`.
- `EcosystemSyncManager.swift`: убрать `static let shared` (инжектируемый `init` с настраиваемыми `UserDefaults` для unit-тестов), заменить `reloadAllTimelines()` на таргетный `reloadTimelines(ofKind: "StepsRingWidget")`.

#### [DELETE] `Stepper/Managers.swift`
Полностью заменяется на `Services/LocationManager.swift` (моковый `RouteManager` с рандомными маршрутами Минска удаляется).

---

### Wave 2 — Единая дизайн-система, 3D-движок, локализация и `de-slop`

Приводим весь продукт к одному языку **Daylight / OLED Kinetic Coral**, вырезаем мёртвый код и AI-слоп, чиним рендер-трэд краш и батарею 3D-сцен, сжимаем ассеты в 4 раза.

#### [NEW] `Stepper/DesignSystem/StepperTokens.swift`, `StepperHaptics.swift`, `Stepper/Assets.xcassets/Colors/Stepper*.colorset`
- 11 семантических colorset-ов с **4 режимами** (`Any`, `Dark`, `High Contrast`, `Dark High Contrast`, контраст ≥ 4.5:1): `StepperCanvas`, `StepperSurface`, `StepperSurfaceElevated`, `StepperTextPrimary`, `StepperTextSecondary`, `StepperBorder`, `StepperCoral`, `StepperEmerald`, `StepperWayfinderBlue`, `StepperAmber`, `StepperLavender` + заполненный `AccentColor.colorset`.
- В тёмном режиме — никаких чёрных теней (`StepperCardModifier`), только elevation-поверхности + `1pt` бордер; на iOS 26+ — `.glassEffect(.regular)` в `GlassEffectContainer` строго на плавающих контролах карты/трекера.
- `StepperHaptics`: единый хелпер, реально уважающий `SettingsStore.hapticsEnabled` + `.sensoryFeedback(_:trigger:)`.
- `AppIcon-Tinted.png`: убрать альфа-канал (или собрать слоистую `.icon` Xcode 26).

#### [NEW] `Stepper/Services/SpeechManager.swift`, `Stepper/Models/ActivityType.swift`, `Stepper/Services/Stepper3DAssetCache.swift`, `Stepper/Redesign/PersonalHubView.swift`
- `SpeechManager`: перенесён из `stepbystepmain.swift`, переписан на `@Observable` + потокобезопасный `AudioTapBridge` (без захвата `@MainActor` на audio render thread), использует `settings.resolvedLocale` вместо хардкода `"ru-RU"`.
- `ActivityType`: вынесен из `Models & Data.swift` с `localizedTitleKey` (`activity.walk`/`run`/`hike`/`ride`).
- `Stepper3DAssetCache`: фоновая асинхронная загрузка USDZ с кэшем и 2D-фолбэком при ошибке.
- `PersonalHubView`: заменяет `HubViews.swift` — вместо `Int.random` клубов и квестов показывает реальные сохранённые маршруты пользователя (SwiftData), личные рекорды (лучший день, самый длинный маршрут, макс. серия) и реальные цели.

#### [MODIFY] `Stepper/Redesign/Stepper3DStudioView.swift` & `Stepper/Resources3D/`
- **Фикс краша `MainActor.assumeIsolated` (`L259, L417`):** передача состояния вращения/инерции в `SCNSceneRendererDelegate` через `OSAllocatedUnfairLock<RenderState>` (0 вызовов `MainActor` с render-потока).
- **Энергоэффективность и жизненный цикл:** добавить `dismantleUIView` (остановка `SCNView`, обнуление `scene`/`delegate`), пауза по `scenePhase != .active` и при уходе с вкладки (`isVisible`), динамический FPS (`60 fps` при свайпе → `30 fps` в покое → `0 fps` при `accessibilityReduceMotion`), отключить `wantsHDR` и снизить MSAA на слабых GPU.
- **Сжатие `Resources3D/` (`11.26 MiB → ~2.65 MiB`):** объединить 4 одинаковых USDZ маскота Макса в один `stepper_max_base.usdz` + 4 лёгких анимации/позы `.scnanim`, пережать `2.52 MB` PNG normal map кроссовка в 1024px JPEG/HEIC.
- **Убрать `SCNView` из MapKit `Annotation`** (`WalkGPSTabView.swift:49`) — заменить на лёгкий 2D/снапшот маркер.

#### [MODIFY] Все активные экраны (Daylight/OLED + a11y + Dynamic Type + iPad + L10n)
- `OnboardingAuthView.swift` & `OnboardingMetricsView.swift`: перевод на Daylight/OLED, удаление фейкового Google-экрана и 4-секундного фейк-радара, сохранение метрик в `UserProfileStore`, замена эмодзи-карточек на SF Symbols.
- `RecordWorkoutView.swift`, `WorkoutHistoryView.swift`, `AICoachChatView.swift`, `LegalSheet.swift`, `PermissionBanner.swift`: перевод на семантические цвета (исправляет белый текст на светлом фоне `#F6F6F4`), мультисегментные полилинии, реальное состояние пустых данных.
- `TodayDashboardView.swift`, `WalkGPSTabView.swift`, `ProgressAnalyticsView.swift`, `ProfileHubView.swift`, `StreakCalendarCurlSheet.swift`, `ExpeditionsIslandsSheet.swift`:
  - Убрать фейки: хардкод Москвы (`55.731, 37.603`), статичный компас `62°`, фейковый пин `"Макс"`, хардкод походки `74 см / 98.2%` при `nil` HealthKit (показывать честный empty state), 0-шаговую точку в `TitaniumStepRingView` (`response: 0.95 → 0.45`).
  - `ExpeditionsIslandsSheet`: привязать прогресс к реальным `lifetimeDistanceMeters`, честные 2.5D иллюстрированные карточки маршрутов (сжатые `Island*.jpg` < 0.9 MiB).
  - `ProfileHubView`: добавить перенесённый из `SettingsView` выбор языка (`AppLanguage`), обновление HealthKit, статус авторизации и версию приложения.
  - Заменить все 160 `.cornerRadius()` на `.clipShape(.rect(cornerRadius:))`, все 86 мелких фиксированных шрифтов на семантические стили / `@ScaledMetric`, добавить `accessibilityReduceMotion` и hit-target `>= 44pt`.
  - Если выбран вариант **2A (Universal iPad)**: добавить `.tabViewStyle(.sidebarAdaptable)` и 2-колоночные адаптивные сетки для `horizontalSizeClass == .regular`.
- `Localizable.xcstrings`: полная выгрузка всех строк (включая все 8 файлов `Redesign/*`), 0 непереведённых ключей EN/RU, 0 хардкода `Locale(identifier: "ru_RU")`, подключение `.environment(\.locale, settings.resolvedLocale)`.

#### [DELETE] 16 устаревших файлов (~3 789 LOC + ~7.7 MB дублей 3D)
- 7 мёртвых legacy: `stepbystepmain.swift`, `SettingsView.swift`, `Views&Map.swift`, `AICoreViews.swift`, `LiveTrackingViews.swift`, `WeatherCyberSheet.swift`, `LeagueViews.swift`.
- 5 неоновых моков: `HubViews.swift`, `Components.swift`, `CyberShared.swift`, `Models & Data.swift`, `App & Theme.swift`.
- 4 дубликата USDZ Макса (после замены на `stepper_max_base.usdz` + `.scnanim`).

---

### Wave 3 — Общий Firebase, AI-коуч Pro, Auth/Keychain и StoreKit 2

Возвращаем рабочую облачную связку в `serzhanovich-ecosystem-ce700` без риска для соседних приложений, строим безопасный AI-коуч и полностью закрываем все требования App Store Review.

#### [MODIFY] `Stepper.xcodeproj/project.pbxproj` & `Stepper/Stepper.entitlements`
- Подключить SPM `https://github.com/firebase/firebase-ios-sdk.git` (`>= 12.12.1`): `FirebaseAuth`, `FirebaseFirestore`, `FirebaseAppCheck`, `FirebaseCrashlytics`, `FirebaseRemoteConfig` *(без `FirebaseAnalytics` и `FirebaseStorage`)*.
- Добавить Crashlytics dSYM Run Script и `DEBUG_INFORMATION_FORMAT = dwarf-with-dsym` (Release).
- В `Stepper.entitlements`: добавить `com.apple.developer.devicecheck.appattest-environment = production` (сохраняя обе App Group и `healthkit.background-delivery`).

#### [NEW] `Stepper/Services/StepperAppCheckFactory.swift`, `StepperRemoteConfig.swift`, `KeychainStore.swift`, `EntitlementFeature.swift`, `StepperAIProxyClient.swift`
- `StepperAppCheckFactory`: `AppAttestProvider` в Release / `AppCheckDebugProvider` в Debug (строго до `FirebaseApp.configure()`).
- `StepperRemoteConfig`: удалённый kill-switch AI-коуча, лимиты сообщений Free/Pro, имя модели.
- `KeychainStore`: перенос `AccountSnapshot` из `UserDefaults.standard` в Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) с однократной миграцией.
- `EntitlementFeature`: централизованный гейтинг:
  - **Free:** безлимит шагов/калорий/дистанции, 7-дневная аналитика, безлимит GPS-тренировок + синхронизация HealthKit/FoodTracker/WorkoutTracker, 30 дней истории, 2 экспедиции, 5 сообщений AI-коучу/день, Home/Lock виджеты и Live Activities.
  - **Stepper Pro:** 50 AI-сообщений/день + голосовой ввод + расширенный контекст, аналитика 365 дней + детальная биомеханика походки, безлимит истории + экспорт GPX, все экспедиции.

#### [NEW] `Stepper/firebase.json` & `Stepper/functions/` *(если выбран вариант 1A — OpenRouter Proxy)*
- `Stepper/firebase.json` содержит **ТОЛЬКО** изолированный codebase `"stepper"` (секции `"firestore"` нет!).
- `stepperAiProxy`: проверяет App Check + Firebase Auth + статус подписки + дневную квоту в Firestore, проксирует SSE-стрим в OpenRouter (`OPENROUTER_API_KEY`), с жёстким `max_tokens` и лимитом длины промпта.
- Аддитивный блок `users/{userId}/stepper_workouts/{sessionId}` (с проверкой UUID, allowlist полей, типов, `encodedPolyline <= 65536`, immutable `createdAt`/`id`) готовится отдельным PR-сниппетом для мастер-`firestore.rules` (деплоится только после подтверждения).

#### [MODIFY] `FirebaseAuthBridge.swift`, `AccountManager.swift`, `FirestoreSyncService.swift`, `AICoachService.swift`, `AICoachChatView.swift`
- `FirebaseAuthBridge`: исправить генерацию nonce (полный алфавит + rejection sampling без modulo bias), добавить `revokeAppleToken(authorizationCode:)`.
- `AccountManager`: `async` вход (ждать завершения Firebase Auth до перехода в `MainTabsView` — фикс гонки восстановления облака); надёжный `deleteAccount(modelContext:)`: re-auth SIWA → `revokeToken` → удаление `users/{uid}/stepper_workouts/*` → удаление Auth-аккаунта → атомарная полная зачистка SwiftData, всех ключей `UserDefaults`, Keychain, транскрипта AI-коуча и `EcosystemSyncManager.clearStepperEcosystemState()`. При облачной ошибке возвращать `false` и показывать ошибку.
- `FirestoreSyncService`: двусторонний `reconcile(in:)` + offline outbox-очередь загрузок/удалений + `GooglePolylineCodec` (решает 1 MB overflow).
- `AICoachService` & `AICoachChatView`: SSE-стриминг, явный экран согласия на передачу сводки активности в AI (строго по **Apple Guideline 5.1.3(i)**), подключённый микрофон (`SpeechManager`), баннер лимита / апселл Pro, никогда не писать текст ошибки в историю чата.

#### [MODIFY] `SubscriptionManager.swift`, `PremiumPaywallScreen.swift`, `Stepper.storekit`, `PrivacyInfo.xcprivacy`, `docs/{privacy-policy,terms-of-service,support}.md`
- `SubscriptionManager`: перенести `Transaction.updates` в `@concurrent` с отменой задачи, вызывать `refreshEntitlement()` **ДО** `transaction.finish()`, проверять `transaction.revocationDate == nil`, обрабатывать `.pending` (Ask to Buy).
- `Stepper.storekit` & `PremiumPaywallScreen`: исправить инверсию цен (`\$4.99/mo`, `\$29.99/yr` 7d trial, `\$59.99` lifetime), динамический расчёт % экономии, убрать медицинские обещания (`99.9%`, «выявит проблемы с суставами») и фейковый 5-й день push (или привязать к реальному `UNUserNotificationCenter`), сделать «Директивы» и «Протокол» кликабельными `LegalSheet`, добавить локальные копии legal `.md` в бандл.
- `PrivacyInfo.xcprivacy` + живые страницы на `borisserz.github.io/Stepper/`: убрать плейсхолдер `support@footsteper.app`, выровнять сбор данных с реальными SDK и ASC Nutrition Labels.

---

### Wave 4 — Виджеты, Live Activities, App Intents и Ecosystem Loop

Заменяем фейковый `WidgetsPreviewSheet` реальными системными расширениями Apple и живым мостом между тремя приложениями.

#### [NEW] `StepperShared/` (двойной target membership: `Stepper` + `StepperWidgetsExtension`, без SwiftData/Firebase)
- `StepperWidgetSnapshot.swift` (вынесен из `EcosystemSyncManager`), `StepperWorkoutActivityAttributes.swift`, `StepperAppIntents.swift` (`StartWalkIntent`, `GetTodayStepsIntent`, `TogglePauseWorkoutIntent`, `AppShortcutsProvider`), `StepperDeepLink.swift` (`stepper://start-workout`, `stepper://active-workout`, `stepper://today`).

#### [NEW] `StepperWidgetsExtension/` (новый Xcode target `com.borisdev.Stepper.Widgets`)
- `StepperWidgets.entitlements` (обе App Groups `group.com.borisdev.FootStepper` + `group.com.borisdev.WorkoutTracker`), `PrivacyInfo.xcprivacy` (`1C8F.1`).
- `StepsRingWidget`: `.systemSmall`, `.systemMedium` (с 7-дневными барами и опциональной строкой из экосистемы — калории зала / вода), `.accessoryCircular`, `.accessoryRectangular`, `.accessoryInline`, поддержка StandBy, полуночного rollover в timeline и iOS 26 `.vibrant`/`.accented` rendering modes.
- `StepperWorkoutActivityWidget`: Live Activity на экране блокировки + Dynamic Island (`compactLeading`/`compactTrailing`, `minimal`, `expanded` с кнопкой Pause/Resume через `LiveActivityIntent` и обработкой `isStale`).
- `StepperControls.swift` (`@available(iOS 18.0, *)`): `StartWalkControl` и `StartRunControl` для Control Center.

#### [NEW] `Stepper/Services/WorkoutLiveActivityController.swift`, `StepperNotificationManager.swift`, `ReviewPromptManager.swift`, `SisterAppsCatalog.swift`
- `WorkoutLiveActivityController`: жизненный цикл Live Activity (старт/апдейт/завершение, уборка зависших активностей на холодном старте и при выходе).
- `StepperNotificationManager`: реальная привязка `SettingsStore.notificationsEnabled` (по умолчанию `false`, запрос прав только по клику) — вечернее напоминание при `<80%` цели, защита стрика, опциональное напоминание за 2 дня до конца триала.
- `ReviewPromptManager`: `@Environment(\.requestReview)` после 3-й завершённой GPS-тренировки или 7-дневного стрика (не чаще 1 раза на версию).
- `ConnectedEcosystemCard` & `WidgetsSetupGuideSheet`: живая карточка экосистемы в `Today`/`Profile` (калории `WorkoutTracker`, вода, стрик + переходы `foodtracker://` и `workouttracker://`) и честный гайд настройки виджетов с реальным статусом установленных виджетов (`getCurrentConfigurations`).

#### [MODIFY] `Stepper/Info.plist`, `StepperApp.swift`, `WorkoutRecorder.swift`, `ProfileHubView.swift`, `TodayDashboardView.swift`
- Добавить `NSSupportsLiveActivities = YES`, `.onOpenURL` роутинг диплинков, интеграцию Live Activity в `WorkoutRecorder`.
- *(Опционально при выборе 5A)* Точечные патчи в `FoodTracker` (`HealthKitManager.swift`, `ReusableComponents.swift`, `Info.plist`) и `WorkoutTracker` (`SisterAppsCatalog.swift`, `Info.plist`).

---

### Wave 5 — Swift 6 Strict Concurrency, Автотесты и CI/CD

Закрепляем качество на уровне компилятора и CI.

#### [MODIFY] `Stepper.xcodeproj/project.pbxproj`, `.swiftlint.yml`, `.github/workflows/ci.yml`
- Переключить `SWIFT_VERSION = 6.0` и `SWIFT_STRICT_CONCURRENCY = complete` → 0 ошибок и 0 concurrency-ворнингов.
- Починить устаревшие правила в `.swiftlint.yml` (`function_name_whitespace`, `implicit_optional_initialization`), вернуть ключевые safety-правила.
- Обновить `.github/workflows/ci.yml`: `swiftlint --strict`, `build-for-testing` + `test-without-building` (`StepperTests`), валидация `Stepper.storekit` и `PrivacyInfo.xcprivacy`.

#### [NEW] Таргет `StepperTests` (8 Swift Testing сьютов)
1. `EcosystemSyncManagerTests` — форматы дат, 35-дневная очистка, изоляция чужих ключей `workout_calories_*`/`water_liters_*`/`widget_data`, 0 двойного счёта.
2. `WorkoutRecorderTests` — формулы ACSM MET, `GPSLocationFilter` (телепорты/точность), разрывы пауз, гарды `>= 60s` и `>= 70%` overlap.
3. `HealthKitManagerTests` — мок `HealthStoreProviding`, полуночный rollover, пер-типовой `.sharingAuthorized`, удаление по 3 UUID.
4. `PolylineCodecTests` — round-trip encode/decode, лимит 65 KB на 20k точек.
5. `SubscriptionManagerTests` — `SKTestSession` с `Stepper.storekit` (покупка, триал, `.pending`, отзыв, восстановление, `EntitlementFeature`).
6. `AccountManagerTests` — Keychain миграция, полный локальный purge, возврат `false` при сбое облака.
7. `AppRouterTests` — холодный старт нового vs вернувшегося пользователя, диплинки.
8. `LocalizationAuditTests` — 0 отсутствующих ключей EN/RU, 0 сырых `ru_RU`.

---

### Wave 6 — Apple Watch (`StepperWatch`), ASO и релиз в App Store

#### [NEW] `StepperWatch/` + `StepperWatchWidgets/` (новые таргеты `com.borisdev.Stepper.watchkitapp` + `.widgets`)
- По проверенной архитектуре `WorkoutTrackerWatch`: независимый `HKWorkoutSession` + `HKLiveWorkoutBuilder` (ходьба, бег, хайк), Watch Complications (`.accessoryCircular`, `.accessoryCorner`, `.accessoryRectangular`), `WCSession` синхронизация и Watch-priority дедупликация (iPhone не сохраняет дубль тренировки с часов).

#### [MODIFY] `docs/app-store-connect.md` & `Screenshots/`
- Финальный ASO-пакет EN + RU:
  - **Title (30 max):** `Stepper: Walk & GPS Pedometer` (29) / `Stepper: Шагомер и GPS-трекер` (29)
  - **Subtitle (30 max):** `Daily Steps, Routes & AI Coach` (30) / `Шаги, маршруты и ИИ-коуч` (24)
  - **Keywords (≤100 UTF-8 B):** EN (97 B) и RU (`бег,ходьба,фитнес,калории,карта,темп,серия,цель,спорт` — 98 B).
- 6 живых `6.9"` скриншотов (и `13"` iPad при выборе 2A) без артефактов, полные `App Review Notes` и чеклист TestFlight → Phased Release (1% → 100% за 7 дней).

---

## Verification Plan

### Automated Tests
После каждой волны прогоняется полный набор проверок (независимый агент-верификатор в swarm):

```bash
# 1. SwiftLint без ошибок и устаревших правил
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swiftlint lint --config .swiftlint.yml --strict

# 2. De-Slop 10 Hard Floor Gates — строго 0 находок
node /Users/borisserzhanovich/ai/.agents/skills/de-slop/scripts/scan.mjs /Users/borisserzhanovich/projects/Stepper/Stepper

# 3. Проверка отсутствия легаси-синглтонов, ObservableObject, assumeIsolated и хардкода ru_RU
grep -rnE "ObservableObject|@Published|\.shared\b|MainActor\.assumeIsolated|ru_RU" /Users/borisserzhanovich/projects/Stepper/Stepper

# 4. Валидация StoreKit и PrivacyInfo
jq empty /Users/borisserzhanovich/projects/Stepper/Stepper/Stepper.storekit
plutil -lint /Users/borisserzhanovich/projects/Stepper/Stepper/PrivacyInfo.xcprivacy
plutil -lint /Users/borisserzhanovich/projects/Stepper/StepperWidgetsExtension/PrivacyInfo.xcprivacy

# 5. Полная сборка Swift 6 + прогон всех 8 тестовых сьютов (iOS + WidgetKit)
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test \
  -project /Users/borisserzhanovich/projects/Stepper/Stepper.xcodeproj \
  -scheme Stepper \
  -destination 'platform=iOS Simulator,id=90F8DCDF-E501-4569-B3A5-943E31118175' \
  CODE_SIGNING_ALLOWED=NO

# 6. Проверка веса 3D-ассетов (< 3.5 MiB)
du -sh /Users/borisserzhanovich/projects/Stepper/Stepper/Resources3D
```

### Manual Verification (на реальном `iPhone Я Борис` — iPhone 15 Pro)
1. **Холодный старт и аккаунт:** новый аккаунт (SIWA → метрики сохраняются → Paywall → MainTabs) → перезапуск приложения (сразу в MainTabs) → удаление аккаунта (re-auth + `/auth/revoke` + полная очистка Firestore и локальных данных, соседние приложения в Firebase не задеты).
2. **3D и батарея (Instruments — Metal + Thread Sanitizer):** 5 минут переключения вкладок и вращения 3D-кроссовка/Макса → 0 Thread Sanitizer предупреждений, 60 fps при касании, 30 fps в покое, 0% GPU в фоне и при Reduce Motion.
3. **Фоновый GPS и Live Activity:** записать прогулку 3+ минуты с заблокированным экраном → проверить Live Activity на Lock Screen и Dynamic Island (Pause/Resume), отсутствие прямых линий через паузу, экспорт `HKWorkout` + маршрута в Apple Health.
4. **Сквозная проверка экосистемы (`Stepper ↔ FoodTracker ↔ WorkoutTracker`):** после GPS-прогулки открыть `FoodTracker` (убедиться, что калории подхватились с **0 двойного счёта**), открыть `Stepper` (проверить чтение калорий/воды `WorkoutTracker` без перезаписи его ключей).
5. **StoreKit 2 Sandbox & UI-матрица:** проверка покупки, триала, отмены, Restore Purchases, `.pending` (Ask to Buy), EN + RU, Daylight + OLED Dark, Increase Contrast, Dynamic Type `AX3`, iPhone + iPad (если 2A).