# Stepper — Каталог экранов, навигации, 3D-редизайна и UI/UX-аудит

> Проанализированы `40` Swift-файлов (`11 203` LOC) на базе коммита `193e83d`, включая `8` новых файлов `Stepper/Redesign/*` (`3 261` LOC), `5` `.usdz`-моделей и `4` изображения островов.

---

## 1. Карта навигации (`RootRouterView` → Tabs → Sheets)

```mermaid
flowchart TD
    App["footstepeRRApp (@main)"] --> Router["RootRouterView\n(BUG: flowState = .auth каждый старт)"]
    Router --> Auth["OnboardingAuthView\n(Apple SIWA / фейк Google / Гость)"]
    Auth --> Metrics["OnboardingMetricsView\n(BUG: данные не сохраняются)"]
    Metrics --> Paywall["PremiumPaywallScreen\n(StoreKit 2)"]
    Paywall --> Tabs["MainTabsView (TabView, 4 вкладки)"]

    Tabs --> T1["Tab 1: Сегодня\nTodayDashboardView"]
    Tabs --> T2["Tab 2: Прогулка\nWalkGPSTabView"]
    Tabs --> T3["Tab 3: Прогресс\nProgressAnalyticsView"]
    Tabs --> T4["Tab 4: Профиль\nProfileHubView"]

    T1 --> Cal["StreakCalendarCurlSheet"]
    Cal --> Hour["DayHourlyBreakdownSheet"]
    T1 --> Exp["ExpeditionsIslandsSheet"]
    T1 --> AI["AICoachChatView (sheet)\n(BUG: белый текст на #F6F6F4)"]

    T2 --> Rec["RecordWorkoutView\n(BUG: selectedActivity не передан)"]
    T2 --> Exp
    T2 --> Hub["RoutesAndChallengesHub\n(HubViews.swift — MOCK SLOP)"]

    T3 --> Hour
    T4 --> Widgets["WidgetsPreviewSheet\n(фейковый мокап!)"]
    T4 --> Hist["WorkoutHistoryView → WorkoutDetailView"]
    T4 --> Hub
    T4 --> Paywall
    T4 --> Legal["LegalSheet (.md fallback сломан)"]
```

> **Критическая проблема жизненного цикла:** `RootRouterView` (`Stepper/footstepeRRApp.swift:83`) инициализирует `@State private var flowState: AppFlowState = .auth` на **каждом холодном запуске**, не проверяя `account.isSignedIn` и факт прохождения онбординга.

---

## 2. Полная таблица активных экранов и шитов

