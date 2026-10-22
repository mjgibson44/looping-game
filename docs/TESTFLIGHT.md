# Shipping Looping to TestFlight

The app is set up for App Store Connect: bundle ID `com.mgibson.loopinggame`, team `YP8F3MJ2Y3`, automatic signing, a 1024 px app icon, a privacy manifest, and the export-compliance key (`ITSAppUsesNonExemptEncryption = NO`) so uploads skip the encryption questionnaire.

There are two ways to upload. Do the one-time setup first, then use either.

## One-time setup (needs your Apple account)

1. **Apple Developer Program.** Make sure the team `YP8F3MJ2Y3` is your paid membership team ([developer.apple.com/account](https://developer.apple.com/account), Membership details). If your team ID is different, change `DEVELOPMENT_TEAM` in `project.yml` and `LoopingGame.xcodeproj`, and `teamID` in `ci/ExportOptions.plist`.
2. **Register the bundle ID.** In Certificates, Identifiers & Profiles → Identifiers → **+** → App IDs → App, explicit bundle ID `com.mgibson.loopinggame`, description "Looping". Tick the **Game Center** capability (the app's entitlements file, `LoopingGame.entitlements`, asks for it). (Building the app once on a real device from Xcode also registers it.)
3. **Create the app record.** In [App Store Connect](https://appstoreconnect.apple.com) → Apps → **+** → New App:
   - Platform: iOS
   - Name: must be unique across the whole App Store. "Looping" is very likely taken, so try something like "Looping: Mini Game Rush". The home-screen name stays "Looping".
   - Primary language: English (U.S.)
   - Bundle ID: `com.mgibson.loopinggame`
   - SKU: anything, e.g. `looping-game`
4. **Game Center leaderboards.** Every run mode (pack + style + difficulty) has its own board, and so does each Infinite game: 20 in all. For each row below, in the app record → **Services** (or Features) → Game Center → Leaderboards → **+** → Classic Leaderboard:
   - Reference name and English localization name: the mode's name from the table, format "Integer"
   - Leaderboard ID: from the table (must match `GameCenter.leaderboardID(for:)` in `LoopingGame/Core/Persistence/GameCenter.swift`). All Timed Classic keeps the board that existed before modes, so its scores carry over; rename it to "All Timed Classic". The IDs change whenever the scoring changes enough to reset stats; the older `com.mgibson.loopinggame.streak` board can be hidden or deleted.
   - Score format: Integer, sort: High to Low, score range 0–1000
   - Add every board to a review submission (the leaderboard's page → Add for Review, which puts it in the Draft Submissions panel). Nothing is sent until that draft is submitted. A board stays "Prepare for Submission" until it's added, and Game Center won't serve it, even in the sandbox ("isn't set up"). Through the API, this is a `POST /v1/reviewSubmissionItems` linking the draft `reviewSubmissions` to the board's `gameCenterLeaderboardVersions`.

     | Name | Leaderboard ID |
     | --- | --- |
     | All Timed Classic | `com.mgibson.loopinggame.streak.v3` |
     | All Timed Expert | `com.mgibson.loopinggame.all.timed.expert` |
     | All Lives Classic | `com.mgibson.loopinggame.all.lives.classic` |
     | All Lives Expert | `com.mgibson.loopinggame.all.lives.expert` |
     | Puzzle Timed Classic | `com.mgibson.loopinggame.puzzle.timed.classic` |
     | Puzzle Timed Expert | `com.mgibson.loopinggame.puzzle.timed.expert` |
     | Puzzle Lives Classic | `com.mgibson.loopinggame.puzzle.lives.classic` |
     | Puzzle Lives Expert | `com.mgibson.loopinggame.puzzle.lives.expert` |
     | Agility Timed Classic | `com.mgibson.loopinggame.agility.timed.classic` |
     | Agility Timed Expert | `com.mgibson.loopinggame.agility.timed.expert` |
     | Agility Lives Classic | `com.mgibson.loopinggame.agility.lives.classic` |
     | Agility Lives Expert | `com.mgibson.loopinggame.agility.lives.expert` |
     | Infinite Stacker | `com.mgibson.loopinggame.infinite.stacker` |
     | Infinite Ice Cold Beer | `com.mgibson.loopinggame.infinite.iceColdBeer` |
     | Infinite Baseball | `com.mgibson.loopinggame.infinite.baseball` |
     | Infinite Island Golf | `com.mgibson.loopinggame.infinite.islandGolf` |
     | Infinite Slalom | `com.mgibson.loopinggame.infinite.ski` |
     | Infinite Spaceship Defense | `com.mgibson.loopinggame.infinite.spaceshipDefense` |
     | Infinite Target Practice | `com.mgibson.loopinggame.infinite.targetPractice` |
     | Infinite Jumper | `com.mgibson.loopinggame.infinite.jumper` |

   Then turn Game Center on for the version under App Store → the version page → Game Center. Testers need to be signed in to Game Center (Settings → Game Center) to see it; in the sandbox the leaderboard works before review.
5. **App Privacy.** In the app record → App Privacy, answer "No, we do not collect data from this app". The app only stores your best score and per-game stats on the device.
6. **TestFlight testers.** In the TestFlight tab, create an Internal Testing group and add yourself. Internal testers get builds as soon as processing finishes, with no Beta App Review.

## Option A: upload from Xcode (quickest for the first build)

1. Open `LoopingGame.xcodeproj` in Xcode 26 or newer.
2. Pick **Any iOS Device (arm64)** as the run destination.
3. Product → **Archive**.
4. In the Organizer, **Distribute App** → **TestFlight & App Store** → Distribute.
5. Before each later upload, bump the build number (target → General → Build), since every upload needs a new one.

## Option B: upload from GitHub Actions

The `TestFlight` workflow (`.github/workflows/testflight.yml`) runs the unit tests, archives with cloud-managed signing, and uploads. Build numbers are the run number plus 100, so you never bump them by hand.

If you already made a key for Frets 2 Keys, reuse it: it is the same team, so skip step 1 and add the same three secrets here.

1. **Create an API key.** App Store Connect → Users and Access → Integrations → App Store Connect API → Team Keys → **+**. Give it the **Admin** role (cloud-managed signing needs it to create the distribution certificate). Download the `.p8` file; Apple only lets you download it once.
2. **Add three repository secrets** in GitHub → Settings → Secrets and variables → Actions:
   - `ASC_KEY_ID`: the key's Key ID
   - `ASC_ISSUER_ID`: the Issuer ID shown above the keys list
   - `ASC_KEY_P8_BASE64`: the `.p8` file base64-encoded, from `base64 -i AuthKey_XXXX.p8 | pbcopy`
3. **Run it.** Actions → TestFlight → **Run workflow** on `main`, or push a tag such as `v0.1.0`.

The build appears in App Store Connect → TestFlight after Apple finishes processing it.

## Versions

`MARKETING_VERSION` (currently `0.1.0`) is the version testers see. Change it in `project.yml` and the Xcode project when you start a new version.

## The app icon

`LoopingGame/Assets.xcassets/AppIcon.appiconset/AppIcon.png` is a simple placeholder (white loop arrow on blue). Replace it with any 1024×1024 PNG without transparency.
