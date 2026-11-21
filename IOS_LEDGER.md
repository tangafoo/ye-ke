# iOS ledger

Things that must be added or verified before Ye Ke ships on iOS. Launch order is
**web + Android first**, so iOS items land here instead of blocking a build.
Newest first. Strike-through when done.

## Open

### Permissions & plist

| Item | Why | When |
|---|---|---|
| `NSPhotoLibraryUsageDescription` | Picking an avatar or a spot photo. App Store requires the key even when `requestFullMetadata: false`, where no prompt is shown. | With the photo feature |
| `NSCameraUsageDescription` | Camera already used by the FAB / live screen. Present. Verify wording covers both capture and streaming. | Present |
| `NSMicrophoneUsageDescription` | Live stream audio. Present. | Present |
| `NSLocationWhenInUseUsageDescription` | Map centre + live pin. Present. | Present |
| `UIBackgroundModes: remote-notification` | Nearby "someone went live" pings over APNs. | With push |
| ATS: dev API is `http://localhost:8080` | iOS blocks cleartext. Either `NSAllowsLocalNetworking` for dev only, or run the dev API on https. | Before first device run |

### Identity & accounts

| Item | Why | When |
|---|---|---|
| Sign in with Apple | Guideline 4.8: if Google sign-in is offered, Apple sign-in is required too. Needs the `com.apple.developer.applesignin` capability and a server-side `user_identities` row with `provider = 'apple'`. | With account linking |
| Keychain accessibility | `flutter_secure_storage` should use `first_unlock` (or `first_unlock_this_device`) so the anonymous token survives a reboot but is not synced to other devices. | Before first device run |
| Universal links (`applinks:`) + AASA file | Account recovery / magic-link style login returning to the app. | With account linking |

### Background work

| Item | Why | When |
|---|---|---|
| Background uploads | iOS suspends the app; long photo uploads die unless they run through a background `URLSession` (`background_downloader`). No Workmanager-equivalent guarantee. | With photo upload |
| Retry on next foreground | Whatever the queue can't finish in background resumes on launch — the outbox has to be durable, not in-memory. | With photo upload |

### Release

| Item | Why | When |
|---|---|---|
| `PrivacyInfo.xcprivacy` | Required privacy manifest: collected data types + required-reason APIs. App Store rejects without it. | Before submission |
| Guideline 1.2 (UGC) | Ledger pins, live streams and citizen photos need report / block / moderation paths before review will pass. | Before submission |
| HEIC check on device | PHPicker cannot select HEIC images on the iOS 14+ simulator (Apple issue 63426347). Test portrait photos on a real device. | With the photo feature |
| App review note for the law engine | Explain that statute text is retrieved and cited, not generated; "not legal advice" disclaimer must be visible. | Before submission |

## Done

_(none yet)_
