# Tiny Trials: what's left for a full App Store release

Written 2026-11-24 at the end of the rebrand session. Read this first when picking the release back up.

## Where things stand

- **Branch:** `claude/home-page-layout-redesign-92219b`, committed and pushed (commit 2408e74, "Rebrand as Tiny Trials and prepare the 1.0 App Store release"). No PR yet, and not merged to `main`.
- **Tests:** 559 of 560 pass. The one failure is the known Flutter tier 6 scripted-flapper test, which the user said not to block on.
- **Build 124** (version 1.0, display name Tiny Trials) was uploaded to App Store Connect on 2026-11-24 (delivery be83e9cf-bab1-477e-9657-7635d7a01f67). Check it finished processing in TestFlight.
- **Android:** the user said to stop updating Android. `android/` has uncompiled changes from early in the session (rename, palette, home screen, ink controls) and none of the later ones. This Mac has no Java, so it was never built. Don't touch it unless asked, but know that committing this branch commits those unbuilt changes.
- **App Store Connect** (app id 6823406347, bundle `com.mgibson.loopinggame`):
  - The app is still named "Looping Game" (locale en-CA). No subtitle, no privacy policy URL.
  - Version **1.0** exists in "Prepare for Submission".
  - Highest uploaded build is **124**, the Tiny Trials release candidate.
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

### 3. App Store Connect (most of this needs the user)
- [ ] Rename the app to "Tiny Trials". The name was free on the US App Store when checked, but only App Store Connect can confirm it. Google Play already has a "Tiny Trials", which matters only if Android ships.
- [ ] Subtitle, promotional text, description and keywords: drafts are in `AppStore/LISTING.md`.
- [ ] Support URL and privacy policy URL. Neither exists yet.
- [ ] App Privacy answers ("no data collected"), age rating questionnaire, price and availability, copyright, review contact details.
- [ ] Upload the screenshots from `AppStore/screenshots/` (six, captioned, 1320×2868) or `AppStore/raw/`.
- [ ] Upload an app preview video (see below).
- [ ] Attach build 124 to version 1.0, turn on Game Center for the version, and include the leaderboards' draft review submission.
- [ ] Submit for review. Ask the user before this step.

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
