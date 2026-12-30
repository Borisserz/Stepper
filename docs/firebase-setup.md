# Firebase Setup & Isolation Guide — Stepper

Stepper runs inside the shared Firebase project **`serzhanovich-ecosystem-ce700`** alongside `WorkoutTracker`, `FoodTracker`, `FitRPG`, and `Yoga Coach`.

> **CRITICAL SAFETY RULE:** NEVER deploy Firestore security rules from the `Stepper` repository, and NEVER run a bare `firebase deploy` here.
> - `firebase.json` intentionally contains **ONLY** the isolated `"functions"` codebase `"stepper"` and **NO `"firestore"` key**.
> - Always deploy Stepper Cloud Functions strictly with `--only functions:stepper`.
> - Legacy standalone `docs/firestore.rules` has been removed so it can never be mistakenly deployed over sibling app rules on `serzhanovich-ecosystem-ce700`.

---

## 1. iOS SDK Packages (Swift Package Manager)

In Xcode, add `https://github.com/firebase/firebase-ios-sdk` (`>= 12.12.1`) and link these products to the `Stepper` target:

- `FirebaseAuth`
- `FirebaseFirestore`
- `FirebaseFunctions`
- `FirebaseAppCheck`
- `FirebaseCrashlytics`
- `FirebaseRemoteConfig`

Do **not** link `FirebaseAnalytics` or `FirebaseAI` (Stepper uses our own OpenRouter Cloud Function proxy with server-side fair-use quotas instead of direct client-billed Vertex AI).

---

## 2. Isolated Cloud Functions Codebase (`functions/`)

`firebase.json` defines a single isolated codebase `"stepper"` in `functions/`:

- **`stepperAiProxy`** (`onRequest` v2, `us-central1`, `256MiB`, `timeoutSeconds: 60`, `maxInstances: 10`, secret `OPENROUTER_API_KEY`):
  - Verifies **Firebase App Check** (`X-Firebase-AppCheck`, allowlisted to Stepper's iOS App ID) and **Firebase Auth ID Token** (`Authorization: Bearer <token>`, revocation-checked).
  - Enforces a transactional **daily fair-use quota** in `users/{uid}/stepper_ai_usage/{yyyy-MM-dd}` (default `20` messages/day for every user since Stepper is 100% Free; returns HTTP `429` with `retryAfter` UTC midnight if exceeded).
  - Validates message turns (`<= 12`), per-message length (`<= 1500` chars), optional user-consented `contextSummary` (`<= 1200` chars), and `locale` (`"en"` | `"ru"`).
  - Applies a strict non-medical system prompt (Apple Guideline 1.4.1).
  - Calls OpenRouter with `stream: true`, `max_tokens: 550`, primary `:free` models + automatic `deepseek/deepseek-chat` budget fallback, streaming SSE chunks back to the iOS client.
- **`stepperDeleteUserData`** (`onCall` v2, `us-central1`, `enforceAppCheck: true`):
  - Deletes **only** `users/{uid}/stepper_workouts/*` and `users/{uid}/stepper_ai_usage/*`.
  - **Never** deletes root `users/{uid}` or sibling collections (`WorkoutTracker`, `FoodTracker`, `FitRPG`, `Yoga Coach`).

### Local Verification (No Live Deploy)

```bash
cd functions
npm install
npm test
```

### Safe Deployment Command (Only When Explicitly Approved)

Stepper reuses the existing `OPENROUTER_API_KEY` secret in Google Cloud Secret Manager on `serzhanovich-ecosystem-ce700`.

```bash
firebase deploy --project serzhanovich-ecosystem-ce700 --only functions:stepper
```

Verify the CLI output lists **only** `stepper:stepperAiProxy` and `stepper:stepperDeleteUserData` and does **not** touch `foodtracker:*` or `default:*` functions.

---

## 3. Merging Additive Firestore Rules into Master Rules

Stepper stores cloud data in two strictly isolated per-user subcollections:

1. `users/{userId}/stepper_workouts/{sessionId}` — owner-only read/create/update/delete, strict UUID validation, field allowlist, numeric bounds, `encodedPolyline.size() <= 65536`, immutable `id` and `createdAt` on update.
2. `users/{userId}/stepper_ai_usage/{dayKey}` — owner-only read (`YYYY-MM-DD`), **`allow write: if false`** (server-side Admin SDK writes only).

### Merge Procedure

1. Open the shared ecosystem master `firestore.rules` for `serzhanovich-ecosystem-ce700` (maintained via the master rules workflow / Firebase Console Rules tab, ensuring `users/{userId}/{subcollection}/{document=**}` excludes `stepper_workouts` and `stepper_ai_usage`).
2. Copy the validator functions and `match` blocks from [`docs/firestore-master-merge-snippet.rules`](./firestore-master-merge-snippet.rules) immediately **before** the root default-deny rule (`match /{document=**} { allow read, write: if false; }`).
3. Confirm existing `WorkoutTracker`, `FoodTracker`, `FitRPG`, and `Yoga Coach` rules remain intact.
4. Test with the Firebase Rules Simulator and publish from the master rules workflow only during an approved release window.

---

## 4. App Check & Authentication Configuration

1. **Authentication:** Enable **Sign in with Apple** in Firebase Console → Authentication → Sign-in method. (Google Sign-In is not used by Stepper.)
2. **App Check:** Register `com.borisdev.Stepper` (`1:667537183554:ios:9b4de022c499d2bc786edb`) with **App Attest** for Release builds. For Simulator development, register the debug token printed by `AppCheckDebugProviderFactory` under App Check → Manage debug tokens.
3. **`GoogleService-Info.plist`:** Located at `Stepper/GoogleService-Info.plist` (`com.borisdev.Stepper`, `IS_ANALYTICS_ENABLED = False`, `IS_ADS_ENABLED = False`). Never commit service-account JSON keys or raw API keys to the repository.