| Флоу / Экран | Файл и `struct` | Источники данных / биндинги | Рабочие функции vs заглушки / баги |
|---|---|---|---|
| **Onboarding Auth** (приветствие, Google-форма, гостевой шит) | `Stepper/OnboardingAuthView.swift` (`OnboardingAuthView`, `WelcomeStepView`, `GuestWarningView`, `GoogleRegistrationView`) | `AccountManager` (SIWA + Guest) | **Частично / Несоответствие темы:** тёмный неон. Google-кнопка показывает алерт `"Точка входа Google Sign In."` → форма (`:192-218`) игнорирует ввод и вызывает `onComplete()` без Firebase. `GuestWarningView` (`:64-67`) тоже обходит auth. Дисклеймер (`:213`) — некликабельный `Text`. |
| **Onboarding Metrics** (метрики, активность, радар) | `Stepper/OnboardingMetricsView.swift` (`OnboardingMetricsView`, `MetricsScreen`, `ActivityScreen`, `FinishScreen`) | Локальный `@State metrics` | **Мок / Сломано:** возраст, рост, вес и активность никуда не сохраняются (`:55`). `FinishScreen` крутит фейковый 4-сек `DispatchQueue.main.asyncAfter` радар (`:365-371`). Эмодзи-карточки (`:17-25`). |
| **Paywall** | `Stepper/PremiumPaywallScreen.swift` (`PremiumPaywallScreen`) | `SubscriptionManager` (StoreKit 2) | **Рискованно (App Review):** реальные цены/покупка/restore, но тёмный неон. `Text("Директивы")` и `Text("Протокол")` (`:369, :373`) — **некликабельный** `Text().underline()`. Фейковый прогресс `0→100%`, `"КИНЕТИКА ПРОАНАЛИЗИРОВАНА"` (`:228`), `"99.9%"` (`:234`), `"выявит проблемы с суставами"`, ложный push на День 5 (`:392`). |
| **Tab 1: «Сегодня»** | `Stepper/Redesign/TodayDashboardView.swift` (`TodayDashboardView`) | `HealthKitManager`, `SettingsStore`, `@AppStorage("dailyStepGoal")`, свой `LocationManager` | **Рабочее ядро + 3D-риски:** реальные шаги/ккал/км/мин из HK, 7-дневная полоса, переход в календарь/острова/AI-коуча. **Баги:** в `193e83d` не компилируется (`:431`, нет `import CoreLocation`, чинится в Wave 2); `PermissionBanner` с белым текстом на светлом материале; отдельный `LocationManager`. |
| **Tab 2: «Прогулка»** | `Stepper/Redesign/WalkGPSTabView.swift` (`WalkGPSTabView`) | `RouteManager`, `HealthKitManager`, `SettingsStore`, свой `LocationManager` | **Частично / Стабы:** живой MapKit + запуск `RecordWorkoutView` (`:258`), `ExpeditionsIslandsSheet`, `RoutesAndChallengesHub`. **Баги:** игнорирует `previewRoute` и `globalToastMessage`; статичный компас `headingDeg = 62` (`:28`); хардкод Москвы `55.731, 37.603` (`:31`); пин `"Макс"` на фиксированном смещении `+0.0012/+0.0014` (`:35`); `selectedActivity` не передаётся в `RecordWorkoutView()`; живой `SCNView` в `MapKit Annotation` (`:49`). |
| **Tab 3: «Прогресс»** | `Stepper/Redesign/ProgressAnalyticsView.swift` (`ProgressAnalyticsView`) | `HealthKitManager`, `@AppStorage("dailyStepGoal")` | **Рабочее ядро + фейковый fallback:** реальный 7/30д `Swift Charts` `BarMark` → `DayHourlyBreakdownSheet`. **Баги:** карточка походки всегда показывает `"74 см"`, `"98.2%"` (`:304-306`) и `"Устойчиво"` (`:319`) даже при `nil` из HK; `avgSteps` делит на все 7/30 дней с учётом пустых; двойной цикл анимации (`TimelineView(.animation)` + `Sneaker3DView`). |
| **Tab 4: «Профиль»** | `Stepper/Redesign/ProfileHubView.swift` (`ProfileHubView`) | `AccountManager`, `SettingsStore`, `HealthKitManager`, `SubscriptionManager` | **Рабочий + пробелы:** карточка профиля, Pro-баннер (`!isPremium`), пресеты целей в 1 тап, история, хаб маршрутов, paywall, legal, Apple Sign-In/Out/Delete, Restore. **Не хватает:** переключателя языка (остался в осиротевшем `SettingsView`), ручного обновления HK, строки версии приложения. |
| **Expeditions Sheet** | `Stepper/Redesign/ExpeditionsIslandsSheet.swift` (`ExpeditionsIslandsSheet`) | `HealthKitManager`, `@AppStorage("stepper.activeIslandID")` | **Неточное название:** **не** 3D USDZ — 4 плоских `.jpg` с `rotation3DEffect`. Суммарный `walkedKm` берёт только 35-дневное окно `recentDailySteps × 0.74м` (`:76-82`). Бесконечная левитация (`:268`) без Reduce Motion. |
| **Streak Calendar & Day Detail** | `Stepper/Redesign/StreakCalendarCurlSheet.swift` (`StreakCalendarCurlSheet`, `DayHourlyBreakdownSheet`) | `HealthKitManager` (`fetchHourlySteps`) | **Рабочий:** жест перелистывания спирали + 24-часовой график HK. **Пробелы:** `DispatchQueue.main.asyncAfter` (`:303`); в `DayHourlyBreakdownSheet` нет empty state, выбора столбца и VoiceOver-лейблов; окно данных ограничено 35 днями. |
| **Widgets Preview Sheet** | `Stepper/Redesign/ProfileHubView.swift:492` (`WidgetsPreviewSheet`) | `HealthKitManager` | **Фейковый мокап:** показывает «Home Screen» и «Lock Screen · Live Activity», хотя в проекте **0** WidgetKit/ActivityKit-таргетов. |
| **AI Coach Chat** | `Stepper/AICoachChatView.swift` (`AICoachChatView`, `TurnRow`) | `AICoachService.shared` | **Сломан в Light Mode:** `.foregroundStyle(.white)` (`:66, :83, :119, :162`) поверх светлого `#F6F6F4` при открытии из `TodayDashboardView.swift:265`. Нет голосового ввода и контекста HK. |
| **GPS Workout Recorder** | `Stepper/RecordWorkoutView.swift` (`RecordWorkoutView`) | `WorkoutRecorder`, `SettingsStore`, свой `LocationManager`, `modelContext` | **Рабочее ядро + конфликт темы/языка:** принудительная тёмная тема (`:34, :92`); английские `type.rawValue` (`:212`) вместо RU и хардкод `"kcal"` (`:142`); пишет сырые точки даже при отказе фильтра. |
| **Workout History & Detail** | `Stepper/WorkoutHistoryView.swift` (`WorkoutHistoryView`, `WorkoutDetailView`) | `@Query WorkoutSession`, `SettingsStore` | **Рабочий + UX-баги:** тёмная тема (`:22`); `session.locations` не сортируется по `\.timestamp`; удаление в `WorkoutDetailView` (`:143`) не вызывает `dismiss()` (удаление HK/App Group добавляется в Wave 2). |
| **Routes / Clubs / Challenges** | `Stepper/HubViews.swift` (`RoutesAndChallengesHub` и 10 дочерних шитов) | `RouteManager` (in-memory моки) | **Чистый Mock Slop (достижим из вкладок 2 и 4!):** хардкод `"8,432"` / `"5.2"` / `"Золото"` (`:12`), `Int.random` (`:124`) и `Double.random` (`:238`) при каждом рендере, статические даты `["12"..."18"]` (`:229`), мёртвая кнопка `"Показать на карте"` (`:61`), устаревший `NavigationView` (`:208`). |
| **Legal Sheet** | `Stepper/LegalSheet.swift` (`LegalSheet`) | Локальные `.md` в `Bundle.main` или fallback URL | **Частично:** ищет `.md` в бандле (`:89`), но файлы лежат в `docs/` → всегда падает на URL/fallback. Принудительный `.preferredColorScheme(.dark)` (`:83`). |

