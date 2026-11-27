# DE ledger

Everything Claude wrote into the repo (DE). Newest first. File → what it does.

## 2026-11-25 · Desktop wallpapers live

| File | Feature |
|---|---|
| `app/lib/services/wallpaper_service.dart` | Added `deskItems` (6 landscape `desk-*.webp`, brain first) plus `forPlatform(bool)`. `load`/`save`/`step` take `desktop:` and use a separate `yk_desk_wallpaper_index` key, so a desktop choice never clobbers the mobile one. Border per desk art: brain `mussandea`, cat `rotom`, glitchy star `oddish`, goldfish `stand`, new univ `door`, thermal fish `glow` |
| `app/lib/screens/profile_screen.dart` | Removed the desktop gate: both platforms now get the wallpaper, scrim+grain, hold-to-reveal tilt, and the Change wallpaper picker. Load/cycle/border use the platform's list and key. A saved desktop index is clamped when the window crosses the 600px cut-off so a web resize can't index the shorter mobile list |
| `app/test/wallpaper_service_test.dart` | 4 new tests: six desk art + borders, separate saved choices, six-way arrow wrap, stale desk index fallback |
| `PENDING_LEDGER.md` | Removed the completed "Desktop wallpapers — 4 needed" note |

`flutter analyze` clean, `flutter test` 28/28, `flutter build apk --debug` ✓.

## 2026-11-25 · Radar succinct/full

| File | Feature |
|---|---|
| `app/lib/screens/map_screen.dart` | Replaced open/closed with **succinct/full** (starts succinct). Succinct = one selected panel button (mantis or range/flower, tap toggles) + `Radar View` (16) + `0 police stories found` (10, placeholder) + a small, still-sweeping round radar at the right; its height is 1/4 of full (`screenH/12` vs `screenH/3`). Full keeps the 1/4 controls + 3/4 radar layout, with the selection carried over: range keeps the Range indicator and hides the mantis, mantis keeps the tab. The whole state swap is one synchronized `AnimatedContainer` height + `AnimatedSwitcher` slide/fade (300 ms), so no per-component choreography. `_PanelTab` collapsed to `_PanelChoice {stories, range}`; `_radar()` builds the same `RadarView` in both states so the sweep keeps running |

`flutter analyze` clean, `flutter test` 24/24, `flutter build apk --debug` ✓. Caught on a live `flutter run`: the first frame can report a zero viewport, so the mini radar's `height - 12` produced negative constraints — `succinctHeight` is now clamped to 64 px min. Verified on emulator: succinct shows the selected button + label + live mini radar; expanding keeps the selection (range shows the Range indicator, mantis hidden) and the sweep keeps running. Knobs: `_radarTransition`, the two `MediaQuery` height divisors, mini-radar inset (`height - 12`) and the 16/10 text sizes.

## 2026-11-25 · Keep the identity token out of backups

| File | Feature |
|---|---|
| `app/android/app/src/main/AndroidManifest.xml` | `<application>` now sets `allowBackup="false"`, `fullBackupContent="false"`, `dataExtractionRules="@xml/data_extraction_rules"`. The `yk_token` lives in SharedPreferences; a restore can bring back that ciphertext without its Android Keystore key, which is what produced the repeated `EncryptedSharedPreferences initialization failed … decryption failed` log. Also matches the design: wipe the app and the anonymous id is gone |
| `app/android/app/src/main/res/xml/data_extraction_rules.xml` | New: excludes `sharedpref` (`path="."`) from both `<cloud-backup>` and `<device-transfer>` — some OEM skins still do D2D transfers even with `allowBackup="false"` |

`flutter analyze` clean, `flutter test` 24/24, `flutter build apk --debug` ✓. Merged manifest verified to carry all three attributes. The stale Tink keysets already on a device still need a one-time `adb shell pm clear com.byakugan.byakugan` (user-run) to stop the log.

## 2026-11-25 · Reveal opacity 10% → 20%

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Held-wallpaper content opacity raised from 0.1 to 0.2 so components stay legible while the wallpaper is revealed |

`flutter analyze` clean, `flutter test` 24/24.

## 2026-11-25 · Avatar expand inside the card

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Long-pressing the part of the avatar overlapping the rotom card didn't expand — the card's content owns that hit, so the full-screen wallpaper detector couldn't win the gesture arena there. `_Avatar` has its own `onLongPress`/`End`/`Cancel` again, wired to the same idempotent `_startAvatarReveal`/`_endAvatarReveal`. The wallpaper detector's rect check stays as the fallback for the overhanging part; whichever recognizer wins, the guards (`_avatarRevealEntry != null`) prevent a double overlay |

`flutter analyze` clean, `flutter test` 24/24.

## 2026-11-25 · Exposure root cause found

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | The wallpaper kept exposing background because the **inner `Stack` defaulted to `Clip.hardEdge`** — it trimmed the overscanned `Positioned` child back to screen size *before* `Transform.translate` moved it, so translation uncovered the edge. Set `clipBehavior: Clip.none` on that Stack so the bleed survives; the outer `ClipRect` now does the only trimming, after movement. Travel restored to 20/15 px (bleed 48/36 still dominates) |

`flutter analyze` clean, `flutter test` 24/24. Rule for future edits: never let a `Stack` between the bleed and the transform clip.

## 2026-11-25 · Gentler travel + contrast wash

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Eye travel reduced 32/24 → **12/9 px** (bleed stays 48/36, so coverage margin is now generous). Added a second tint above the wallpaper — `YeKe.night` at 10% over the existing `black26`, with the grain on top of both. The whole tint+grain stack is now inside one `AnimatedOpacity` that clears on hold, so the revealed wallpaper gets its contrast back |

`flutter analyze` clean, `flutter test` 24/24. Travel knob: `moveX/moveY`.

## 2026-11-24 · Mona Lisa tilt, final combo

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Tilt re-implemented combining the lessons: eased `AnimationController`/`Interval`/`Tween` retargeting (smoothness), relative-to-hold-start delta (follows cursor), **pure `Transform.translate`** (the eye look — no rotation/perspective that shifts edges), and an overscanned image (`bleedX 48 / bleedY 36` > travel `32 / 24`) inside a `ClipRect` so nothing behind is ever exposed. Image + cross-fade are the prebuilt `child`; only the `Transform` rebuilds. Rotation/scale approaches retired for good |

