# Stepper — App Store Review, StoreKit 2, Privacy, CI/CD и ASO

> Чеклист рисков App Store Review для `com.borisdev.Stepper`, разбор StoreKit 2 / Paywall, приватности, сборки/CI и стартовая стратегия ASO (EN + RU) с дорожной картой `v1.0 → v1.2`.

---

## 1. Чеклист отказов App Review (`develop` @ `193e83d`)

| Guideline | Требование | Текущий статус в `Stepper` | Необходимый фикс до сабмита |
|---|---|---|---|
| **1.4.1 / 5.1.3** | Недопустимые мед-утверждения; приватность HealthKit | **FAIL** — `PremiumPaywallScreen.swift:218-237`: `"с точностью 99.9%"`, `"ИИ выявит проблемы с суставами до появления боли"`, `"КИНЕТИКА ПРОАНАЛИЗИРОВАНА"` | Удалить медицинские и недоказуемые обещания; добавить явный дисклеймер (не является мед-прибором); не отправлять HK-данные без нужды |
| **2.1** | Полнота приложения (без стабов и мёртвых кнопок) | **FAIL** — фейковый Google Sign-In (`OnboardingAuthView.swift:73-76, 192-218`), `0` гейтинга `isPremium`, фейковые `"аудио-подсказки"` на paywall, `WidgetsPreviewSheet` без виджетов, `HubViews.swift` с `Int.random`/`Double.random`, Firebase не слинкован | Убрать или реализовать Google Sign-In, реальный гейтинг Pro, скрыть/удалить `HubViews`-заглушки и `WidgetsPreviewSheet` до v1.1, слинковать Firebase SPM |
| **2.3.1 / 2.3.3 / 2.3.7** | Точные метаданные, реальные скриншоты, бренды | **FAIL** — `docs/app-store-connect.md:33-89` описывает «киберпанк-RPG, сон и пульс, кибер-клубы» и `.weekly/.monthly/.yearly` (`:141-143`); `Screenshots/1-9.png` размером `1206×2622` (`6.3"`), а нужен `6.9"`; `TARGETED_DEVICE_FAMILY = "1,2"` без iPad UI; RU keywords `107` UTF-8 байт | Переписать описание под актуальный UI; `TARGETED_DEVICE_FAMILY = "1"` (iPhone-only v1.0); снять 6 реальных `6.9"` скриншотов (`1260×2736` / `1320×2868`); держать `"Pixar"` / `"Apple Watch Ultra"` вне UI/метаданных |
| **3.1.2** | Прозрачность автопродляемых подписок и ссылки | **FAIL** — `PremiumPaywallScreen.swift:369, 373`: `"Директивы"` и `"Протокол"` — некликабельный `Text().underline()`; `:364` не указывает период и условия trial (бессмысленно для Lifetime); `:392` обещает push-уведомление на День 5 (нет `UNUserNotificationCenter`) и показывается для Lifetime; инверсия цен (`Lifetime $29.99 < Yearly $39.99`) | Сделать кликабельные Terms & Privacy; явно указать цену, период, длительность trial и автопродление; показывать timeline только для тарифов с trial и убрать обещание push без реализации; исправить цены |
| **4.8** | Требования Sign in with Apple | **FAIL** — рядом со сторонней кнопкой Google расположен фейковый Google flow; `GuestWarningView` `"Подключить"` (`:64-67`) пропускает авторизацию | Либо полноценный Google Sign-In через Firebase/OIDC, либо оставить только Sign in with Apple + честный гостевой режим |
| **5.1.1(v)** | Полноценное удаление аккаунта и отзыв токенов | **FAIL** — `AccountManager.swift:159-185` чистит только 4 ключа `UserDefaults`, ловит ошибки Firebase (`requiresRecentLogin`) и всё равно возвращает `true`; нет `revokeToken(withAuthorizationCode:)`; в `ProfileHubView.swift:315` нет предупреждения об удалении общего аккаунта экосистемы | Реализовать re-auth → `revokeToken` → `delete()`, не возвращать `true` при ошибке, чистить все `stepper_*`/`settings.*` ключи + `AICoachService.shared.transcript` + `EcosystemSyncManager.clearStepperEcosystemState()` (Wave 2) |
| **5.1.2** | Достоверность Privacy Policy и контактов | **FAIL** — на живых `https://borisserz.github.io/Stepper/` (HTTP `200`) остался текст `support@footsteper.app <em>(replace before App Store submission)</em>` (`docs/privacy-policy.md:4`, `docs/support.md:7`), упоминание Google Sign-In, `<!-- Setup Google Analytics -->`, и обещание Keychain при реальном хранении в `UserDefaults` | Заменить email на реальный адрес поддержки, синхронизировать текст политики с реальными SDK и хранилищем (Keychain), починить `LegalSheet.swift:89` (не находит `.md` в `Bundle.main`) |

---

## 2. StoreKit 2 и Paywall аудит

### 2.1 Продукты и критическая инверсия цен (`Stepper/Stepper.storekit`)