### 2.1 Мёртвые legacy-файлы на удаление (`3 304` LOC, 7 файлов)

Все перечисленные файлы не вызываются из активного графа навигации, но **продолжают компилироваться в бинарник**:

| Файл | LOC | Содержимое |
|---|---:|---|
| `Stepper/stepbystepmain.swift` | `2 048` | Старый `MainScreenView`, 10 кибер-шитов, `SpeechManager` (перенести/исправить отдельно, если нужен голос) |
| `Stepper/SettingsView.swift` | `343` | Осиротевший экран настроек (содержит единственный `AppLanguage` picker!) |
| `Stepper/Views&Map.swift` | `302` | Старый `GPSTabView`, `StartRouteSheet`, `RouteCompletionSheet` |
| `Stepper/AICoreViews.swift` | `279` | `AICoreHubView`, `DigitalTwinView`, `OraclePredictionView`, `BioFuelView`, `BlackMarketView`, `NeuroHackView` + 6 поп-апов |
| `Stepper/LiveTrackingViews.swift` | `127` | Старые экраны трекинга |
| `Stepper/WeatherCyberSheet.swift` | `112` | Неиспользуемый шит погоды |
| `Stepper/LeagueViews.swift` | `93` | Старые экраны лиг |
| **Итого** | **`3 304`** | **Кандидаты на удаление в Milestone 2** (после переноса Language picker и проверки `triggerImpact()`/`SpeechManager`) |