`flutter analyze` clean, `flutter test` 24/24. Knobs: `moveX/moveY` (travel), `bleedX/bleedY` (must stay ≥ travel), `_tiltDuration` + `Interval` (feel).

## 2026-11-24 · Tilt restart + Profile tab

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Tilt reset to the earlier eased feel: `AnimationController` (180 ms) + `Interval(0.12, 1.0, easeOut)` + `Tween<Offset>` retargeted from the current value, with `AnimatedBuilder` driving `Matrix4.rotateX/rotateY` at 0.10. The exposed-edge fix is a 3% overscan via `scaleByDouble(1.03, 1.03, 1, 1)` before rotation — the rotation only shrinks edges ~1%, so the background stays covered without a second wallpaper or perspective growth. Notifier and ClipRect/bleed approach removed |
| `app/lib/widgets/bottom_bar.dart` | Third tab label `User` → `Profile` (badge selection updated to match) |

`flutter analyze` clean, `flutter test` 24/24. Knobs: `_tiltDuration`/`Interval` for feel, `0.10` for angle, `1.03` for coverage margin.

## 2026-11-24 · Leaner tilt + gesture routing + chrome tweaks

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Tilt refactor: scrapped the AnimationController/CurvedAnimation/Tween retargeting (chase-lag, per-frame Size lookup) for a bare `ValueNotifier<Offset>`. Only a `Transform` rebuilds per frame; the overscanned image + `AnimatedSwitcher` are prebuilt `child`. Perspective/rotation removed — pure `Transform.translate`, so no edge exposure. Gesture conflict fixed: avatar and wallpaper shared competing long-press detectors; now one full-screen detector decides by hit-testing the avatar's rect and routes to avatar-expand or wallpaper-reveal; `_holdIsAvatar` tracks which one to dismiss |
| `app/lib/theme/ye_ke.dart` | Added `abyss` (`#12161B`), darker than `bg1`, for the area behind the home indicator |
| `app/lib/widgets/bottom_bar.dart` | Outer inset container uses `YeKe.abyss`; the bar itself stays `bg1` |
| `app/lib/screens/map_screen.dart` | Brisbane city switcher + current-location button moved from `bottom: 72` to `96 + viewPadding.bottom` so they clear the nav bar and its indicator |

`flutter analyze` clean, `flutter test` 24/24. Knobs: `bleedX/bleedY` (48/36) and the 32/24 px translate in `_wallpaperBackground`.

## 2026-11-24 · Bottom bar home-indicator padding

| File | Feature |
|---|---|
| `app/lib/widgets/bottom_bar.dart` | Wrapped the bar in an outer `Container(color: YeKe.bg1, padding: EdgeInsets.only(bottom: MediaQuery.viewPaddingOf(context).bottom))` so the labels clear the home indicator / gesture area with no background gap. Insets are 0 on devices without one |

`flutter analyze` clean, `flutter test` 24/24.

## 2026-11-24 · Wallpaper eye tracking

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Replaced the rotate-based wallpaper tilt with pupil-style tracking: the image is overscanned by 26 px horizontally / 18 px vertically, then translated within a `ClipRect` by `tilt * travel` — the overscan covers the full travel range, so no edge can ever be exposed. Cross-fade between wallpapers kept via `AnimatedSwitcher`. Tween tightened 100 → 70 ms and its `Interval` delay removed entirely — tracks the pointer with no lead-in. Knobs: `travelX/travelY` and `_tiltDuration` |

`flutter analyze` clean, `flutter test` 24/24.

## 2026-11-24 · Single-avatar reveal + uniform tab icons

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Reveal now reads as one avatar: the source card avatar is wrapped in `FadeTransition(opacity: ReverseAnimation(_avatarRevealCtl))` so it fades out as the overlay copy grows and fades back in on release. Rect interpolation curve switched `easeOut` → `easeIn` |
| `app/lib/widgets/bottom_bar.dart` | Chat and Map icons standardised on the avatar badge's fixed 40×40 box (`SizedBox` + `BoxFit.contain`), no clip — same reliable sizing, their own `item.icon` assets |

`flutter analyze` clean, `flutter test` 24/24.

## 2026-11-24 · Tab avatar circle, measured

| File | Feature |
|---|---|
| `app/lib/widgets/bottom_bar.dart` | Diagnostic widget test found the real cause: `ClipOval` rendered at `Size(44, 30)` — the `Padding(all: 6)` inside the slot's `Flexible` clamped the available height to 30, so `SizedBox(height: 44)` was forced short. Badge now skips that padding (only plain icons keep it) |
| `app/lib/widgets/avatar_badge.dart` | `_faceSize` 44 → 40 so it fits the slot's 42 px max height cleanly. Verified with a throwaway widget test: `clip size = Size(40.0, 40.0)`, then deleted the test |

`flutter analyze` clean, `flutter test` 24/24.

## 2026-11-24 · Reveal expands + soft scrim

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | The reveal layer was a plain StatelessWidget that read `animation.value` once — nothing rebuilt it, so the avatar never grew. Wrapped its build in `AnimatedBuilder` so the controller ticks actually re-lerp the rect. Scrim changed from solid black to `blurMd` + black at 70% alpha (still wrapped in `FadeTransition`) |
| `app/test/wallpaper_service_test.dart` | Star border assertion updated to the author's `YeKe.astroboy` |
| earlier this turn: `app/lib/widgets/bottom_bar.dart` | `Expanded` is tight in *height* in a Column and was squeezing the 44 px badge into an oval (the "bottom padding" look); switched to `Flexible(fit: FlexFit.loose)` |
| earlier this turn: `app/lib/screens/profile_screen.dart` | Saved panel border is now two nested 2 px lines with a 4 px gap — there's no double-border preset in `BoxDecoration`; both lines animate with `_borderFade` |

`flutter analyze` clean, `flutter test` 24/24.