| Product ID | Тип | Текущая цена (`Stepper.storekit`) | Trial | Проблема |
|---|---|---|---|---|
| `com.borisdev.Stepper.premium.monthly` | Auto-renewable (`P1M`) | `$4.99` | `P1W` free | OK |
| `com.borisdev.Stepper.premium.yearly` | Auto-renewable (`P1Y`) | `$39.99` | `P1W` free | `PaywallPlanPresenter` (`:47`) хардкодит `"-33%"` вместо расчёта от реальных цен |
| `com.borisdev.Stepper.premium.lifetime` | Non-Consumable | **`$29.99`** | — | **P0: дешевле 1 года (`$39.99`)!** Рекомендовано `$79.99–$99.99` (или убрать на v1.0) |

> **Расхождение с документацией:** `docs/app-store-connect.md:141-143` всё ещё описывает `.weekly`/`.monthly`/`.yearly` без `.lifetime`, а `docs/storekit-setup.md:38-40` повторяет инверсию `$29.99 < $39.99`.

### 2.2 Инварианты и баги `SubscriptionManager.swift`

- `Transaction.updates` корректно запускается на старте приложения (`footstepeRRApp.swift:11`, `SubscriptionManager.swift:68`).
- **Инвариант `currentEntitlements`:** `Transaction.currentEntitlements` covers non-consumables, active or grace-period auto-renewable subscriptions, and non-renewing subscriptions; it does not include consumable purchase or delivery history.
- Для стандартных SwiftUI-paywall предпочтительны `SubscriptionStoreView` / `StoreView` / `ProductView` и `PurchaseAction` (прямой `product.purchase()` на `:99` допустим для кастомного потока).
- **Конкретные баги:**
  1. `SubscriptionManager.swift:104, 175` вызывает `transaction.finish()` **до** `refreshEntitlement()`.
  2. `SubscriptionManager.swift:143` пропускает явную проверку `transaction.revocationDate == nil`.
  3. `SubscriptionManager.swift:169-182` запускает listener на `@MainActor` (из-за `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`) и не отменяет его.
  4. `PremiumPaywallScreen.swift:181` тихо игнорирует `.pending` (Ask to Buy) без состояния ожидания одобрения.
  5. **0 гейтинга:** `subscriptions.isPremium` читается только в `ProfileHubView.swift:98, 118, 465`, `SettingsView.swift:130-171`, `PremiumPaywallScreen.swift:157` — оплата открывает только бейдж!

---

## 3. Privacy, Entitlements и Info.plist

- **`Stepper/PrivacyInfo.xcprivacy`:**
  - `NSPrivacyTracking = false`, `NSPrivacyTrackingDomains = []` (ATT prompt не требуется).
  - Required Reason APIs: `UserDefaults` — `CA92.1` (в Wave 2 добавляется **`1C8F.1`** для кросс-приложенческого `UserDefaults(suiteName:)` в App Groups); `FileTimestamp` — `C617.1`; `DiskSpace` — `E174.1`; `SystemBootTime` — `35F9.1`.
  - Проверить соответствие `CrashData` (`:98`) и `PerformanceData`/`Analytics` (`:21, :118`) реально подключённым SDK и App Privacy Nutrition Labels в App Store Connect (сейчас Analytics/Crashlytics не подключены).
- **`Stepper/Stepper.entitlements` (после Wave 2):**
  - `com.apple.developer.applesignin` (`Default`)
  - `com.apple.developer.healthkit` (`true`) + `com.apple.developer.healthkit.background-delivery` (`true`)
  - `com.apple.security.application-groups`: `group.com.borisdev.FootStepper` и `group.com.borisdev.WorkoutTracker`
- **`Info.plist` build settings (`project.pbxproj:258-269, 300-311`):**
  - `NSLocationAlwaysAndWhenInUseUsageDescription` + `UIBackgroundModes = location` сейчас не соответствуют коду (`Managers.swift:19` просит только `WhenInUse` и не ставит `allowsBackgroundLocationUpdates = true`) → включить фоновую запись в тренировках или убрать `Always`.
  - `NSMotionUsageDescription` — добавить `CMPedometer` fallback или убрать ключ.
  - **Дрейф бренда:** display name `footstepeR`, Bundle ID `com.borisdev.Stepper`, App Group `group.com.borisdev.FootStepper`, новый UI `Stepper`. Выбрать единый бренд до запуска.
- **Живые legal URL (проверены, HTTP `200`):** `https://borisserz.github.io/Stepper/` (`privacy-policy.html`, `terms-of-service.html`, `support.html`) — требуют чистки плейсхолдера и синхронизации с кодом.

---

## 4. Build, Packaging и CI/CD

