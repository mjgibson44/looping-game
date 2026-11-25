# Two Thumbs Up: what's left for a full App Store release

Written 2026-11-24 at the end of the rebrand session, and updated the same day when the game was renamed from Tiny Trials to Two Thumbs Up. Read this first when picking the release back up.

**Short version of what's left:** update the store description and the screenshots that show the old home screen, add the support and privacy URLs (being made in another session), answer App Privacy, add copyright and App Review contact details, play build 125 from TestFlight, then submit for review. Details below.

## Where things stand

- **Code:** the Tiny Trials rebrand merged into `main` through PR #20 (merge commit 6c054ba) on 2026-11-24. The rename to Two Thumbs Up followed in PR #22 (merge commit 1f50f0e) the same day: the display name, a new app icon, and a home screen that shows the thumbs logo (`BrandMark`) instead of a wordmark.
- **Tests:** 559 of 560 passed before the rename. The one failure is the known Flutter tier 6 scripted-flapper test, which the user said not to block on. The rename only touched the home screen, the logo and the icon, and the tests were not run again after it.
- **Build 124** (version 1.0, display name Tiny Trials, the old burst icon) was uploaded to App Store Connect on 2026-11-24 (build id be83e9cf-bab1-477e-9657-7635d7a01f67). It finished processing (VALID). **It predates the rename, so don't submit it.** Build 125 replaced it on version 1.0.
- **Build 125** (version 1.0, display name Two Thumbs Up, the thumbs icon) was uploaded on 2026-11-24 from `main` at 1f50f0e (build id 90f165e4-600d-434d-8b02-2ef64b4accca). It finished processing (VALID) and is available to internal testers in TestFlight. It is attached to version 1.0.
- **Android:** the user said to stop updating Android. `android/` has uncompiled changes from early in the session (rename, palette, home screen, ink controls) and none of the later ones. This Mac has no Java, so it was never built. Don't touch it unless asked, but know that committing this branch commits those unbuilt changes.
- **App Store Connect** (app id 6823406347, bundle `com.mgibson.loopinggame`):
  - The App Store name is **"Two Thumbs Up"** (locale en-CA), set through the API on 2026-11-24 and accepted. ("Tiny Trials" was refused because another developer account has reserved it. "Finger Fuse" was set for a while the same day and stopped being held when the name changed.)
  - Version **1.0** is in "Prepare for Submission", with build **125** attached and Game Center on.
  - The description, and the screenshots that show the home screen, still say Tiny Trials (see the to-do list).
  - Filled in through the API on 2026-11-24: subtitle "Mini games against the clock", description, keywords and promotional text (from `AppStore/LISTING.md`), category Games (Casual, Puzzle), age rating 4+ (every content question answered None/No), free in all 175 countries and any new ones, six screenshots (6.9-inch set) and the preview video.
  - Four Game Center leaderboards exist and sit in an unsubmitted draft review submission (see `docs/TESTFLIGHT.md`).

## To do, in order

### 1. Code
- [x] Unit tests run (559/560, the known Flutter failure).
- [x] `MARKETING_VERSION` is `1.0`.
- [x] Committed and pushed.
- [x] Merged to `main` (PR #20).
- [ ] Optional hardening: Slalom, Oh Deer, Island Golf and Spot the Match build dynamic colours with a main-actor `UIColor { traits in ... }` closure. The same pattern crashed in `Theme` when SwiftUI resolved a colour off the main thread (fixed there with `nonisolated` and `@Sendable`). They have not been seen to crash.
- [ ] Not yet seen running with the new look: the "Getting harder" splash, Duel screens, the leaderboard, and a winning result card with streak pips.
- [ ] Bricks got a larger slider knob; check it fits an iPhone SE-sized screen.

### 2. Build
- [x] Build **124** archived, exported and uploaded locally (steps in the user's memory note "Local TestFlight upload" and `docs/TESTFLIGHT.md`).
- [x] Build **125** archived, exported and uploaded the same way, from `main` after the rename. Any later fix needs build 126 or higher.
- [x] Build 125 attached to version 1.0 in place of 124.
- [ ] Play build 125 from TestFlight on a real phone before submitting. Check the name under the icon: "Two Thumbs Up" fits on an iPhone 18 Pro, and was not checked on a smaller phone, where it may be cut short.

### 3. App Store Connect
- [x] **App Store name:** "Two Thumbs Up", set on the appInfoLocalization (`PATCH /v1/appInfoLocalizations/9f3b2d0f-52d3-404d-8bf5-d5afbf6e335a`, attribute `name`).
- [x] Subtitle, promotional text and keywords (none of them mention the name).
- [ ] Description: the one on App Store Connect still opens "Tiny Trials is a rush of tiny games". `AppStore/LISTING.md` has the new text; set it on the version localization (`description`).
- [ ] Support URL and privacy policy URL. Being made in another session. The support URL goes on the version localization (`supportUrl`), the privacy policy URL on the appInfoLocalization (`privacyPolicyUrl`).
- [ ] App Privacy ("Data Not Collected"). Not settable through the public API; answer it in App Store Connect → App Privacy.
- [ ] Copyright (for example "2026 <owner name>"). Left blank so the user can enter the name they want shown.
- [ ] App Review contact details (name, phone, email) and notes. Left for the user. A note telling the reviewer that Duel needs two Game Center players helps.
- [x] Age rating (4+), price (free) and availability (all countries).
- [x] Screenshots and preview video uploaded. The preview video (id 1a000019-6b4e-8b0b-811d-2c6d07bfb177) was still processing at the end of the session; check it shows in App Store Connect without errors.
- [ ] Redo the store screenshots that show the home screen: the uploaded set was taken when it had the Tiny Trials wordmark (`AppStore/raw/`, `AppStore/screenshots/`). Check the captions for the old name too. The preview video shows gameplay only, so it should be fine.
- [x] Build 125 attached; Game Center on for the version.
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
- `scripts/make_app_icon.swift` draws the app icon: two thumbs up with sparks, on ink (pass `paper` for an unused light version). It uses its own red and yellow, brighter than `Theme.highlight` and `Theme.warning`, which the logo inside the app uses. `scripts/make_store_screenshots.swift` composes the captioned store screenshots.
- The user chose: the name Two Thumbs Up (after Tiny Trials), a home screen with the thumbs logo centred and no name text, the sound, stats and leaderboard icons in a row under Duel and Practice, white score cards on warm paper, ink buttons, and the "two thumbs up with sparks, on ink" icon. The logo's hands fly in and slam together once per launch.
- The mode and Duel menus are still bottom sheets, and Practice still uses iOS segmented pickers. Both were left as they are.