## 2026-11-24 · Avatar hold-to-view + real circle

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Hold the profile avatar to open an Instagram-style viewer: a full-screen black `FadeTransition` scrim plus the avatar's rect interpolated (`Rect.lerp`, easeOut) from its card position to a centred square with 24 px horizontal padding. Implemented as an `OverlayEntry` with `IgnorePointer`, so the long-press gesture stays with the original avatar; release/cancel reverses and removes the layer. Guarded against a new hold starting during the reverse. `_Avatar` gained long-press callbacks |
| `app/lib/widgets/bottom_bar.dart` | The tab avatar was an **oval**, not a circle: `Expanded` hands down a tight width, overriding the badge's 44 px `SizedBox`. Wrapped the badge in `Center` so it gets loose constraints and stays square |
| `app/test/wallpaper_service_test.dart` | Star border assertion updated to the author's `YeKe.mussandea` (was `glass`) |

`flutter analyze` clean, `flutter test` 24/24.

## 2026-11-24 · Sharper tilt + text/colour polish

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Tilt tween tightened: `_tiltDuration` 180 → 100 ms and the lead-in `Interval(0.12, …)` → `Interval(0.04, …)` — ~4 ms delay then a quick easeOut settle, so the wallpaper tracks the thumb promptly. Identity label styles changed from `YeKe.sub` (`0x99EAF0FF`, 60% alpha — read grey on orange) to `YeKe.white`. Card background restructured so `BackdropFilter`/shadow live in a `Positioned.fill` sibling and the text sits outside that subtree — no opacity/filter on the labels |
| `app/lib/widgets/avatar_badge.dart` | One `ClipOval` now wraps the whole badge (44 px `SizedBox`), so neither the purple asset nor the photo face can render square; both use `cover` (crop, not stretch) |
| `app/lib/widgets/bottom_bar.dart` | Camera lift height -0.16 → -0.128 (another 20% down) and the leading break 2.5 s → 4 s |

`flutter analyze` clean, `flutter test` 24/24. Tilt knobs now `_tiltDuration` (100 ms) and `Interval(0.04, …)`.

## 2026-11-24 · Camera hold + circular tab avatar

