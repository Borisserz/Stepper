# Privacy Policy — Stepper

**Effective date:** 2026-12-29  
**Developer:** Boris Serzhanovich  
**Contact:** barys.serzhanovich@gmail.com

Stepper ("we", "us", "the app") is a 100% free iOS walking, running, and daily activity tracker. This Privacy Policy explains what data Stepper collects, how we use it, which services process it, and how you can delete your data at any time.

---

## 1. Data We Collect and Process

- **Account Information (optional):** When you choose **Sign in with Apple**, we receive the user identifier, name, and email address (or Apple private relay email) you authorize. You may also use Stepper in **Guest mode** without creating an account. Account session metadata is stored securely in the iOS Keychain.
- **Health & Fitness Data (only with your permission):** If you grant access to **Apple Health (HealthKit)** and **Motion & Fitness (Core Motion)**, Stepper reads step counts, distance, active energy burned, heart rate, walking metrics, and workout history, and writes workouts and routes you record in Stepper back to Apple Health.
- **Location Data (only with your permission):** Precise GPS coordinates are accessed only while you view the Walk map or actively record a GPS workout, solely to draw your route, calculate distance, pace, and elevation gain, and save the workout.
- **AI Coach Messages & Optional Voice Input:** When you send a message to the AI Coach, your message text is transmitted to our backend proxy to generate a response. If you tap the microphone button, audio is transcribed for that request and is **not** stored by Stepper after transcription.
- **Optional Activity Summary for AI Coach (Explicit Opt-In):** Per Apple App Store Guideline 5.1.3(i), Stepper sends an optional short summary of your recent activity (such as today's steps or distance) to the AI Coach **only if you explicitly opt in** inside the app. You can revoke this opt-in at any time in the AI Coach or Settings.
- **Crash Diagnostics & Remote Configuration:** Firebase Crashlytics collects anonymous crash logs and device state when the app crashes so we can fix bugs. Firebase Remote Config fetches non-personal feature flags and fair-use service configuration. Stepper does **not** use third-party advertising or behavioral analytics SDKs.

We do **not** collect financial/payment data (Stepper is 100% free), contacts, photos, or browsing history.

---

## 2. Apple Health (HealthKit) Commitment

- Data obtained from Apple Health (HealthKit) is used **solely** to provide health, fitness, and activity tracking functionality inside Stepper.
- We **never** sell HealthKit data, **never** use HealthKit data for advertising, marketing, or data brokerage, and **never** share HealthKit data with third parties for profiling.
- Health or activity summaries are never sent to the AI Coach unless you explicitly opt in to share a brief activity summary for coaching responses.

---

## 3. On-Device Ecosystem Sync (App Groups)

Stepper uses local iOS App Groups on your device:

- To power your Home Screen, Lock Screen, and Control Center widgets.
- To share an optional, on-device daily activity summary (steps, distance, workout calories) with sibling apps developed by Boris Serzhanovich (**FoodTracker** and **WorkoutTracker**) installed on the same device so your daily activity stays in sync without double-counting.

App Group data stays locally on your device and is cleared if you delete your Stepper data or uninstall the app.

---

## 4. Third-Party Services

Stepper relies on the following providers to deliver core features. All network traffic is encrypted in transit (TLS 1.2+):

- **Apple Sign in with Apple:** Privacy-preserving authentication (Apple user ID, optional name and email/relay).
- **Apple HealthKit, Core Motion & Apple MapKit:** On-device health storage, pedometer metrics, and map rendering.
- **Google Firebase (Authentication, Cloud Firestore, Cloud Functions, App Check, Crashlytics, Remote Config):**
  - Authentication and App Check (App Attest / DeviceCheck) verify legitimate requests and protect backend quotas.
  - Cloud Firestore stores your signed-in workout backups (`users/{uid}/stepper_workouts/*` as compressed route polylines) and server-managed daily AI Coach fair-use quota counters (`users/{uid}/stepper_ai_usage/*`).
  - Cloud Functions host the `stepperAiProxy` and `stepperDeleteUserData` endpoints.
  - Crashlytics collects crash diagnostics; Remote Config delivers non-personal app settings.
- **OpenRouter (via Firebase Cloud Functions proxy):** Processes your AI Coach chat prompts (and optional user-consented activity summary) strictly to generate coaching replies. No OpenRouter API keys are stored on your device.

We do **not** sell your personal data or track you across third-party apps or websites.

---

## 5. Data Retention and In-App Account Deletion

- Local workouts and preferences remain on your device until you delete them or uninstall Stepper.
- Cloud workout backups are retained while your account is active so you can restore your workouts on a new device.
- You can permanently delete your Stepper account and cloud data at any time inside the app via **Profile → Account & Legal → Delete Account**. This removes:
  - All Stepper cloud workouts (`stepper_workouts`) and AI fair-use usage counters (`stepper_ai_usage`) via our scoped cloud deletion function.
  - Your local SwiftData workouts, Keychain session data, preferences, AI chat history, and Stepper App Group entries.
  - Your shared Sign in with Apple / Firebase Auth account used across Serzhanovich ecosystem apps (**FoodTracker**, **WorkoutTracker**, **Yoga Coach**, **FitRPG**). Cloud data stored by those sibling apps is **never** deleted by Stepper's scoped cleanup, but deleting the shared login signs you out and removes access to that existing cloud data under the deleted account.
- Crash diagnostics in Firebase Crashlytics are automatically retained for up to 90 days.

---

## 6. Children's Privacy

Stepper is not directed at children under 13, and we do not knowingly collect personal data from children under 13. If you believe a child has provided personal data, contact **barys.serzhanovich@gmail.com** and we will promptly delete it.

---

## 7. International Data Transfers & Your Rights (GDPR / CCPA)

Cloud services (Firebase and OpenRouter) may process data in the United States and the European Union under their respective privacy and security safeguards. Depending on where you live (including the EU, UK, and California), you have the right to access, correct, export, restrict, or delete your personal data.

To exercise any privacy right or ask a question, email **barys.serzhanovich@gmail.com**. We respond within 30 days.

---

## 8. Security

- All network requests use TLS encryption.
- Authentication session data is stored in the iOS Keychain rather than plain preferences.
- Backend endpoints require both Firebase App Check attestation and Firebase Authentication tokens.
- Third-party AI API keys never ship inside the iOS app binary.

---

## 9. Changes to This Policy

We may update this Privacy Policy as Stepper evolves. Any changes will be posted here with an updated effective date, and material changes will be highlighted inside the app.

---

## 10. Contact

**Developer:** Boris Serzhanovich  
**Email:** barys.serzhanovich@gmail.com
