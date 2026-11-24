# Tiny Trials: what's left for a full App Store release

Written 2026-11-24 at the end of the rebrand session. Read this first when picking the release back up.

## Where things stand

- **Branch:** `claude/home-page-layout-redesign-92219b`. **Nothing from this session is committed.** About 50 files are changed or new: the rename to Tiny Trials, the new palette (`Theme.swift`), the new home screen and Stats screen, ink controls, the restyled run screens, containers removed from seven games, the new app icon, the `AppStore/` folder, and two scripts in `scripts/`.
- **Tests:** a full `xcodebuild test` run was started and had not finished when the session ended. Its result is unknown. Run it again before releasing. (The Flutter tier 6 test is a known flaky failure; don't block on it.)
- **Phone:** the user's iPhone 17 has a debug build with everything except the two debug launch options added last (`-run`, `-startingScore`).
- **Android:** the user said to stop updating Android. `android/` has uncompiled changes from early in the session (rename, palette, home screen, ink controls) and none of the later ones. This Mac has no Java, so it was never built. Don't touch it unless asked, but know that committing this branch commits those unbuilt changes.
- **App Store Connect** (app id 6823406347, bundle `com.mgibson.loopinggame`):
  - The app is still named "Looping Game" (locale en-CA). No subtitle, no privacy policy URL.
  - Version **1.0** exists in "Prepare for Submission".
  - Highest uploaded build is **123**. No build of the Tiny Trials work has been uploaded.
  - Four Game Center leaderboards exist and sit in an unsubmitted draft review submission (see `docs/TESTFLIGHT.md`).

## To do, in order

### 1. Code
- [ ] Run the unit tests and fix anything this session broke.
- [ ] Set `MARKETING_VERSION` to `1.0` in `project.yml` and in `LoopingGame.xcodeproj/project.pbxproj` (it is `0.1.0`; App Store Connect's version is `1.0`).
- [ ] Commit the branch, push it, open a PR and merge to `main`.
- [ ] Optional hardening: Slalom, Oh Deer, Island Golf and Spot the Match build dynamic colours with a main-actor `UIColor { traits in ... }` closure. The same pattern crashed in `Theme` when SwiftUI resolved a colour off the main thread (fixed there with `nonisolated` and `@Sendable`). They have not been seen to crash.
- [ ] Not yet seen running with the new look: the "Getting harder" splash, Duel screens, the leaderboard, and a winning result card with streak pips.
- [ ] Bricks got a larger slider knob; check it fits an iPhone SE-sized screen.

### 2. Build
- [ ] Archive, export and upload build **124** locally. The steps, API key ID and issuer ID are in the user's memory note "Local TestFlight upload" and in `docs/TESTFLIGHT.md`. Query the highest build number first.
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

### 4. Preview video (unfinished)
`AppStore/video/preview-draft.mp4` is an 18.6-second, 886×1920 cut with a silent audio track. Nobody plays in it. The user asked for a version that shows real actions:
- [ ] hitting the ball in Baseball
- [ ] launching the ball in Island Golf (tap Swing three times: Swing, Set, Hit)
- [ ] landing a block in Stacker
- [ ] hopping in Road Crossing

How it was recorded: a simulator named "Tiny Trials Capture" (iPhone 18 Pro Max) with the status bar overridden to 9:41, `xcrun simctl io <udid> recordVideo`, the app launched with `-run -pool <game> -startingScore <n>`, then clips trimmed and joined with ffmpeg. `simctl recordVideo` only stores frames when the screen changes, so a still screen gives an empty clip. Remote taps are too slow to time a baseball swing reliably; the simplest route is for the user to play while the simulator (or their phone) records, then cut that to 886×1920 and 15 to 30 seconds. The raw clips are in `AppStore/video/clips/` (git-ignored).

## Useful facts from this session
- Debug launch options added: `-run` opens straight into a Classic Timed run; `-startingScore <n>` starts at a pretend score and saves nothing.
- `scripts/make_app_icon.swift` draws the app icon (pass `dark` for an unused dark version). `scripts/make_store_screenshots.swift` composes the captioned store screenshots.
- The user chose: the name Tiny Trials, the "D3" wordmark (name over a part-filled time bar), white score cards on warm paper, ink buttons, and the light "burst with game shapes" icon.
- The mode and Duel menus are still bottom sheets, and Practice still uses iOS segmented pickers. Both were left as they are.