| File | Feature |
|---|---|
| `app/lib/widgets/bottom_bar.dart` | Lift height reduced 20% (`_tilt` -0.20 → -0.16). Active window split into lift 300 ms → hold 600 ms → fall 900 ms (1.8 s total), so it stays at the taller pose before gravity. Breaks unchanged (2.5 s / 10 s) |
| `app/lib/widgets/avatar_badge.dart` | `ClipOval` had no bounded square — the intrinsic portrait image overflowed and the oval was cropped into a rounded rect. Both faces now sit in a 44 px `SizedBox`; the network image uses `cover` (crops, doesn't stretch) so the circle is full and round |

`flutter analyze` clean, `flutter test` 24/24.

## 2026-11-24 · Camera no-jump start + avatar contain

| File | Feature |
|---|---|
| `app/lib/widgets/bottom_bar.dart` | The camera held the aslant pose during the 2.5 s break, so the first active frame jumped from level to -0.20 rad. Now it rests at 0 and the active window lifts into the tilt with `easeOut` over its first 25%, then gravity-drops with `easeIn` plus the tiny bump — continuous at both ends and across loop restart. Pivot stays bottom-left |
| `app/lib/widgets/avatar_badge.dart` | Avatar face `BoxFit.cover` → `contain`, so the tab picture isn't stretched |

`flutter analyze` clean, `flutter test` 24/24.

## 2026-11-24 · Dropdown button corner clip

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | `_action` Material now has `borderRadius: 8` + `clipBehavior: Clip.antiAlias`, and the `InkWell` gets the same radius — the square Material fill was showing outside the author's rounded button decorations |

`flutter analyze` clean, `flutter test` 24/24.

## 2026-11-24 · Dropdown placement logic

| File | Feature |
|---|---|
| `app/lib/widgets/anchored_dropdown.dart` | Added real placement logic: measures the anchor via a `GlobalKey`/`RenderBox` (a `LeaderLayer` has position but no `size`), clamps the 280 px menu inside a 16 px screen margin, converts the clamped edge back into a `CompositedTransformFollower` offset, and recomputes `arrowX` so the arrow still points at the avatar when the menu shifts. Content is a fixed `SizedBox(width: menuWidth)` so nothing flows off-screen. The frost is still clipped to the dropdown — that clip is what prevents the full-screen blur; the dropdown itself is never cut |

`flutter analyze` clean, `flutter test` 24/24. Note: `LeaderLayer.size` doesn't exist — hence the GlobalKey measurement.

## 2026-11-24 · Anchored dropdown replaces the sheet

| File | Feature |
|---|---|
| `app/lib/widgets/anchored_dropdown.dart` | New reusable `showAnchoredDropdown<T>`: `showGeneralDialog` + near-transparent barrier, positioned with `CompositedTransformFollower` under a `LayerLink`. Frost is wrapped in `ClipRRect` — an unclipped `BackdropFilter` was the full-screen overlay bug. Includes an up-pointing arrow tail so it reads as growing out of the anchor. Same amber-20% + `blurMd` surface as the old sheet |
| `app/lib/screens/profile_screen.dart` | Dropped `showModalBottomSheet`; avatar is wrapped in `CompositedTransformTarget(link: _avatarLink)` and the Change/Delete actions now come from the anchored dropdown. Buttons unchanged |
| `app/lib/widgets/bottom_bar.dart` | Camera motion replaced: right 1.2 s → hold 0.6 s → back left 1.2 s within the 3 s active window (14 s cycle). Straight linear segments, no sine arc, no rotateX nod; a 6 px translate + 0.06 rad tilt |

The map marker bubble still uses its own `MarkerLayer` modal; `showAnchoredDropdown` is the shared component if that gets ported later. `flutter analyze` clean, `flutter test` 24/24.

## 2026-11-24 · Avatar sheet restyle + camera nod

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Avatar actions sheet restyled: background is `YeKe.stand` at 20% with a `BackdropFilter(YeKeFilters.blurMd)`; the two options are centred hard-edged blocks — Change Avatar solid `YeKe.stand`, Delete white with a 2 px `YeKe.rotom` border and red Chelsea text. `ListTile`s replaced by `Material`/`InkWell`/`Container` so the blocks have ink response; tap context passed into the helper rather than stored on the StatelessWidget |
| `app/lib/widgets/bottom_bar.dart` | `CameraButton` is now stateful with a 14 s repeating controller: 3 s rest → 3 s nod → 8 s rest. The nod is `sin(πu)` over the active window, applied as a 3 px downward translate plus a `rotateX(0.14)` squash (no perspective, so no edge growth). Animation wraps the image *slot*, so swapping the asset later keeps the motion. |

`flutter analyze` clean, `flutter test` 24/24. Knobs: `_nodCycle` (14 s) and the `3`/`3` active window; amplitude `0.14`/`3`.

## 2026-11-24 · Brain sway on chat

| File | Feature |
|---|---|
| `app/lib/screens/chat_screen.dart` | Added an 11 s repeating `AnimationController`. The brain image sways for the first 3 s using `-sin(t·2π)` — left arc then right, ±0.045 rad on top of the existing -0.06 tilt and only ±2 px of x drift. For the remaining 8 s `t` clamps to 1 and the wave lands at zero, so the brain is genuinely still. `AnimatedBuilder` keeps the `Image.asset` as a prebuilt child; controller disposed with the State |

`flutter analyze` clean, `flutter test` 24/24. Knobs: `_swayCycle` (11 s) and `_swayActive` (3 s); amplitude is the `0.045` / `2` constants in the builder.

## 2026-11-24 · Eased border colour

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Saved panel's inner `Container` → `AnimatedContainer(duration: _borderFade = 400 ms, curve: Curves.easeIn)`, so after the delay the border colour interpolates instead of snapping. The author bumped `_borderDelay` to 2000 ms in the working tree — preserved |

`flutter analyze` clean, `flutter test` 24/24. Knobs: `_borderDelay` (wait, now 2 s) and `_borderFade` (400 ms ease-in).

## 2026-11-24 · Delayed Saved border on wallpaper change

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Saved border now uses `_savedBorder` state instead of deriving straight from `_wallpaperIndex`. `_cycleWallpaper` schedules a 500 ms `Timer` that applies the new wallpaper's colour; rapid taps cancel the pending timer so only the last choice lands. A restored choice on launch applies its border immediately (no transition). Timer cancelled in `dispose` |

`flutter analyze` clean, `flutter test` 24/24. Knob: `_borderDelay` (500 ms).

## 2026-11-24 · One shared grain for the radar panel

| File | Feature |
|---|---|
| `app/lib/screens/map_screen.dart` | The header's own `GrainOverlay` crammed 3200 speckles into a ~24 px strip and looked like mottled noise. Replaced header + frame with a single `Stack(fit: expand)` over one cement `ColoredBox` and one `GrainOverlay`; the header and night-blue card are now transparent children of that shared surface. Grain density matches the frame, the label is clean, and the card still has none of its own |

`dart format`, `flutter analyze`, `flutter test` (24) clean.

## 2026-11-24 · Grain on chat/radar + slower flip

| File | Feature |
|---|---|
| `app/lib/screens/chat_screen.dart` | Added a `Stack` between the gradient `Container` and `SafeArea` with `Positioned.fill(GrainOverlay())`, so the grain sits on the gradient **behind** the input bar and brain art — they stay clean |
| `app/lib/screens/map_screen.dart` | Grain added to both cement surfaces in the radar panel: the `Scanner 1.0 ACAB` header and the cement frame around the card. In each case a `Stack` puts `GrainOverlay` below the content; the night-blue radar card itself has no grain, per the author |
| `app/lib/widgets/avatar_badge.dart` | Flip 500 ms → **1000 ms** (50% slower) and curve changed from `easeInOut` to `easeOut`, keeping the ~50 ms lead-in from `Interval(0.1, 1.0, …)` |

The map edit briefly broke the brace structure (lost the outer panel closers while splicing); rewritten the whole radar `Expanded` block and restored the seven outer closers. `dart format`, `flutter analyze` and `flutter test` (24) all clean again.

## 2026-11-24 · Eased tilt + eased tab flip

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Tilt is no longer a raw `ValueNotifier`: `_setTilt` retargets a `Tween<Offset>` from the **current** eased value on every pointer move, so fast swipes trail smoothly instead of snapping. `AnimationController` (180 ms) + `CurvedAnimation(Interval(0.12, 1.0, easeOut))` gives a ~20 ms lead-in then a settle. `AnimatedBuilder` drives only the `Transform`; the image stays the prebuilt `child`. Amplitude kept at the author's 0.10, no perspective. Controller disposed with the State; State now uses `TickerProviderStateMixin` |
| `app/lib/widgets/avatar_badge.dart` | Flip uses the same feel: `CurvedAnimation(Interval(0.1, 1.0, easeInOut))` on the existing controller, so the coin has a beat before it turns and eases through the halfway point instead of snapping |

`flutter analyze` clean, `flutter test` 24/24. Knobs: `_tiltDuration`/`Interval(0.12, …)` for the tilt, `AvatarBadge.flipDuration`/`Interval(0.1, …)` for the flip.

## 2026-11-24 · Wallpapers carry their chrome

| File | Feature |
|---|---|
| `app/lib/services/wallpaper_service.dart` | Replaced the plain `assets` string list with `items`: a `Wallpaper(asset, border)` per background — brick→`YeKe.leather`, city→`YeKe.stand`, sirens→`YeKe.door`, star→`YeKe.glass`. `load()`/`step()` now use `items.length`; the stored index is unchanged |
| `app/lib/screens/profile_screen.dart` | Background and pill-circle images read `items[index].asset`; the Saved panel's 5 px border reads `items[index].border`, so the edge swaps with the wallpaper |
| `app/test/wallpaper_service_test.dart` | Tests moved to `items`; new test pins the four border mappings |

Heads-up: `YeKe.glass` is `Color(0x14FFFFFF)` (8% white), so the star border will be very faint on the frosted panel — that's the literal mapping requested, easy to swap if it reads as invisible on device. `flutter analyze` clean, `flutter test` 24/24.

## 2026-11-24 · Avatar tab flip, anon split, tilt revert

| File | Feature |
|---|---|
| `app/lib/api/avatar_client.dart` | `displayLabel` (one joined string) replaced by `isLinked` + `handleLabel`, so anon tag and name are separate data |
| `app/test/avatar_client_test.dart` | Assertions updated to the new parts |
| `app/lib/screens/profile_screen.dart` | Identity is now two independent `Text`s with `_identityTagStyle` / `_anonNameStyle`: linked → `@handle`; unlinked → `ANONYMOUS` **and** the minted name together (never the bare tag when the name is empty). Publishes the avatar URL to `AvatarState` after load/upload/delete. Also reverted the wallpaper tilt to pure `rotateX/rotateY` at ±0.05 — no perspective divide, no second wallpaper copy — while keeping the finger-relative `onLongPressStart` anchor |
| `app/lib/services/avatar_state.dart` | New app-wide local signal: `ValueNotifier<String?> url` + `set()`. Chosen over one-shot `Notification` because it holds current state across rebuilds; over `EventBus`/Riverpod because the repo has no such dependency |
| `app/lib/widgets/avatar_badge.dart` | New User-tab icon: purple asset until an avatar exists, then every 10 s a `rotateY` coin flip (0→π, back pre-rotated) to the avatar, 10 s hold, flip back. `Timer.periodic` + `AnimationController.forward/reverse`; `AnimatedBuilder` scoped so only the badge rebuilds. No perspective divide — squash flip, no edge growth |
| `app/lib/widgets/bottom_bar.dart` | `_MenuSlot` gains an optional `badge`; the User item uses `AvatarBadge` |

CR basis (searches empty, primary docs used): `ValueListenableBuilder` docs — stays synced with a `ValueListenable`, pre-built `child` avoids rebuilds; `NotificationListener` docs — notifications bubble up but carry no state; `flip_card` 0.7.0 exists with `FlipDirection.HORIZONTAL`/`autoFlipDuration`, but adding a package for one flip was rejected in favour of the same `Matrix4` approach used by the tilt. `flutter analyze` clean, `flutter test` 23/23.

## 2026-11-24 · Tilt anchor fix + Saved spacing

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | The hold tilt was measured from **screen centre**, so the first `onLongPressMoveUpdate` jumped straight to a large offset (the "tilts upwards before reacting" effect). Replaced `onLongPress` with `onLongPressStart` to anchor `_tiltOrigin` at the finger when the hold is recognised; move updates now measure displacement from that anchor, so tilt starts at zero and follows the thumb. Origin is cleared in `_endReveal`. Also added `SizedBox(height: 4)` under the `Saved` highlighter for bottom spacing (author's `Padding(h/v)` on both labels preserved) |

`flutter analyze` clean, `flutter test` 23/23. Sign convention unchanged — if the tilt still reads inverted to the author, flip the `rotateX`/`rotateY` signs in `_wallpaperBackground()`.

## 2026-11-24 · Stronger perspective, cheap fallback

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Turned the hold tilt up from `setEntry(3,2,0.0006)`/±0.05 rad to **`0.002`/±0.12 rad** (~±7°) so the near edge visibly grows and the far edge pulls in — real perspective, still no `scale()`. To stop the far edge exposing a dark band, an untilted copy of the wallpaper sits underneath in a `Stack(fit: expand)` — decoded at `cacheWidth: 32`, so the fallback costs ~nothing and only shows as a smeared sliver (same asset path means Flutter shares the decoded image with the main view regardless). Also removed a redundant inner `const` in the author's edited `Change wallpaper` label to clear `unnecessary_const` — padding/design untouched |

`flutter analyze` clean, `flutter test` 23/23. Tuning knobs for the author: `0.002` (perspective divide) and `0.12` (radians) in `_wallpaperBackground()`.

## 2026-11-24 · Saved w-fit + hold tilt

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | `Saved`'s black highlighter is now w-fit: wrapped in `Align(centerLeft)` so the Column's stretch constraint doesn't widen it. Added the "cute spatial" hold effect: `onLongPressMoveUpdate` normalises the thumb position to -1..1 and writes a `ValueNotifier<Offset>`; a `ValueListenableBuilder` scoped to the wallpaper layer applies a `Matrix4` perspective tilt (`setEntry(3,2,0.0006)`, ±0.05 rad ≈ ±3°) — no `scale()`, no zoom. The `AnimatedSwitcher` is the builder's `child`, so tilt frames rebuild only the `Transform`, never the image or panels. Grain and content stay still, which is what sells the parallax. A `ColoredBox(YeKe.night)` behind the wallpaper covers any hairline at tilted corners. Release/cancel resets tilt to zero under the existing 260 ms fade |

`flutter analyze` clean, `flutter test` 23/23. Notifier is disposed with the State. If the tilt feels too strong/weak, the two knobs are `0.0006` (perspective) and `0.05` (degrees).

## 2026-11-24 · Filter helpers, highlighter labels, hold-to-reveal

| File | Feature |
|---|---|
| `app/lib/theme/filters.dart` | New `YeKeFilters.blurMd` (the old `_frost`, 12 px) plus `GrainOverlay` — a seeded (42), 3200-dot static `CustomPainter` in a `RepaintBoundary + IgnorePointer`. Church-glass frost is tint + grain, **not** blur; the seed and `shouldRepaint => false` mean a rebuild never reshuffles or repaints it |
| `app/lib/screens/profile_screen.dart` | Removed `_frost`/`_scrimFrost` in favour of `YeKeFilters.blurMd`; scrim is now `black26 + GrainOverlay` with no blur. `Saved` and `Change wallpaper` are white Chelsea text on a plain black `Container` (no padding, no radius) — highlighter blocks. New hold-to-reveal: a full-screen `GestureDetector(behavior: opaque)` below the content but above the `IgnorePointer` scrim catches long-presses only on empty wallpaper; `onLongPress`/`End`/`Cancel` flip `_showWallpaper`. ONE `AnimatedOpacity` fades the whole content subtree to 10% (260 ms) and another fades the grain to 0 — two buffers total, not one per panel. The grain painter never repaints during the fade; only 2 `setState`s per hold |

CR basis (searches empty, used primary docs): `AnimatedOpacity` docs — "relatively expensive… intermediate buffer"; `Opacity`/`BackdropFilter` docs — a parent opacity buffer isolates a backdrop filter, which is what makes the panels' frost drop out with the fade (no separate blur animation or `enabled` toggle needed); `GestureDetector` docs — child widgets win the gesture arena, and `HitTestBehavior.opaque` is required for an invisible detector; `FadeTransition` docs — don't `setState` per frame. `Container` has no `const` constructor (fixed during verification). `flutter analyze` clean, `flutter test` 23/23.

## 2026-11-24 · Scrim frost

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Added a tiny blur to the wallpaper scrim: `_scrimFrost = ImageFilter.blur(sigmaX: 2, sigmaY: 2)` wraps the `black26` `ColoredBox` in a `BackdropFilter`. The panels above keep the full `_frost` (12). Mobile-only, unchanged otherwise |

`flutter analyze` clean, `flutter test` 23/23. Note: this is a second full-screen `BackdropFilter`; its config differs from the panels' so it can't share a `BackdropGroup` with them. If profiling shows cost, the CR-backed alternative is `ImageFiltered` on the wallpaper image itself.

## 2026-11-24 · Wallpaper scrim (CR → DE)

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | New mobile-only scrim between the wallpaper and the content: `Positioned.fill(child: ColoredBox(color: _scrim))`, `_scrim = Colors.black26`. Deliberately a `ColoredBox`, not `Opacity` — the latter needs an offscreen buffer at fractional values (Flutter `Opacity` docs), while Flutter's own scrim (`ModalBarrier`) uses `ColoredBox` too. Desktop keeps bare cement; the scrim is static while the wallpaper cross-fades beneath it |

CR notes (no code): 20% is a Tailwind-legal arbitrary value but sits between Flutter's canonical `black12`/`black26` steps; picked `black26` as the nearest grounded value, with `black38` as the "legibility first" alternative. `BackdropGroup` + `BackdropFilter.grouped` is still available as a perf follow-up (issue #191207: grouped unbounded blur ~3.84 ms vs ~10.8 ms raster p50 on Impeller); not applied here — separate change, three non-overlapping surfaces. `flutter analyze` clean, `flutter test` 23/23.

## 2026-11-24 · Wallpapers + frosted surfaces on profile

| File | Feature |
|---|---|
| `app/lib/services/wallpaper_service.dart` | New local-only wallpaper store. Four mobile assets in order — brick, city, sirens, star — brick is index 0 so every user starts there. `load()` falls back to brick for a missing/stale index; `save()` writes `yk_wallpaper_index` to `shared_preferences` (no account, no DB, no sync); `step()` wraps both ways so arrows never dead-end |
| `app/lib/screens/profile_screen.dart` | Full-bleed `Image.asset` wallpaper behind the content, swapped via `AnimatedSwitcher` (fade + directional slide from the arrow you tapped). Below Saved: a plain "Change wallpaper" label and a frosted pill housing `<`, a 44 px wallpaper circle, `>`. The circle is keyed off the same index as the background so it always matches. All three surfaces now use a shared `_frost` = `ImageFilter.blur(12,12)`: rotom card at 90% alpha, Saved panel at white 20% (night border kept), and the arrow pill at white 20%. Desktop (>600 px, same cut-off as the camera FAB) keeps the cement scaffold and hides the wallpaper row — desk art isn't bundled yet |
| `app/test/wallpaper_service_test.dart` | Tests: brick default + four assets, saved choice survives a new instance, arrows wrap both ways, stale index falls back to brick |
| `PENDING_LEDGER.md` | Note to add 4 desktop wallpapers later, extend the asset list/platform gate, and decide whether the saved index is shared per platform |

`ImageFilter.blur` isn't a const constructor — `_frost` is a top-level `final`,
not `const`. `flutter analyze` clean, `flutter test` 23/23. No backend change:
the choice never leaves the device. The frosted surfaces need the wallpaper
behind them to be visible, so on desktop (cement only) they'll read flatter.

## 2026-11-24 · Saved section on profile

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Wrapped the card `Stack` in a `Column` and added a second section below it: a `Saved` header (Chelsea, 18, w800, black — same type as chat's "Urgent Mode") above a new empty 180 px panel. The panel has an 8 px `YeKe.night` border and a transparent fill, so the cement page shows through the middle and the border reads as a frame. The author's existing `right: -16` avatar position was left untouched |

Corrected after the first pass: I initially used a cement border + white fill; the author wants **night** border + **transparent/cement** fill. There is no `night0` token in `YeKe` — read as `YeKe.night` (`#303841`). Confirmed the "is it?" in the request: yes, the page bg is `YeKe.cement` (`#A8A196`), set on the `Scaffold`. `flutter analyze` clean, `flutter test` 19/19. Pure layout; no new tests. The panel is intentionally empty — saved photos are a later surface.

## 2026-11-24 · Profile card shows identity from /me

| File | Feature |
|---|---|
| `app/lib/api/avatar_client.dart` | `load()` now returns a typed `ProfileSnapshot?` instead of just the avatar URL — reads `avatar_url`, `handle`, `anon_name` from the `/me` body (already returned in full by `handleMe`). New `displayLabel` getter: a linked row gets `@handle`, an anon row gets `ANONYMOUS` + a newline + the `namegen.TwoWords()` name stored as `anon_name`. Missing name → just `ANONYMOUS`, so an offline first launch still has a label |
| `app/lib/screens/profile_screen.dart` | Dropped the `Padding(left: 72)` wrapper that only existed to dodge the overhanging avatar for the old "tap to change" hint. The card's own padding is now `fromLTRB(20, 44, 20, 20)` so the identity label sits below the circle (bottom edge at y=40) instead of under it. Hint text replaced by `_identityLabel` from the snapshot |
| `app/test/avatar_client_test.dart` | Load tests rewritten for the snapshot: anon gets `ANONYMOUS\ndark-lizard`, linked gets `@rabble`, a response with no fields still gets `ANONYMOUS`, expired session still fails soft to `null` |

`flutter analyze` clean, `flutter test` 19/19. No backend change — `/me`
already serialises every field the screen now reads. The avatar tap still opens
the change/delete sheet from the previous entry; only the card's label changed.

## 2026-11-24 · Avatar actions sheet + delete endpoint

| File | Feature |
|---|---|
| `server/internal/store/users.go` | `ClearAvatar` sets `avatar_url = ''` guarded on `deleted_at`. No `ErrNoEffect` check — a repeat delete is a no-op, so the endpoint is idempotent. No blob deletion: avatars are immutable cached R2 objects and `DeleteUser` doesn't touch blobs either, so the URL column is the only record the app reads |
| `server/cmd/api/avatar.go` | New `handleAvatarDelete`: bearer auth → `ClearAvatar` → `204 No Content`; store failure is fail-soft 503 (old picture stays) |
| `server/cmd/api/main.go` | Registers `DELETE /me/avatar`; adds `DELETE` to the CORS allow-methods so the web client's preflight passes |
| `server/cmd/api/avatar_test.go` | Delete requires a session (no header / empty bearer / wrong scheme all 401) |
| `server/cmd/api/main_test.go` | CORS preflight for `DELETE` + `Authorization` returns 204 with both allowed |
| `app/lib/api/avatar_client.dart` | `delete(token)` → `true` on 204, `false` on any other status or error (fail-soft, like upload/load) |
| `app/lib/screens/profile_screen.dart` | Tap on an existing avatar now opens a `showModalBottomSheet` with **Change Avatar** / **Delete**; no avatar still goes straight to the picker (nothing to delete yet). Options use the same text treatment as chat's "Urgent Mode" bubble — Chelsea, 18, black, w800 — via a shared `_optionStyle`. Delete flips the circle back to the placeholder with a failure snackbar on error; card label reads "tap to change or delete" |
| `app/test/avatar_client_test.dart` | Delete sends `DELETE /me/avatar` with the bearer; a 500 returns `false` |

Verified: `go build ./...`, `go vet ./...`, `go test ./...`, `flutter analyze`,
`flutter test` (18 tests) all clean. **Server must be restarted** to pick up
the new route and CORS header. Note: no R2 object is removed on delete — the
old URL stays live if someone already has it (small, random, 256 px); clearing
the pointer is what removes it from the app and profile.

## 2026-11-24 · Fix: uploaded avatar not displayed

Root cause was config, not code: `server/.env` still had the template value
`R2_PUBLIC_BASE_URL=https://pub-xxxx.r2.dev`. Uploads succeeded (bytes in R2,
DB row written, UI flipped to "tap to change"), but the generated public URL
was dead, so `Image.network` never produced a frame. Confirmed real base is
`https://pub-096af5edbfe84b1ebfe80d2663e946d2.r2.dev` (object returns 200
image/jpeg there; placeholder host returns 401).

| File | Feature |
|---|---|
| `server/.env` | `R2_PUBLIC_BASE_URL` corrected to the real r2.dev public host. Gitignored/untracked — no git change |
| `app/lib/screens/profile_screen.dart` | `Image.network` gets a `loadingBuilder` that returns the same placeholder circle while bytes load. Previously a slow/dead URL rendered a blank hole (no circle at all); only `errorBuilder` existed |

**Note to self:** I also ran a one-off `UPDATE users SET avatar_url = replace(...)`
on the existing row here. The author says that wasn't needed — bad rows are
deleted manually in the GUI. Don't repair data rows in future DE; fix the
config/code and let them clear stale data themselves.

`flutter analyze` clean, `flutter test` 16/16. **The running Go server must be
restarted** to pick up the new `.env` value (env is read at startup); otherwise
the next upload will again generate a `pub-xxxx.r2.dev` URL. `AGENTS.md` note:
templates with fake hosts should be flagged — this one silently broke every
public image, not just avatars.

## 2026-11-24 · Avatar pinned to card corner

| File | Feature |
|---|---|
| `app/lib/screens/profile_screen.dart` | Avatar now hangs off the card's top-left at `Positioned(top: -24, left: -24)` (Tailwind `-top-6 -left-6`). The 24 px horizontal margin moved from the card `Container` to an outer `Padding`, so the `Stack` origin equals the card corner and `-24` is measured from the card, not the screen. `clipBehavior: Clip.none` keeps the overhang from being sliced (Stack defaults to `hardEdge`); the card's label gets `left: 72` so it clears the circle. Column + `SizedBox` removed |

No new test — pure layout change; `flutter analyze` and `flutter test` (16 tests) clean.

## 2026-11-24 · Shared upload idempotency key

| File | Feature |
|---|---|
| `app/lib/api/idempotency.dart` | New `newUploadKey()` — 16 secure-random bytes as 32 lowercase hex chars, matching the server's `^[A-Za-z0-9_-]{8,64}$`. Doc states the rule that matters: generate once per logical upload, persist it with the queued job, reuse it on retries (a fresh key per retry would make `POST /photos` create duplicate pins) |
| `app/lib/api/avatar_client.dart` | Deleted private `_newKey()` / `_alphabet`; now calls the shared helper |
| `app/test/idempotency_test.dart` | Tests: server regex, 32-hex shape, 100 generated keys never collide |

Map photo upload was **not** touched — this only extracts the generator so it
is ready when that client lands. `flutter analyze` and `flutter test` (16 tests)
clean.

## 2026-11-24 · Avatar upload + profile screen

| File | Feature |
|---|---|
| `server/internal/store/migrations/0014_avatar.sql` | Adds `users.avatar_url TEXT NOT NULL DEFAULT ''`; existing and first-launch users read as "no avatar" |
| `server/internal/store/users.go` | `Profile.AvatarURL` returned by `GET /me`; `SetAvatar` updates only live (`deleted_at IS NULL`) users |
| `server/cmd/api/avatar.go` | New `POST /me/avatar`: bearer auth, same 12 MB / JPEG-PNG-WebP / idempotency-key rules as photos, `blob.Resize` to 256 px, stores at `avatar/<uid>/<key>_256.jpg`, returns `{"avatar_url": "..."}`. **No lat/lng, no `street_images` row** — a face never becomes a map pin |
| `server/cmd/api/main.go` | Registers `POST /me/avatar`; existing CORS allowlist already covers bearer + idempotency headers |
| `app/pubspec.yaml`, `pubspec.lock` | Adds `image_picker ^1.2.4` |
| `app/lib/api/avatar_client.dart` | `GET /me` load + multipart `POST /me/avatar` upload. Fail-soft (`null` on offline / rejected / expired session); random safe idempotency key per upload; uploads bytes, not a path |
| `app/lib/screens/profile_screen.dart` | 96 px circle avatar: `Icons.image_outlined` placeholder (asset later), tap → gallery picker (`imageQuality: 85`, `requestFullMetadata: false`), spinner during upload, failure snackbar, new URL replaces old. Keeps the existing red profile card |
| `app/ios/Runner/Info.plist` | `NSPhotoLibraryUsageDescription` for the picker |
| `server/cmd/api/avatar_test.go` | Avatar upload requires a session; object key stays out of `photo/`; receipt and profile JSON both carry `avatar_url`; unset avatar serialises as `""` |
| `app/test/avatar_client_test.dart` | First-launch empty avatar, stored URL round trip, expired session fail-soft, multipart field + auth + safe idempotency key, rejected upload returns `null` |

Verified: `go build ./...`, `go vet ./...`, `go test ./...`, `flutter analyze`,
`flutter test` all clean. iOS HEIC note: upstream `ImagePickerMetaDataUtil.convert`
sniffs only JPEG/PNG/GIF; every other type falls through to `jpegData`, so an
iPhone HEIC is transcoded to JPEG before the server sees it. Migration applies
on the next server start; R2 must be configured for uploads, otherwise the
endpoint returns 503 and the app keeps its current picture.

## 2026-11-24 · Notifications direction + AGENTS.md

| File | Feature |
|---|---|
| `AGENTS.md` | Renamed from `CLAUDE.md` (OpenCode reads `AGENTS.md`; falls back to `CLAUDE.md` only when absent). New **Notifications** section: `ping.photo` / `ping.like` first, `live.nearby` later; dotted `kind`, `source_id` = subject (never actor), actor in `data`; row-before-push; coalescing |
| `AGENTS.md` | "Capabilities" gains a Notifications bullet |
| `corpus/CORPUS_RULES.md`, `corpus/LEDGER.md`, `.claude/agents/*.md` | Cross-references `CLAUDE.md` → `AGENTS.md` |

Old `CLAUDE.md` content was kept verbatim; only the sections above were added.

## 2026-11-24 · Upload + login tests

| File | Feature |
|---|---|
| `server/cmd/api/photos_test.go` | Tests: idempotency-key charset (no `/`, no `:`, 8–64), upload refuses anonymous, receipt JSON field names |
| `server/cmd/api/password_test.go` | Tests: argon2id round trip, random salt, malformed PHC strings never pass, cost params read from the stored hash, 2 GiB memory guard |
| `server/cmd/api/auth_helpers_test.go` | Tests: `validateHandle`, `bearer`, `deviceOf`, `clientIP`, login limiter (10/window, per-IP, expiry), `accountErrors` status mapping |
| `server/cmd/api/users_test.go` | Tests: login rejects bad JSON, 11th attempt per IP is 429, `/me` + link + logout need a token |
| `server/internal/blob/thumb_test.go` | Tests: EXIF orientation 6 rotates 200×100 → 100×200, both widths keep aspect, portrait grows height, 1×1 survives |

No DB-backed tests: `byakuganServer.store` is a concrete `*store.Store`, so
handler paths that reach the DB need a live Postgres. The handlers' pre-store
decisions (auth, limiter, JSON decode, key validation, argon2) are covered
instead. A `DATABASE_URL`-gated harness is the next step if the SQL scans get
more fragile.

## 2026-11-11 · Mapillary runs + POI split tests

| File | Feature |
|---|---|
| `server/internal/osm/overpass_test.go` | Tests: cop scans (`Around`) skip POIs, street cells (`InBox`) fetch them |
| `server/internal/mapillary/sequences_test.go` | Tests: tiles a box touches, runs merged across tiles, box cut, walk flag, token kept out of errors |

## 2026-11-10 · Geohash + Overpass tests

| File | Feature |
|---|---|
| `server/internal/scan/geohash_test.go` | Tests for `CellBounds` + `CellsCovering` |
| `server/internal/osm/overpass_test.go` | Tests: query filters, POI/feature/area split, mirror failover, `poiKind` |

## 2026-11-10 · Enrich only on scans

| File | Feature |
|---|---|
| `server/cmd/api/main.go` | Removed the run-on-server-start; only scans start enrichment |

## 2026-11-10 · Scan: photos

| File | Feature |
|---|---|
| `server/cmd/api/preview.go` | `GET /scan/preview`: street photos (table, else Mapillary → R2) |
| `server/cmd/api/enrich.go` | Background: article real link + photo → R2 thumbnail |
| `server/internal/news/resolve.go` | Google link → publisher link; og:image |
| `server/internal/mapillary/` | Street photos near a point, best-photo pick |
| `server/internal/blob/` | R2 upload + news thumbnails |
| `server/internal/store/street_images.go` | Street photos table |
| `server/internal/store/migrations/0008–0010` | Photo columns + street photos table |
| `app/lib/api/scan_client.dart` | `preview()` call |

Env: `MAPILLARY_TOKEN`, `R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID`,
`R2_SECRET_ACCESS_KEY`, `R2_BUCKET`, `R2_PUBLIC_BASE_URL` (photos off without them).

## 2026-11-10 · Scan: stories

Tap → `/scan`. Table first: lanes only scrape a spot nobody scanned recently
(news 24 h, police stations 30 d, street photos 90 d per map square).

| File | Feature |
|---|---|
| `server/cmd/api/scan.go` | `GET /scan`: run stale lanes, read finds, group into incidents |
| `server/internal/scan/region.go` | Countries, news languages, crime words |
| `server/internal/scan/targets.go` | OSM features → names worth searching |
| `server/internal/scan/newslane.go` | Names → Google News → filtered stories |
| `server/internal/scan/cluster.go` | Many articles → one incident |
| `server/internal/scan/lexicon.go` | Malay–English word glue + anchors (RM, Op, ages) |
| `server/internal/scan/geohash.go` | Map squares for the sweep ledger |
| `server/internal/osm/overpass.go` | Police stations, streets, areas near a point |
| `server/internal/news/google.go` | `SearchIn`: news editions per country |
| `server/internal/store/finds.go` | Stories + police stations table |
| `server/internal/store/incidents.go` | Incidents table |
| `server/internal/store/migrations/0006–0007` | finds, sweeps, scans, incidents |
| `server/internal/tiktok/` | TikTok place videos (Apify), not called yet |

## 2026-11-09 · Radar panel

| File | Feature |
|---|---|
| `app/lib/screens/map_screen.dart` | Panel tabs (`_PanelTab`), tab fade, radar-settings key fix |
| `app/lib/widgets/radar_view.dart` | Radar colour params (`gridColor`, `sweepColor`, `dotColor`) |