---

## 3. Детальный разбор 3D-редизайна (`193e83d`)

### 3.1 Файлы `Stepper/Redesign/*` (`3 261` LOC)

| Файл | LOC | Роль |
|---|---:|---|
| `StepperDesignSystem.swift` | `320` | Палитра `StepperPalette` (Daylight `#F6F6F4` / OLED `#090B10`), `StepperCardModifier`, `TitaniumStepRingView`, `WayfinderCompassView` |
| `Stepper3DStudioView.swift` | `521` | `Sneaker3DView`, `MaxMascot3DView`, загрузка USDZ через `MDLAsset`, жесты вращения, рендер-луп |
| `TodayDashboardView.swift` | `438` | Tab 1 «Сегодня» (кольцо шагов, Max, 7-дневная полоса, метрики, AI-коуч, экспедиции) |
| `WalkGPSTabView.swift` | `298` | Tab 2 «Прогулка» (MapKit, спутник, статичный компас, пин «Макс» в 3D `SCNView`, старт тренировки) |
| `ProgressAnalyticsView.swift` | `384` | Tab 3 «Прогресс» (`Swift Charts` 7/30д, карточка походки с кроссовком и `Canvas`-волной) |
| `ProfileHubView.swift` | `593` | Tab 4 «Профиль» (аккаунт, Pro-баннер, пресеты целей, `WidgetsPreviewSheet`, legal, SIWA) |
| `StreakCalendarCurlSheet.swift` | `433` | Календарь серий с curl-анимацией + `DayHourlyBreakdownSheet` |
| `ExpeditionsIslandsSheet.swift` | `274` | 4 карточки-острова экспедиций (2D JPG + 3D tilt) |

### 3.2 Инвентаризация 3D и медиа-ассетов

| Файл | Размер (байт) | Размер (MiB) | Аудит / проблема |
|---|---:|---:|---|
| `Resources3D/stepper_sneaker_3d.usdz` | `3 742 547` | `3.57` | `.usdc` `267 KB` + **несжатый `2.52 MB` `Baked_Sneaker_Normal.png`** + `606 KB` Albedo + `263 KB` Rough |
| `Resources3D/stepper_max_3d.usdz` | `2 019 805` | `1.93` | Дублирует 7 текстур (`~964 KB`) и `.usdc`-меш (`~1.0 MB`) |
| `Resources3D/stepper_max_profile_thumbsup.usdz` | `2 014 350` | `1.92` | 100% дубликат тех же 7 текстур и геометрии |
| `Resources3D/stepper_max_progress_coach.usdz` | `2 014 364` | `1.92` | 100% дубликат тех же 7 текстур и геометрии |
| `Resources3D/stepper_max_walk_run.usdz` | `2 017 966` | `1.92` | 100% дубликат тех же 7 текстур и геометрии |
| **Итого USDZ (5 файлов)** | **`11 809 032`** | **`11.26`** | **`~7.7 MB` избыточных данных** (4× дубликат Max + PNG normal map) |
| `Assets.xcassets/IslandAlps.jpg` | `686 445` | `0.65` | `1152×864` 2D JPG (имитация 3D через `rotation3DEffect`) |
| `Assets.xcassets/IslandCamino.jpg` | `720 617` | `0.69` | `1152×864` 2D JPG |
| `Assets.xcassets/IslandIceland.jpg` | `604 383` | `0.58` | `1152×864` 2D JPG |
| `Assets.xcassets/IslandKyoto.jpg` | `630 866` | `0.60` | `1152×864` 2D JPG |
| **Итого острова (4 JPG)** | **`2 642 311`** | **`2.52`** | **3D-острова USDZ в проекте отсутствуют** |

