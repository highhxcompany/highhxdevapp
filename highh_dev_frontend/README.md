# highh dev — mobile app

Flutter app with two zones:
- **Public**: home, services, portfolio, contact form — no login. Dark/light toggle.
- **Client portal**: admin-issued ID + password only, no self-signup. Multi-project support, live progress tracking, milestone approval, file downloads, in-app chat, invoicing, push notifications, feedback, biometric unlock, referral sharing.

## 0. Scaffold the Flutter project

This zip contains `lib/`, `pubspec.yaml`, and backend code — not the generated `android/` and `ios/` platform folders (those are machine-specific). Generate them first:

```
flutter create --org com.highhdev --project-name highh_dev_app .
```
Run this **inside** the unzipped `highh_dev_app` folder. It won't overwrite `lib/` or `pubspec.yaml`, only adds `android/`, `ios/`, etc.

## 1. Firebase setup

1. Create a Firebase project → enable **Firestore**, **Authentication (Email/Password)**, **Functions**, **Cloud Messaging**, **Storage**, **Crashlytics**.
2. `dart pub global activate flutterfire_cli`
3. `flutterfire configure --project=<your-project-id>` — regenerates `lib/firebase_options.dart` with real keys, and adds `google-services.json` / `GoogleService-Info.plist`.
4. `flutter pub get`
5. **App Check** (protects the public lead/contact forms from being spammed by scripts, not just the real app):
   - Firebase Console → App Check → register your Android app with **Play Integrity** and your iOS app with **App Attest**.
   - Still in App Check, go to the **APIs** tab and set **Enforce** for Cloud Firestore and Cloud Functions. Do this *after* you've tested a real build with App Check active — enforcing it too early can lock you out of your own testing if the app isn't correctly registered yet.
   - Debug builds use `AndroidProvider.debug` / `AppleProvider.debug` automatically (already wired in `main.dart`) — you don't need a real device/store build to keep developing locally.

## 2. App icon + splash screen

