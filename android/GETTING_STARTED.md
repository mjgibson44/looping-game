# Getting started with Looping for Android

Hi Eli! This guide takes you from a fresh clone to the game running on your phone, then shows you
around the code. `README.md` in this folder is the shorter technical reference; this guide is the walk-through.

## What the game is

Looping is a phone game made of 29 quick mini games played back to back. You start with a 60-second
time bank. Winning a game adds time, losing one costs time, and the run ends when the bank runs out.
Your score is the number of games won. There are four modes (Classic/Expert × Timed/Lives) and a
Practice screen for playing any game on its own. The full rules are at the top of `../CLAUDE.md`.

The game started on iOS (the Swift code in `../LoopingGame/`). This folder is the Android port in
Kotlin and Jetpack Compose. It has the same games, rules and look. It doesn't have the iOS Duel mode or
online leaderboards (both use Apple's Game Center); best scores are kept on the phone.

## 1. Install the tools

- **Android Studio** (any recent version): <https://developer.android.com/studio>. It comes with
  the Java runtime and the Android SDK, so you don't need anything else.
- **Git**, to clone the repo.
- **A device to run it on**, one of:
  - **An Android phone** (Android 8.0 or newer). Turn on Developer options (Settings → About phone →
    tap *Build number* 7 times), then turn on *USB debugging* in Developer options and plug it in.
  - **An emulator.** In Android Studio: *Tools → Device Manager → Create device*, pick a phone (a Pixel
    is fine) and a recent system image.

## 2. Get the code

```sh
git clone https://github.com/mjgibson44/looping-game.git
cd looping-game
```

Ask for access if the repo is private. The Android work is on the
`claude/android-app-version-tmdmvi` branch until it's merged; check it out with
`git checkout claude/android-app-version-tmdmvi` if `android/` isn't on `main` yet.

## 3. Open it and run it

1. In Android Studio choose **File → Open** and pick the **`android`** folder (not the repo root).
2. Wait for the Gradle sync to finish (the progress bar at the bottom). The first sync downloads a lot,
   so give it a few minutes. If it asks you to install an SDK platform, say yes.
3. At the top, pick the **`app`** run configuration and your phone or emulator, then press **Run ▶**.

That's it: the home screen should appear. Tap **Play Solo** to start a run, or **Practice** to try a
single game.

### From the command line instead

Android Studio writes a `local.properties` file pointing at your SDK. Without Android Studio, create it
yourself (`sdk.dir=/path/to/Android/sdk`) or set `ANDROID_HOME`. Then, from `android/`:

```sh
./gradlew :app:assembleDebug    # builds app/build/outputs/apk/debug/app-debug.apk
./gradlew :app:installDebug     # builds and installs it on the connected phone/emulator
./gradlew :core:test            # runs the unit tests (about 530 of them; takes a few minutes)
```

If Gradle can't find the SDK, it quietly leaves the `app` module out and builds only the other modules.
If `:app` tasks say the project doesn't exist, check `local.properties`.

## 4. How the code is laid out

```
android/
├── core/      Plain Kotlin, no Android: game rules, each game's puzzle generator and logic, and tests
├── ui/src/    The Compose screens and each game's view (shared by app/ and desktop/)
├── app/       The Android app itself: MainActivity, saving, vibration, sound, icon
└── desktop/   The same UI in a desktop window, for quick checks and screenshots
```

Each mini game is split across three places. Taking Stacker as the example:

| What | Where |
|---|---|
| Generator (makes the puzzle from a difficulty and a random seed) and model (the game's state and rules) | `core/src/main/kotlin/com/mgibson/loopinggame/games/stacker/` |
| Unit tests | `core/src/test/kotlin/com/mgibson/loopinggame/games/stacker/` |
| The screen you play on | `ui/src/com/mgibson/loopinggame/games/stacker/StackerView.kt` |

Other places worth knowing:
- `core/.../core/RunSession.kt`: the time bank, score, tiers and sudden death.
- `core/.../core/MiniGameRegistry.kt`: every game's name and time reward.
- `ui/src/.../ui/screens/`: home, run, game over and Practice screens.
- `ui/src/.../ui/components/`: shared pieces (theme colours, the big press button, number pad, joysticks).

## 5. Trying a single game quickly

Practice lets you pick any game and difficulty tier from the app. To jump straight into one, pass launch
options with an `args` extra (debug builds only):

```sh
adb shell am start -n com.mgibson.loopinggame/.android.MainActivity --es args "-practice stacker -tier 3"
```

| Option | What it does |
|---|---|
| `-practice <id> -tier 1…6` | Opens a game in Practice at a tier. The id is the game's iOS name, e.g. `stacker`, `iceColdBeer`, `spotDifference`. |
| `-rules "Lives Expert"` | Opens Practice with that mode's rules. |
| `-seed <hex>` | Replays the same puzzle (Practice shows the seed on its result card). |
| `-pool stacker,ski` | Limits a run to some games. |
| `-startingTime 10` | Starts a run with a small bank, to reach sudden death quickly. |

### The desktop preview

You can see your changes without a phone. The desktop build runs the same UI in a window:

```sh
./gradlew :desktop:run -PappArgs="-practice stacker -tier 3"
```

It can also take screenshots with no window at all, which is handy for checking light and dark mode:

```sh
./gradlew :desktop:run -PappArgs="-screenshot shot.png -practice stacker -dark -time 2"
```

Note that the desktop build uses an older Compose (1.5) than the app. If code compiles in the app but
not on desktop, you've probably used a newer Compose API; prefer one that works in both.

## 6. Making changes

- **Run the tests** after changing a game's logic: `./gradlew :core:test`. To run just one game's tests:
  `./gradlew :core:test --tests 'com.mgibson.loopinggame.games.stacker.*'`.
- **Keep it in step with iOS.** The two versions are meant to play the same. When a game changes on one,
  change the other: the Swift version of each game is in `../LoopingGame/Games/<Name>/` and its tests in
  `../LoopingGameTests/`. The Kotlin files mirror them closely, so they're easy to compare side by side.
- **Look and feel:** the "Visual style" section of `../CLAUDE.md` describes the house style (flat
  shapes, theme colours only, works in dark mode). Use the colours in `Theme` (`ui/.../components/Theme.kt`)
  rather than new ones.
- **One Compose gotcha:** each game keeps its state in a `ModelState` (`game.model`). Don't pass
  `game.model` itself into a child composable: Compose sees the same object every time and skips
  redrawing. Pass `game` and read `game.model` inside, or pass plain values. `README.md` has the other
  Swift→Kotlin notes.

## 7. Making a release build

Debug builds are fine for testing on your own phone. To share the app more widely or publish it to
Google Play, you need a signed release build:

1. In Android Studio choose **Build → Generate Signed App Bundle / APK**. Follow it to create a new
   keystore (a file holding your signing key) and build an **Android App Bundle** (`.aab`).
2. **Keep the keystore file and its passwords somewhere safe, and never commit them to git.** Every
   future update must be signed with the same key.
3. Before publishing, raise `versionCode` (and usually `versionName`) in `app/build.gradle.kts` for each
   new upload.
4. Upload the `.aab` in the Google Play Console (a developer account costs a one-time fee). Start with
   *Internal testing* so you can try it on a few phones first.

The app id is `com.mgibson.loopinggame`; check with the repo owner before changing it, since it can't change
after the app is published.

## 8. If something goes wrong

| Problem | Try |
|---|---|
| Gradle sync fails on download errors | Check your internet connection, then *File → Sync Project with Gradle Files*. |
| "SDK location not found" | Open the project in Android Studio once (it writes `local.properties`), or set `ANDROID_HOME`. |
| "Unsupported Java version" | In Android Studio: *Settings → Build, Execution, Deployment → Build Tools → Gradle → Gradle JDK*, pick the bundled JDK (17 or newer). |
| The phone doesn't show up | Check USB debugging is on, accept the "Allow USB debugging?" prompt on the phone, and try another cable. `adb devices` should list it. |
| No sound | The speaker button on the home screen mutes sound; also check the phone's media volume. |

## What's not done yet

- **Duel** (play against someone else) and **online leaderboards**. On iOS these use Game Center; an
  Android version would need something like Google Play Games or a small server.
- **Store listing:** screenshots, description and a privacy policy, for Google Play.
- **Testing on real phones.** It has been tested on the desktop build and with unit tests, but not yet on
  a range of Android devices. Feedback on how it feels on yours (touch timing, sound, vibration, layout
  on your screen size) is very welcome.