| Параметр | Значение | Статус / действие |
|---|---|---|
| Xcode / SDK | Xcode `26.3` (`17C529`), Simulator `26.3.1` | Соответствует требованию Xcode 26+ (с 28.04.2026) |
| Deployment Target | `IPHONEOS_DEPLOYMENT_TARGET = 17.0` | OK |
| `TARGETED_DEVICE_FAMILY` | `"1,2"` (iPhone + iPad) | Перевести в **`"1"`** (iPhone-only v1.0) |
| `ITSAppUsesNonExemptEncryption` | `NO` | OK |
| `DEVELOPMENT_TEAM` | Не задан в `193e83d` | Устанавливается в `LSCCP92LMG` в Wave 2 |
| Вес ассетов | `Resources3D/` = `11.26` MiB (`5` USDZ), `Assets.xcassets/` ≈ `3.1` MiB | Заметно ниже cellular-лимита 200 MB (ODR не нужен); оптимизация `~7.7 MB` рекомендована |
| `AppIcon.appiconset` | Light/Dark `1024²` RGB (`hasAlpha: no`); Tinted `1024²` RGBA (`hasAlpha: yes`) | Проверить отсутствие нежелательной альфы у Tinted |
| `.github/workflows/ci.yml` | Выбирает Xcode 26.x; **0 тестов** | Добавить test-таргет + `xcodebuild test` в CI |
| `.swiftlint.yml` | `0` ошибок, `2` code warnings (`stepbystepmain.swift:138, 524`), 2 deprecated правила (`redundant_optional_initialization`, `operator_whitespace`), `35+` правил отключено | Постепенно возвращать правила после удаления legacy |
| `Notifications` / `Review` | Нет `UNUserNotificationCenter` и `SKStoreReviewController` | v1.1 (убрать неработающий тогл уведомлений до реализации) |
| Demo Account / Review Notes | Нет | Подготовить заметки для App Review (HealthKit, GPS, AI Coach) |

---

## 5. Пакет ASO (EN + RU) и план `v1.0 → v1.2`

**Категория:** `Health & Fitness` (Challenger tier)

| Поле | EN | Лимит / размер | RU | Лимит / размер |
|---|---|---|---|---|
| **Title** (`≤30` символов) | `Stepper: Walk & GPS Pedometer` | `29` симв. | `Stepper: Шагомер и GPS-трекер` | `29` симв. |
| **Subtitle** (`≤30` символов) | `Daily Steps, Routes & AI Coach` | `30` симв. | `Шаги, маршруты и ИИ-коуч` | `24` симв. |
| **Keywords** (`≤100` симв.; строгий запас `≤100` B UTF-8) | `fitness,run,hike,activity,calorie,distance,tracker,health,workout,streak,biomechanics,map,pace,km` | `97` симв. / `97` UTF-8 B | Строгий (`≤100 B`): `бег,ходьба,фитнес,калории,карта,темп,серия,цель,спорт` | `53` симв. / **`98` UTF-8 B** |
| **Keywords RU (если ASC проверяет символы)** | — | — | `фитнес,бег,ходьба,тренировка,калории,дистанция,здоровье,карта,темп,серия,цель,активность` | `88` симв. / `165` UTF-8 B (проверить лимит поля в ASC!) |

> *Примечание:* текущие RU keywords в `docs/app-store-connect.md:82` (`фитнес,бег,ходьба,шагомер,gps,трекер,ии,здоровье,тренировка`) занимают **107 UTF-8 байт** и превышают байтовый лимит.

### Сториборд 6 скриншотов `6.9"` (первые 3 дают ~90% конверсии)

1. **Today Dashboard:** кольцо шагов + 3D-маскот Max + серия дней (`"Каждый шаг — в цели"`).
2. **Live GPS Walk:** карта маршрута, живой темп, дистанция и калории (`"Точный GPS-трекинг маршрутов"`).
3. **Expeditions Progress:** карточки экспедиций (Alps / Camino / Iceland / Kyoto) с реальным прогрессом км.
4. **Progress & Gait:** графики `Swift Charts` 7/30 дней + метрики походки (только реальные данные HK).
5. **AI Coach Chat:** персональные советы по активности (только после подключения Vertex AI с квотами).
6. **Streak Calendar & Apple Health:** спиральный календарь + автоматическая синхронизация с Apple Health / экосистемой.

### Расширения `v1.1 → v1.2`

- **v1.1 — Live Activities & Widgets:**
  - `ActivityKit` + Dynamic Island (приоритет №1 для wow-эффекта): `ActivityAttributes` / `ActivityContent` (дистанция, темп, `timerInterval`), Lock Screen layout с `context.isStale`, Compact/Expanded/Minimal island, `NSSupportsLiveActivities = YES`.
  - `WidgetKit`: `.systemSmall` / `.systemMedium` цель шагов + `.accessoryCircular` / `.accessoryRectangular` (`Gauge`, `AppIntentTimelineProvider`), источник — `stepper_widget_snapshot_v1` из `group.com.borisdev.FootStepper` (уже публикуется в Wave 2!).
  - Короткое 15–30с muted App Preview видео.
- **v1.2 — Apple Watch & Ecosystem:** независимый `HKWorkoutSession` + `HKLiveWorkoutBuilder`, complications (`accessoryCircular` / `Corner` / `Rectangular`), `WCSession` sync.
