# Stepper — Детальный план полировки Wave E (`6.5/10 → 9.2+/10`)

> **Источник:** [deep_ux_research.md](file:///Users/borisserzhanovich/.gemini/antigravity/brain/c82d3d85-1737-4698-949c-c852c0a30bb8/deep_ux_research.md) (аудит всех 20 экранов/расширений, `Localizable.xcstrings`, 12 colorset-ов, WCAG-контраста и сквозных потоков).
> **Принцип выполнения:** 4 последовательные волны (`E1 → E4`), после каждой — независимый агент-верификатор (`xcodebuild test`, `swiftlint --strict`, `de-slop = 0`, `plutil`, `jq`, WCAG/grep-аудит) и чистый локальный коммит.

```mermaid
flowchart LR
    E1["Wave E1 (P0)\nRe-Auth • Guest Confirm\nWCAG Fill • L10n/Plurals\nRecorder & Modal Safety"] --> V1{"Verifier E1"}
    V1 --> E2["Wave E2 (P1)\nWalk Map + Liquid Glass\nAI Coach • Legal MD\nProfile Editor • Sync"]
    E2 --> V2{"Verifier E2"}
    V2 --> E3["Wave E3 (P1/P2)\nWidgets • Live Activity\nwatchOS 100% RU/EN\niOS 26 Chrome & Perf"]
    E3 --> V3{"Verifier E3"}
    V3 --> E4["Wave E4 (Release)\nFinal Re-Audit 9.2+/10\nGit Push • iPhone Install\nYoga1 Rules Sync"]
```

---

## Wave E1 — P0: Безопасность данных, WCAG AA/AAA, движок локализации и критические баги UI

**Цель:** убрать 100% P0-блокеров App Store, потери данных, провала контраста и двуязычного рассинхрона.

### 1.1. Безопасность аккаунта, гостя и хранилища
- **`Stepper/Redesign/ProfileHubView.swift` (`L145-169, 571-620`)**:
  - При `account.needsReauthForDeletion == true` показывать отдельный sheet/блок с `SignInWithAppleButton(.continue)` → `account.handleAppleReauthAndDelete(result, modelContext: modelContext)` (закрывает тупик Guideline 5.1.1(v)).
  - На кнопке «Выйти» (`L585-597`) добавить `.confirmationDialog` с явным предупреждением для гостя о безвозвратном удалении локальных тренировок на iPhone.
- **`Stepper/StepperApp.swift` (`AppDependencies.storageStatus`)**:
  - При `storageStatus == .inMemoryFallback(reason)` показывать нескрываемый предупреждающий баннер вверху `MainTabsView` с советом освободить память и перезапустить приложение.

### 1.2. WCAG AA/AAA контраст цветных кнопок и бейджей (≥ 4.5:1 во всех 4 режимах)
- **`Stepper/Assets.xcassets/Colors/`**:
  - Оставить `StepperCoral`, `StepperWayfinderBlue`, `StepperEmerald` для штрихов, колец, графиков и текста на тёмном фоне.
  - Добавить 5 новых 4-вариантных colorset-ов (`Any`, `Dark`, `Any+HC`, `Dark+HC`):
    - `StepperCoralFill`: `#C7360E` (Light, 5.04:1), `#C93810` (Dark, 4.96:1), `#A62605` (Light HC, 6.72:1), `#B82D08` (Dark HC, 5.71:1) — белый текст всегда ≥ `4.96:1`!
    - `StepperWayfinderBlueFill`: `#1D4ED8` (6.70:1), `#1E40AF` (8.59:1), `#1E3A8A` (10.3:1), `#1D4ED8` (6.70:1).
    - `StepperEmeraldFill`: `#047857` (5.48:1), `#047857` (5.48:1), `#065F46` (7.68:1), `#047857` (5.48:1).
    - `StepperCoralGlow` и `StepperPastelOat` (убираем inline `Color(red:green:blue:)` из `StepperDesignSystem.swift:47,52`).
    - Также затемнить Light-вариант `StepperEmerald` (текст на светлом `Surface`) до `#057A55` (≥ `5.1:1`) и `StepperCoral` Light text до `#C7360E` (≥ `5.0:1`).
- **`Stepper/Redesign/StepperDesignSystem.swift` + все CTA**: перевести заливки всех кнопок/бейджей с белым текстом на `*Fill` токены (`OnboardingAuthView`, `OnboardingMetricsView`, `TodayDashboardView`, `WalkGPSTabView`, `RecordWorkoutView`, `PermissionBanner`, `ProfileHubView`, `StepperWorkoutActivityWidget`). Поправить контраст disabled-кнопки на `OnboardingMetricsView:386` (нейтральная подложка `surfaceElevated` + `textSecondary`).

### 1.3. Локализация без рассинхрона, плюрализация, Humanizer и `InfoPlist.xcstrings`
- **`[NEW] Stepper/Core/LocalizedUnits.swift`**:
  - Единый locale-aware форматтер (`km`/`км`, `mi`/`миль`, `kcal`/`ккал`, `min`/`мин`, `BPM`/`уд/мин`, `L`/`л`, `cm`/`см`, `kg`/`кг`, длительность `1 ч 05 мин` / `1h 05m`, цель `7 500` / `7.5k`, локализованный заголовок тренировки `Ходьба · 29 дек.` / `Walk · Dec 29`).
- **Замена всех 29 вызовов `NSLocalizedString`**:
  - Перевести `TodayDashboardView`, `WalkGPSTabView`, `RecordWorkoutView`, `ProgressAnalyticsView`, `ProfileHubView`, `AICoachChatView`, `ConnectedEcosystemCard`, `WidgetsSetupGuideSheet` на `LocalizedStringKey` / `String(localized:locale:)` с `@Environment(\.locale)`.
  - Локализовать 7 ошибок `StepperAIProxyError` (`StepperAIProxyClient.swift:34-51`), `WorkoutRecorder.swift:659`, `WorkoutHistoryView.swift:141`, `WalkGPSTabView.swift:289`.
- **Чистка `Stepper/Localizable.xcstrings`**:
  - Убрать артефакты: `ai.coach.empty.title` → «ИИ-тренер по ходьбе и бегу» / «Walking & Running Coach»; `workout.history.empty.subtitle` (убрать «REC / GPS»); `onboarding.auth.feature.sync` (убрать ложный «iCloud» → Firebase/облачное резервное копирование).
  - Добавить **Vary by Plural** (`one`/`few`/`many`/`other`) для всех 14 ключей со счётчиками + zero-state для 0-дневной серии.
  - Унифицировать регистр во всех 38 смешанных ключах на дружелюбное **«вы»** без канцеляризма; убрать 6 шаблонных тире `—`; заменить `Хайк` → `Поход`, `Личный PR` → `Личный рекорд`, `Свайпай лист` → `Смахните страницу влево или вправо`, `Шагоход` → `Атлет`, `Осталось %@ ш` → `Ещё %@`.
  - Удалить 55 неиспользуемых legacy-ключей.
- **`[NEW] Stepper/InfoPlist.xcstrings`**:
  - Перевести все 7 `NS*UsageDescription` на естественный русский + английский.

### 1.4. Критические баги модалок, рекордера и календаря
- **`Stepper/RecordWorkoutView.swift` (`L89-96, 216-219, 255-262, 347-355`)**:
  - Кнопка «Завершить и сохранить» → `StepperCoralFill` (не `.red`!), алерт без `role: .destructive`; добавить `@State private var isSaving = false` с `ProgressView` и блокировкой повторного нажатия; добавить единицу `ккал`/`kcal` в карточке энергии; авто-следование камеры с кнопкой ручного центрирования и индикатором GPS-сигнала; адаптивная сетка типов активности под `AX1+`.
- **`Stepper/Redesign/WorkoutRecoverySheet.swift` (`L86-108`)**:
  - Подтверждение `.alert` перед `onDiscard`, обернуть в `ScrollView`, детенты `[.medium, .large]`.
- **`Stepper/OnboardingAuthView.swift` (`L80-92, 179-270`) & `OnboardingMetricsView.swift` (`L91-101, 165-231, 300-353`)**:
  - `GuestModeSheet` и Шаг 1 `MetricsInputStepView`: `ScrollView` + `[.medium, .large]` + `ViewThatFits` для кнопок; единицы измерения (`лет`/`см`/`кг`) вынести в заголовки колонок колёс; озвучка «Шаг 1 из 2» для VoiceOver; `.isSelected` на карточках активности; кнопка закрытия + VoiceOver announcement у баннера ошибки.
- **`Stepper/Redesign/StreakCalendarCurlSheet.swift` (`L32-58, 141-158, 260-345, 417-513`)**:
  - Исправить залипание `-26°` на `monthOffset == 0` (rubber-band ≤ `0.25` + гарантированный возврат `dragCurlProgress = 0`).
  - Использовать `calendar.firstWeekday` (понедельник в RU, воскресенье в EN US).
  - Исправить 7-колоночную сетку под 375pt iPhone SE без перекрытия hit-зон.
  - Обернуть `DayHourlyBreakdownSheet` в `ScrollView`, использовать locale-aware формат часов (`12h/24h`).

---

## Wave E2 — P1: Полировка всех основных экранов, Liquid Glass, Markdown и синхронизация

**Цель:** довести каждый основной экран до визуальной и эргономической чистоты Apple Featured.

### 2.1. `WalkGPSTabView.swift` & `RecordWorkoutView.swift` — карта и iOS 26 Liquid Glass
- Убрать жёсткий `.frame(height: 392)` и фейковую полоску-ручку bottom sheet (`WalkGPSTabView.swift:64, 217-221`). Сделать адаптивную раскладку (на compact-экранах карта всегда занимает ≥ 48% экрана, включая iPhone SE 667pt; на iPad — аккуратный split с учётом ширины сайдбара).
- Убрать дублирующуюся коралловую `Annotation` поверх системной синей `UserAnnotation()` (`L121-135`).
- Обернуть плавающие кнопки поверх карты (`WalkGPSTabView:145-195` и `RecordWorkoutView:120-175`) в iOS 26 **Liquid Glass** (`if #available(iOS 26, *) { .glassEffect(.regular.interactive(), in: ...) }` внутри `GlassEffectContainer`, с `.ultraThinMaterial` fallback).
- Сделать бейдж `walk.gps.permission` кликабельной кнопкой (запрос геолокации / переход в Настройки).
- Натуральные CTA: «Начать прогулку», «Начать пробежку», «Начать поход», «Начать велопрогулку».

### 2.2. `AICoachChatView.swift` — уровень нативного чата
- Парсить Markdown в ответах ИИ (`AttributedString(markdown:)`, безопасный fallback) + `.contextMenu` «Скопировать» + VoiceOver-префикс роли («Вы: …» / «Тренер: …»).
- Убрать `withAnimation` на каждый SSE-токен (скролл без дёрганья, только если пользователь внизу).
- Сворачивать `consentHeader` в компактный индикатор после первого сообщения; на iPad ограничить ширину колонки `maxWidth: 720`.
- В гостевом баннере добавить прямую кнопку «Войти через Apple» и блокировать поле ввода / чипы подсказок для гостя.
- Форматировать `quota.resetAt` в локальное время устройства (убрать `00:00 UTC`).
- Добавить подтверждение «Новый чат» и довести все кнопки (`Retry`, `xmark`, `Новый чат`) до `≥ 44×44pt`.

### 2.3. `LegalSheet.swift` & `Resources/Legal/` — чистый блочный Markdown
- Реализовать чистый блочный Markdown-рендер (`#`, `##`, `###`, `- `, `---`, inline `**bold**` / `[link](url)`) в типографике `StepperDesignSystem` (убрать сырые `#`/`##`/`---`).
- Убрать дубль кнопки Safari (оставить одну в toolbar).
- Поправить путь в `support.md:62` (`Profile → Account & Legal → App Version`) и добавить русские локализованные версии/резюме (`privacy-policy-ru.md`, `terms-of-service-ru.md`, `support-ru.md`).

### 2.4. `ProfileHubView.swift` — редактор параметров, синк виджетов и чистота UI
- Добавить sheet **«Параметры тела»** (возраст, рост, вес, уровень активности — с сохранением в `UserProfileStore`) и кастомный слайдер/Stepper цели шагов (`2 000–30 000`, шаг `500`) рядом с пресетами.
- При изменении `dailyStepGoal` или `distanceUnit` мгновенно публиковать `ecosystemSync.publishDailySnapshot(...)` + `WidgetCenter.shared.reloadTimelines(ofKind: "StepsRingWidget")`.
- Расчёт дистанции цели через `health.walkingStepLengthCm ?? 74.0` (убрать хардкод `0.74`).
- Заменить живой 30fps `Sneaker3DView(mode: .mini)` (`L313`) на SF Symbol `square.grid.2x2.fill` (1 Metal view вместо 2).
- Убрать полное дублирование `ConnectedEcosystemCard` в Профиле (оставить полную карточку на Today, в Профиле — компактную строку статуса/перехода).
- Переделать юридический футер из тесного `HStack` в 3 нативные строки с шевронами (`minHeight: 44`); довести все контролы (`theme`, `Health`, `Settings`) до `≥ 44×44pt`; убрать ручной `Binding(get:set:)` из `body`.

### 2.5. `TodayDashboardView`, `ProgressAnalyticsView`, `WorkoutDetailView`, `ExpeditionsIslandsSheet`, `PersonalHubView`, `WidgetsSetupGuideSheet`
- `TodayDashboardView`: убрать `locManager.requestAuth()` (никаких 2 системных попапов подряд на первом входе!); переключатель темы 3-позиционный (`Auto` / `Daylight` / `OLED`) или меню; персистить dismiss `MaxGuideCard` в `@AppStorage("stepper.guideDismissed.\(pose.rawValue)")`; `ViewThatFits` для `quickActionsRow` и `PermissionBanner`; поднять кнопку «Открыть» в `ConnectedEcosystemCard` до `44pt`.
- `ProgressAnalyticsView`: объединить `max(health.todaySteps, pedometer.liveTodaySteps)` (100% синхрон с Today); тап по карточке в `expeditionsStrip` записывает `activeIslandID = island.id` перед открытием `ExpeditionsIslandsSheet`; честная подпись расчётной дистанции; вернуть деликатную Y-ось и интерактивный scrub-popover перед открытием `DayHourlyBreakdownSheet`; кнопки `7/30 дней` → `minHeight: 44`.
- `WorkoutDetailView`: добавить темп (`avgPaceSecPerKm`), набор высоты (`elevationGainMeters`), дату/время старта, бейдж типа активности, empty-state «GPS-маршрут не записан», легенду старт/финиш + VoiceOver, информативное сообщение алерта удаления + haptic.
- `ExpeditionsIslandsSheet`: убрать `DragGesture(minimumDistance: 4)`, ломающий вертикальный скролл; останавливать `floatPhase` при `scenePhase != .active` и включении Reduce Motion; заменить кастомные `GeometryReader`-бары (здесь и в `PersonalHubView`) на нативный доступный `ProgressView` + `.isSelected`; в `PersonalHubView` добавить единицу `дн.`/`d` на «Лучшая серия».
- `WidgetsSetupGuideSheet`: кнопка Refresh → `44×44pt`, `activeIslandID` из `@AppStorage`, тонкая рамка у `lockScreenLivePreview` в Dark Mode.

---

## Wave E3 — P1/P2: Виджеты, Live Activities, Siri, watchOS и iOS 26 Chrome

**Цель:** 100% локализация и HIG во всех расширениях Apple + нативная iOS 26 архитектура.

### 3.1. `StepperWidgetsExtension` & `StepperShared`
- `StepsRingWidget.swift` + `StepperWidgetSnapshot.swift`: локализованные единицы (`ккал`/`kcal`, `л`/`L`, `км`/`km`, `ми`/`mi`), локализация `StepperWidgetConfigIntent`, кэширование формата дня недели (убрать 7 `DateFormatter()` в `body`), адаптация читаемости под `@Environment(\.widgetLocation)` (StandBy / CarPlay).
- `StepperWorkoutActivityWidget.swift` + `StepperWorkoutActivityAttributes.swift`: локализованные единицы, `.supplementalActivityFamilies([.medium, .small])`, кнопка Pause/Resume `44×44pt` + `.accessibilityLabel`, компактный `.bottom` Dynamic Island без обрезки русского «Продолжить».
- `StepperAppIntents.swift` + `AppShortcuts`: полные EN + RU локализованные фразы и диалоги Siri со склонениями (без тире `—`).

### 3.2. `StepperWatch` (100% EN+RU + честные компликации)
- Добавить `StepperWatch/Localizable.xcstrings` и локализовать 100% строк `StepperWatchApp.swift` и `StepperWatchComplications.swift`.
- Заменить `.placeholder(for: now)` fallback в компликациях на честный `emptySnapshot` с `0` (никаких фейковых 7 420 шагов!).
- Поправить таймер `>= 1 ч` (`1:15:12` вместо `75:12`), уважать `DistanceUnit.miles`, добавить confirmation alert на кнопку `End`.

### 3.3. iOS 26 Chrome, A11y и производительность
- `StepperApp.swift`: удалить устаревший `UITabBar.appearance()`, перейти с `.tabItem/.tag` на iOS 18+ `Tab(...)` API.
- Обернуть `TodayDashboardView`, `ProgressAnalyticsView`, `ProfileHubView` в `NavigationStack` с `.navigationTitle` + `.toolbar` и `.accessibilityAddTraits(.isHeader)`.
- Вынести ВСЕ `DateFormatter()` из `body`/computed properties (`TodayDashboardView`, `ProgressAnalyticsView`, `StreakCalendarCurlSheet`, `StepsRingWidget`).
- Добавить `.accessibilityAction` на `Sneaker3DView`, масштабирование `TitaniumStepRingView` / `WayfinderCompassView` под AX3.

---

## Wave E4 — Финальная перепроверка, переаудит (`9.2+/10`), Git, Firebase sync и установка на iPhone

1. Добавить юнит-тесты в `StepperTests/` для `LocalizedUnits`, блочного парсера Markdown, проверки WCAG-контраста цветовых токенов (`>= 4.5:1`), и логики `AccountManager.needsReauthForDeletion`.
2. Прогнать все гейты: `xcodebuild test` (`StepperTests` + `StepperWidgetsExtension`), `swiftlint --strict` (0/0), `de-slop` (0 hits), `watchos` Swift 6 typecheck, `plutil -lint`, `jq empty`.
3. Запустить независимый **Re-Audit Agent** (сравнить каждую оценку `до → после`, убедиться в `0` P0 и `0` P1 и общем балле `>= 9.0/10`).
4. Влить и запушить `Stepper` (`develop` + `main`), допушить `FoodTracker` (`2e1d9de` → `origin develop main`), синхронизировать `Yoga1/firebase/firestore.rules` с продовым `rulesets/2b4fabe3-86b3-4488-80a3-cec1d943c762`, и переустановить финальный билд на **`iPhone Я Борис`**.