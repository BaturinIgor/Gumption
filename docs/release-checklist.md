# Release checklist: 1.0

What is done in code is ticked. The unticked items need the owner's accounts or a decision.

## 1. Apple Developer account (owner)

- [ ] Put the Team ID into `project.yml` → `settings.base.DEVELOPMENT_TEAM`, then `xcodegen generate`.
- [ ] Register identifiers (Xcode can do it automatically on first signed build):
  - App ID `app.gumption.Gumption`: iCloud (CloudKit), Push Notifications, App Groups.
  - App ID `app.gumption.Gumption.Widgets`: App Groups.
  - App Group `group.app.gumption.Gumption`.
  - iCloud container `iCloud.app.gumption.Gumption`.
- [ ] BEFORE the first TestFlight build: run a signed Debug build on an iPhone signed in to iCloud, create a task with steps and finish a session (this creates the schema in Development), then CloudKit Console → Deploy Schema Changes to Production. TestFlight and the App Store both use Production.

## 2. App Store Connect (owner)

- [ ] Paid Apps agreement, banking and tax forms (subscriptions don't load without them).
- [ ] New app: name "Gumption: ADHD Task Buddy", bundle ID `app.gumption.Gumption`, SKU `gumption`, primary category Productivity, secondary Health & Fitness.
- [ ] In-app purchases (IDs must match `PlusStore.swift` and `Gumption.storekit`):
  - Subscription group **Gumption Plus**:
    - `app.gumption.plus.yearly`: $39.99/year, introductory offer **1 week free** (new subscribers).
    - `app.gumption.plus.monthly`: $5.99/month, introductory offer **1 week free**.
  - Non-consumable `app.gumption.plus.lifetime`: $89.99.
  - Family Sharing off (turning it on cannot be undone). Add display names in the 20 languages (or at least en).
- [ ] App Privacy (nutrition label):
  - Data collected: **Product Interaction, Purchase History, Device ID, Coarse Location, Other Diagnostic Data**, used for **Analytics**, **not linked** to identity, **not used for tracking**.
  - Nothing else (task content stays in the user's iCloud and on device).
- [ ] Age rating: 4+. Content rights: no third-party content.
- [ ] Metadata and screenshots for every language: `docs/appstore/<lang>.json`; screenshots are generated into `docs/appstore/screenshots/<lang>/` by `tools/screenshots/make_all.sh` (1320×2868, the 6.9" size; App Store scales them for smaller iPhones; not committed, about 200 MB).
- [ ] App Review notes (suggested): "AI features use Apple Intelligence on device (Foundation Models). On devices without it, the app uses built-in step templates. Free tier: 3 AI breakdowns and 3 AI buddy sessions a day. Plus removes the limit. No login required."

## 3. Firebase / GA4 (owner)

- [ ] Firebase project → add iOS app with bundle ID `app.gumption.Gumption`, download `GoogleService-Info.plist` to `tools/analytics/GoogleService-Info.plist` (gitignored), or set CI secret `GOOGLE_SERVICE_INFO_PLIST`.
- [ ] Before an App Store build: `tools/analytics/add_firebase_config.sh app.gumption.Gumption && xcodegen generate`.
- [ ] GA4 → Admin → Custom definitions → User-scoped: **build_type** (required for DevDash), plus `plan`, `ai_status`, `app_language`, `first_seen_week`.
- [ ] GA4 → mark as key events: `focus_started`, `step_done`, `task_completed`, `purchase`.

## 4. Web and support (owner)

- [ ] Domain for the app (code uses `gumption.app`): host `docs/privacy.md` at `/privacy`, and a one-page site with a support link.
- [ ] Support mailbox. Replace `Support.email` in `Gumption/Services/Support.swift` if it differs.
- [ ] After the app record exists: set `Support.appStoreID` (enables "Rate Gumption" to open the review page).
- [ ] Check the name "Gumption" is free in the App Store and has no trademark conflicts in your main markets.

## 5. Quality gate (both)

- [x] 51+ unit tests: data safety, migrations V1→V2, palette contrast, picker, reminders, AI rules.
- [ ] Native-speaker review of the 19 translations (at least: de, es, fr, ja, pt-BR, ru). Notes from translation are in `tools/i18n/REVIEW.md`.
- [ ] Data-safety checks D1–D12 on real devices (`docs/data-safety.md`), including reinstall and two-device sync.
- [ ] StoreKit sandbox: buy each product, cancel, restore, let the trial reminder fire (sandbox weeks are minutes).
- [ ] Apple Intelligence device (iPhone 15 Pro or newer) and an older iPhone: breakdown and buddy both work.
- [ ] TestFlight beta, 2 weeks, 50–100 people, zero data-loss reports (release gate).

## Done in code for 1.0

- [x] Quick capture by text and voice (on-device speech), starter ideas on first launch
- [x] Pick for me by energy, 3 re-rolls
- [x] AI breakdown (Apple Intelligence, on device) with smaller/fewer toggle; templates offline in every language
- [x] Focus with ring timer from timestamps, buddy lines (AI or canned), +5 minutes, I'm stuck (AI split, smaller step, break, switch)
- [x] Live Activity and Dynamic Island with Done and Stuck; Next step and Quick add widgets; Lock Screen widgets; Control Center controls; Siri phrases
- [x] Gentle reminders (max 2 a day, none on a day you already focused), permission asked after the first session
- [x] Welcome back after 7+ days, old tasks moved to Later
- [x] Gumption Plus: monthly, yearly, lifetime, free week, honest paywall, trial reminder 2 days before, manage/cancel in one tap; data never locked
- [x] Review request after real use; feedback by mail with device info; analytics opt-out
- [x] Adaptive light/dark palette checked against WCAG AA, no red
- [x] Schema V2 with migration and test; App Group store; recovery screen instead of a crash
- [x] 20 languages (String Catalog with plurals), App Store metadata and screenshots per language