The highh dev logo (`assets/branding/app_icon.jpg`) is already wired into `pubspec.yaml`'s `flutter_launcher_icons` and `flutter_native_splash` config. Generate both:
```
flutter pub run flutter_launcher_icons
flutter pub run flutter_native_splash:create
```
This sets the real app icon (replacing Flutter's default) and a matching native launch screen — the dark background + logo shows natively before Flutter even starts, then hands off to the in-app `BrandedSplash` widget while auth state resolves, so there's no visual jump between OS splash and in-app loading.

## 3. Android manifest additions (for push notifications + biometrics)

In `android/app/src/main/AndroidManifest.xml`, inside `<manifest>`:
```xml
<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
<uses-permission android:name="android.permission.USE_BIOMETRIC"/>
<uses-permission android:name="android.permission.READ_MEDIA_IMAGES"/>
```
In `android/app/build.gradle`, make sure `minSdkVersion` is at least 23 (required by `local_auth`).

**For Crashlytics to actually report native-level crashes** (not just Dart-side ones), add the Crashlytics Gradle plugin:
- `android/build.gradle` (project-level), inside `dependencies`: `classpath 'com.google.firebase:firebase-crashlytics-gradle:3.0.2'`
- `android/app/build.gradle`, at the top: `apply plugin: 'com.google.firebase.crashlytics'`

## 4. Deploy backend

```
firebase deploy --only firestore:rules
firebase deploy --only storage
cd functions && npm install && cd ..
firebase deploy --only functions
```

Set your own admin claim once (via `firebase functions:shell` or a one-off Node script):
```js
admin.auth().setCustomUserClaims("<your-admin-uid>", { admin: true });
```

## 5. Deploy the chat backend

The in-app chat runs on [chat_backend](https://github.com/manish08k/chat_backend) — a separate self-hosted service (Node.js, WebSockets, Redis, PostgreSQL), not Firebase.

```
git clone https://github.com/manish08k/chat_backend
cd chat_backend
cp .env.example .env
docker compose up -d --build
```
Deploy it somewhere reachable from phones (a small VPS/cloud VM — not your laptop). Then:
1. Set `baseUrl` in `lib/config/chat_config.dart` to that host.
2. In `admin-cli/`, copy `.env.example` to `.env`, set `CHAT_BACKEND_URL` to the same host, then run `node index.js chat-bootstrap-admin` once.
3. In `functions/`, copy `.env.example` to `.env` and set `CHAT_BACKEND_URL` there too (same host) — the `getChatToken` Cloud Function needs it to log clients into chat_backend server-side. Redeploy functions after adding this (`firebase deploy --only functions`).

From then on, `admin-cli create-client` automatically registers each client on the chat server and creates a conversation between them and you — no manual chat setup per client. To actually chat with clients, open `admin-cli/chat-console/index.html` in a browser — a WhatsApp-style console (bubbles, typing indicators, read receipts) that talks directly to chat_backend.

## 6. Day-to-day management

Use `admin-cli/` instead of redeploying functions for routine work — creating clients, posting updates, uploading files, sending chat messages, setting invoices. See `admin-cli/README.md`.

## 7. Run the app

```
flutter run
```

## 8. Run the tests

```
flutter test
```
Covers the logic most likely to silently regress without anyone noticing: chat message reconciliation (no duplicate/stuck-"sending" bubbles), attachment JSON parsing (so a malformed or unexpected payload falls back to rendering as plain text instead of crashing), invoice pending-amount math, and milestone data round-tripping through Firestore's map format. These are plain Dart unit tests — no emulator or device needed.

## Feature map

| Feature | Where it lives |
|---|---|
| Push notifications | `firebase_messaging` in app, `onProjectUpdated` trigger in `functions/index.js` |
| File downloads | `admin-cli add-file` uploads to Storage, client reads via `FilesTab` |
| In-app chat | Real-time via [chat_backend](https://github.com/manish08k/chat_backend) (WebSocket + Redis + PostgreSQL). Client side: `LiveChatTab` — typing indicators, read receipts, date separators, pagination. Auth via `getChatToken` Cloud Function (client never holds the chat_backend password — see below). Admin side: `admin-cli/chat-console/index.html`, a standalone WhatsApp-style web console |
| Chat attachments | Client: tap the 📎 in chat to send a photo or document — uploads to Firebase Storage (`storage.rules` restricts each client to their own conversation's folder), then sends the file as a normal chat message (image thumbnails, file chips, tap to view/download). Admin: `admin-cli upload-attachment --clientId <uid> --path <file>` uploads and sends it the same way. chat_backend has no native attachment concept — this works by convention (a message whose content is recognizable JSON), documented in `lib/models/chat_message.dart` |
| Crash reporting | Firebase Crashlytics, wired in `main.dart` via `runZonedGuarded` + `FlutterError.onError` + `PlatformDispatcher.onError`. Off in debug builds |
| Retry on flaky connections | `lib/utils/retry_policy.dart` — exponential backoff, waits for connectivity first. Wraps milestone approval, feedback submission, and lead creation |
| App icon + splash | `assets/branding/app_icon.jpg`, generated via `flutter_launcher_icons` / `flutter_native_splash`; in-app `BrandedSplash` widget covers the Flutter-side loading gap |
| Invoicing | `admin-cli set-invoice` (paste a Razorpay/Stripe payment link), client sees `InvoiceTab` with Pay Now |
| Multiple projects | `clients.projectIds` array, `ProjectSelectorScreen` shown when a client has more than one |
| Milestone approval | Client taps Approve in `MilestoneTile` → `approveMilestone` Cloud Function (server-verified) |
| Feedback/testimonials | `FeedbackForm` shown once a project is `delivered`, `submitFeedback` publishes 4★+ reviews to `testimonials` |
| Biometric login | `local_auth` + `flutter_secure_storage`, offered after first login, gates `AuthGate` on relaunch |
| Dark/light toggle | `ThemeProvider`, toggle icon in both public and client app bars |
| App Check | `firebase_app_check` in `main.dart` — Play Integrity / App Attest, protects public lead/contact form writes from being spammed by scripts. Requires console setup (README step 1) |
| Referral code | Generated at account creation, shown/shared from the client dashboard |

## Notes on payments

This app does **not** embed the Razorpay/Stripe SDK directly — it opens a hosted payment link you create in your payment provider's dashboard. That keeps PCI/compliance scope on their side, not yours. If you later want native checkout instead of a browser handoff, that's a bigger addition (SDK integration + webhook handling to update `invoice.paidAmount` automatically).

## Production readiness — what's covered, what still needs you

Covered here:
- CI (`.github/workflows/flutter-ci.yml`) — Flutter job (analyze, format check, tests, and an actual debug APK build) + Node job (syntax-checks `functions/` and `admin-cli/`), on every push/PR
- Crash reporting, retry-on-flaky-connection for critical writes, App Check
- Client's chat_backend password is independently generated, not reused from their Firebase login password
- Lead processor: systemd service (auto-restart) + heartbeat healthcheck, instead of a script on a laptop

Still needs your action before this handles real client data and money:
- **Run it for real** — `flutter pub get && flutter analyze && flutter test` on your machine. Everything here was written and reviewed without a Flutter SDK available; treat that as a stronger-than-usual reason to check it yourself before trusting it.
- **Legal** — `PRIVACY_POLICY_TEMPLATE.md` and `TERMS_OF_SERVICE_TEMPLATE.md` are drafting starting points, not legal advice. Have an actual lawyer review them against wherever your clients are located before publishing.
- **Verify chat_backend's actual API** against `lib/config/chat_config.dart`, `functions/index.js`'s `getChatToken`, and `admin-cli/chat-console/index.html` — several field names were inferred from its README, not its source.
- **App store submission** — screenshots, store listing copy, and the privacy policy needs a real hosted URL (not just the template file) before either store will approve it.

Fixed since the last pass:
- **Client chat credentials are no longer stored where the client's app can read them.** The chat_backend password now lives in `clients/{uid}/private/credentials` — a Firestore subdocument `firestore.rules` blocks from ALL client access (read and write). The client gets a chat session by calling the `getChatToken` Cloud Function, which reads the credential server-side and returns only a short-lived token — the app never sees or stores the password. `admin-cli`'s `chat-status` command also redacts the password by default now (`--reveal-password` to show it).
