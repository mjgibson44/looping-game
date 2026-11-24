# Tiny Trials: what's left for a full App Store release

Written 2026-11-24 at the end of the rebrand session. Read this first when picking the release back up.

**Short version of what's left:** pick an App Store name ("Tiny Trials" is taken), add the support and privacy URLs (being made in another session), answer App Privacy, add copyright and App Review contact details, play build 124 from TestFlight, merge the branch, then submit for review. Details below.

## Where things stand

- **Branch:** `claude/home-page-layout-redesign-92219b`, everything committed and pushed (main commit 2408e74, "Rebrand as Tiny Trials and prepare the 1.0 App Store release", plus notes commits). No PR yet, and not merged to `main`.
- **Tests:** 559 of 560 pass. The one failure is the known Flutter tier 6 scripted-flapper test, which the user said not to block on.
- **Build 124** (version 1.0, display name Tiny Trials) was uploaded to App Store Connect on 2026-11-24 (build id be83e9cf-bab1-477e-9657-7635d7a01f67). It finished processing (VALID) and is attached to version 1.0. It's available in TestFlight.
- **Android:** the user said to stop updating Android. `android/` has uncompiled changes from early in the session (rename, palette, home screen, ink controls) and none of the later ones. This Mac has no Java, so it was never built. Don't touch it unless asked, but know that committing this branch commits those unbuilt changes.
- **App Store Connect** (app id 6823406347, bundle `com.mgibson.loopinggame`):
  - The App Store name is still "Looping Game" (locale en-CA): **"Tiny Trials" is reserved by another developer account**, so App Store Connect refused it. See the name item below.
  - Version **1.0** is in "Prepare for Submission", with build **124** attached and Game Center on.
  - Filled in through the API on 2026-11-24: subtitle "Mini games against the clock", description, keywords and promotional text (from `AppStore/LISTING.md`), category Games (Casual, Puzzle), age rating 4+ (every content question answered None/No), free in all 175 countries and any new ones, six screenshots (6.9-inch set) and the preview video.
  - Four Game Center leaderboards exist and sit in an unsubmitted draft review submission (see `docs/TESTFLIGHT.md`).

## To do, in order

### 1. Code
- [x] Unit tests run (559/560, the known Flutter failure).
- [x] `MARKETING_VERSION` is `1.0`.
- [x] Committed and pushed.
- [ ] Open a PR and merge to `main`.
- [ ] Optional hardening: Slalom, Oh Deer, Island Golf and Spot the Match build dynamic colours with a main-actor `UIColor { traits in ... }` closure. The same pattern crashed in `Theme` when SwiftUI resolved a colour off the main thread (fixed there with `nonisolated` and `@Sendable`). They have not been seen to crash.
- [ ] Not yet seen running with the new look: the "Getting harder" splash, Duel screens, the leaderboard, and a winning result card with streak pips.
- [ ] Bricks got a larger slider knob; check it fits an iPhone SE-sized screen.

### 2. Build
- [x] Build **124** archived, exported and uploaded locally (steps in the user's memory note "Local TestFlight upload" and `docs/TESTFLIGHT.md`). Any later fix needs build 125 or higher.
- [ ] Play the TestFlight build on a real phone before submitting.

### 3. App Store Connect
- [ ] **App Store name.** "Tiny Trials" is taken in App Store Connect (another account reserved it without releasing an app). The user needs to pick a variant, for example "Tiny Trials: Mini Games" (30 characters max). Only the store listing name changes; the home screen name stays "Tiny Trials". Set it on the appInfoLocalization (`PATCH /v1/appInfoLocalizations/{id}`, attribute `name`).
- [x] Subtitle, promotional text, description and keywords.
- [ ] Support URL and privacy policy URL. Being made in another session. The support URL goes on the version localization (`supportUrl`), the privacy policy URL on the appInfoLocalization (`privacyPolicyUrl`).
- [ ] App Privacy ("Data Not Collected"). Not settable through the public API; answer it in App Store Connect → App Privacy.
- [ ] Copyright (for example "2026 <owner name>"). Left blank so the user can enter the name they want shown.
- [ ] App Review contact details (name, phone, email) and notes. Left for the user. A note telling the reviewer that Duel needs two Game Center players helps.
- [x] Age rating (4+), price (free) and availability (all countries).
- [x] Screenshots and preview video uploaded. The preview video (id 1a000019-6b4e-8b0b-811d-2c6d07bfb177) was still processing at the end of the session; check it shows in App Store Connect without errors.
- [x] Build 124 attached; Game Center on for the version.
- [ ] Add the version to the draft review submission that holds the leaderboards (`ec2f8d79-ae58-4ece-b0bb-b3ea458cff55`), then submit for review. Ask the user before this step.
- [ ] After approval, release is set to "after approval" (automatic). Change `releaseType` on the version first if the user wants to release manually.

API access: `~/claudeprojects/Cadence/tools/asc.py` (`ASC_ISSUER_ID` and key ID are in the user's memory note "Local TestFlight upload"). IDs: app 6823406347, version 1.0 `28457c2b-d25d-4742-b491-de61aaf78e32`, appInfo `0b2daa66-1878-475c-8f88-59ab35ef0c27`, version localization (en-CA) `026170d5-2a54-4ebd-abdf-a7bafb69e735`, 6.9-inch screenshot set `71869f30-c624-4493-970b-c319c494def1`.

### 4. Preview video
`AppStore/video/preview-draft.mp4` is a 23-second, 886×1920 cut with a silent audio track: Stacker built to a win, Road Crossing crossed to a win, Echo, a Baseball hit "down the middle", Grid Memory, an Island Golf shot in flight (cut before it lands short in the water), and Flash Count. Stacker, Road Crossing and Baseball were played by the debug `-autoplay` option; golf was tapped by hand.
- [ ] Optional: a golf shot that lands on the green would be nicer than one cut mid-flight.
- [ ] Optional: add music or game sound. The track is silent.

How it was recorded: a simulator named "Tiny Trials Capture" (iPhone 18 Pro Max) with the status bar overridden to 9:41, `xcrun simctl io <udid> recordVideo`, the app launched with `-run -pool <game> -startingScore <n> [-autoplay]`, then clips trimmed and joined with ffmpeg (scale to 886:1920, 30 fps, H.264, plus a silent AAC track). `simctl recordVideo` only stores frames when the screen changes, so a still screen gives an empty clip. Remote taps are too slow to time Baseball, Stacker or Road Crossing, hence `-autoplay`. The raw clips are in `AppStore/video/clips/` (git-ignored).

## Useful facts from this session
- Debug launch options added: `-run` opens straight into a Classic Timed run; `-startingScore <n>` starts at a pretend score and saves nothing; `-autoplay` makes Baseball, Stacker and Road Crossing play themselves.
- `scripts/make_app_icon.swift` draws the app icon (pass `dark` for an unused dark version). `scripts/make_store_screenshots.swift` composes the captioned store screenshots.
- The user chose: the name Tiny Trials, the "D3" wordmark (name over a part-filled time bar), white score cards on warm paper, ink buttons, and the light "burst with game shapes" icon.
- The mode and Duel menus are still bottom sheets, and Practice still uses iOS segmented pickers. Both were left as they are.
