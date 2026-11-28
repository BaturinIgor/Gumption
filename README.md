# Gumption

An iOS app that helps people with ADHD **start** a task: one tap to get the first tiny step, a buddy beside you while you do it, and a timer you can see from the lock screen.

Not a planner. A start button.

## Status

Feature-complete for 1.0, waiting for accounts and a beta. See [release checklist](docs/release-checklist.md) for what's left.

## Product docs

- [Requirements (MVP 1.0)](docs/requirements.md)
- [Version plan](docs/roadmap.md)
- [Data safety requirements](docs/data-safety.md)
- [Release checklist](docs/release-checklist.md)
- [Privacy policy](docs/privacy.md)
- App Store metadata and screenshots: `docs/appstore/`

## Stack

- Swift, SwiftUI, iOS 17+
- SwiftData for local storage, synced to the user's private iCloud database (CloudKit)
- No account, no own sync server
- AI on device with Apple Intelligence (Foundation Models), templates as the offline fallback; no backend in 1.0
- StoreKit 2 for Gumption Plus, WidgetKit and ActivityKit for widgets and the Live Activity
- Google Analytics for Firebase (anonymous, opt-out, no task text), as in the other apps

Apple platforms only: iPhone first, then iPad, Apple Watch and Mac. No Android, no web.

## Build

Requires Xcode 27+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
xcodegen generate
xcodebuild test -project Gumption.xcodeproj -scheme Gumption \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' CODE_SIGNING_ALLOWED=NO
```

The `.xcodeproj` is generated from `project.yml` and is not committed.

Useful scripts:

- `tools/screenshots/make_all.sh [lang…]`: App Store screenshots for every language (simulator + composer)
- `python3 tools/i18n/merge.py`: merges `tools/i18n/translations/*.json` into the String Catalogs
- `swift tools/icon/make_icon.swift <appiconset>`: renders the app icon
- `tools/analytics/add_firebase_config.sh <bundle id>`: adds the Firebase config for App Store builds
- Launch with `-Screenshots <home|focus|detail|pick|stuck|week>` for sample data in memory