### 3.3 Риски SceneKit (`Stepper3DStudioView.swift`)

1. **P0 — Render-thread crash:** `renderer(_:updateAtTime:)` (`:259, :417`) выполняется на фоновом потоке рендера SceneKit (CVDisplayLink/Metal), но сразу вызывает `MainActor.assumeIsolated { ... }` — риск `dispatch_assert_queue` падения на устройстве.
2. **P0 — Жёсткая нагрузка на GPU/батарею:** `60fps` непрерывный рендер, `multisampling4X`, `wantsHDR = true` (`:125-127, :140, :323-325, :338`). На вкладке 2 живой 4× MSAA `SCNView` крутится **внутри `MapKit Annotation`** (`WalkGPSTabView.swift:49`).
3. **Нет управления жизненным циклом:** отсутствуют `dismantleUIView`, `scene?.isPaused`, пауза по `scenePhase` и проверка `accessibilityReduceMotion`.
4. **Main-thread hitch & нет кэша:** синхронный `MDLAsset(url:)` + `asset.loadTextures()` в `makeUIView` (`:28-30`) — перечитывает 2–3.6 MB с диска при каждом открытии вкладки или шита.
5. **Пустой fallback:** если `loadScene(named:)` вернул `nil`, сцена остаётся пустой (`:157, :348`) без запасного SF Symbol / 2D-превью.
6. **Нормализация материалов (`:80-82`):** обнуляет `metalness` у любого материала с `metalness > 0.1`, стирая металлические детали (люверсы, отражающие вставки).

---

## 4. Аудит дизайн-системы, графиков, анимаций, Accessibility и De-Slop

### 4.1 Дизайн-система и конфликты тем

- **Раздвоение визуального стиля:** вкладки `Redesign/*` выполнены в светлом/OLED-стиле Kinetic Coral (`#FF5A2C`, `#F6F6F4` / `#090B10`), а `OnboardingAuthView`, `OnboardingMetricsView`, `PremiumPaywallScreen`, `RecordWorkoutView`, `WorkoutHistoryView`, `LegalSheet`, `HubViews` — в старом тёмном неон-киберпанке.
- **Сломанный Light Mode:**
  - `AICoachChatView.swift:66, 83, 119, 162` — `.foregroundStyle(.white)` на светлом фоне `#F6F6F4`.
  - `PermissionBanner.swift:77, 80` — белый текст поверх светлого полупрозрачного материала.
- **Токены:** `StepperPalette` (`StepperDesignSystem.swift:37`) хранит inline RGB вместо Asset Catalog (нет High Contrast вариантов). `AccentColor.colorset/Contents.json` пустой (системный синий там, где не прокинут `.tint`).

### 4.2 Графики (`Swift Charts`) и анимации

- `ProgressAnalyticsView.swift:140-194`: честный `BarMark` + `RuleMark`, `.chartXSelection`, `.accessibilityLabel`/`.accessibilityValue` (`:169-170`). Проблемы: `avgSteps` делит на все 7/30 дней включая пустые (`:61-65`); хардкод `Locale("ru_RU")` (`:46, :178`); двойной loop `TimelineView(.animation)` + `Sneaker3DView` (`:330`).
- `DayHourlyBreakdownSheet` (`StreakCalendarCurlSheet.swift:384-409`): нет empty state, выбора часа и VoiceOver-лейблов; хардкод `ru_RU` (`:35, :332`).
- `TitaniumStepRingView` (`StepperDesignSystem.swift:220`): `response: 0.95` (выше HIG ~0.5s) и `max(0.015, animatedProgress)` (рисует точку/дугу при `0` шагов).
- **Reduce Motion:** `0` проверок `accessibilityReduceMotion` во всём репозитории (при бесконечных левитации островов, шиммере paywall, пульсациях онбординга и `TimelineView`).

### 4.3 iPad и Accessibility

- **iPad:** `TARGETED_DEVICE_FAMILY = "1,2"` (`project.pbxproj:286, 328`), но `0` использований `NavigationSplitView`, `horizontalSizeClass` или readable-width колонки — растянутый iPhone-интерфейс. **Решение для v1.0:** перевести в `"1"` (iPhone-only).
- **Dynamic Type:** фиксированный `.system(size:)` повсеместно в `Redesign/*` (`0` `@Environment(\.dynamicTypeSize)` / `ViewThatFits`).
- **VoiceOver и hit-targets:** только `7` `accessibilityLabel` на `40` файлов. Кнопки `< 44pt`: `xmark` `~23pt` (`Stepper3DStudioView.swift:478`), pill темы `~28pt` (`TodayDashboardView.swift:69`), `36×36pt` (`WalkGPSTabView.swift:86`), `34×34pt` (`StreakCalendarCurlSheet.swift:207, 219`).
- **Тактильный отклик:** `SettingsStore.hapticsEnabled` нигде не проверяется в `triggerImpact()` (`stepbystepmain.swift:115`).

### 4.4 Локализация (`Localizable.xcstrings`)

- `sourceLanguage: en`, всего **`441` ключ** (на SSD `444`): **343 без EN (77.8%)** и **351 без RU (79.6%)** (засорено авто-экстракцией русских строк из legacy).
- Отсутствующие ключи: `paywall.error.noProduct` (`PremiumPaywallScreen.swift:170`) не существует в `193e83d`; `legal.fallback` (`LegalSheet.swift:96`) имеет только EN.
- **`0%` локализации** во всех 8 файлах `Redesign/*` (`3 261` LOC), плюс хардкод `Locale(identifier: "ru_RU")` в `TodayDashboardView.swift:315`, `ProgressAnalyticsView.swift:46, 178`, `StreakCalendarCurlSheet.swift:35, 332`.
- Смешение RU/EN в активном UI: `"MAP"/"SAT"` (`WalkGPSTabView.swift:95`), `"Walk"/"Run"/"Hike"/"Ride"` (`RecordWorkoutView.swift:212`) vs `"Ходьба"/"Бег"/"Хайк"/"Вело"` (`WalkGPSTabView.swift:270-273`), `"Challenges"/"Clubs"/"Routes"` (`HubViews.swift`).
- `SettingsStore.language` **не подключён** к `.environment(\.locale, ...)` и недоступен из `ProfileHubView`.

### 4.5 Результаты автоматического сканера `de-slop`

`de-slop/scripts/scan.mjs` → **249 находок, вердикт: `REVISE`**

| Правило | Находок | Распределение |
|---|---:|---|
| `[14]` Устаревший `.cornerRadius()` | `160` | В основном legacy: `AICoreViews` (41), `HubViews` (38), `stepbystepmain` (37), `Views&Map` (24), `WeatherCyberSheet` (15), `LeagueViews` (13), `LiveTrackingViews` (11) |
| `[15]` Мелкий шрифт `.system(size: 8...12)` | `86` | **49 в `Redesign/*`:** `ProfileHubView` (14), `ProgressAnalyticsView` (11), `TodayDashboardView` (10), `WalkGPSTabView` (4), `ExpeditionsIslandsSheet` (3), `Stepper3DStudioView` (3), `StreakCalendarCurlSheet` (3), `StepperDesignSystem` (1) — вплоть до `9pt` в `WayfinderCompassView:312` |
| `[13]` `UIScreen.main.bounds` | `3` | `AICoreViews.swift:61`, `LeagueViews.swift:85`, `stepbystepmain.swift:1659` |
