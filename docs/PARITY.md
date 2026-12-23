# Keeping iOS and Android in step

There are two apps: the iOS one (`LoopingGame/`, Swift) and the Android one (`android/`, Kotlin). They share no code. They're meant to be **the same game**: the same games, rules, tuning and look. The iOS app leads: a change is designed there, then ported.

This page says what has to match, how that's checked, how to port a change, and where the two differ on purpose.

## What has to match

| | Has to match | Checked by |
|---|---|---|
| Rules: rewards, losses, tiers, bonuses, lives, sudden death, levels past 6 | Exactly | `parity/golden.txt`, unit tests |
| Puzzles: a seed gives the same puzzle | Exactly. The daily challenges depend on it: everyone gets the same games and layouts | `parity/golden.txt` |
| Daily challenges: the day, the seeds, the order of games | Exactly | `parity/golden.txt` |
| How a game plays: speeds, hit boxes, timing | Exactly | Unit tests ported from Swift. **Not** in `golden.txt` |
| Version name | Exactly. Android reads `MARKETING_VERSION` from `project.yml` | The build |
| Colours, layout, wording, sounds | To the eye | By eye: `-gallery` below |

## How it's checked

**`parity/golden.txt`** is written by the real iOS code: `parity/generate.sh` compiles the iOS rules and generators (no Xcode needed, it runs on Linux) and prints what they produce, for every game at every tier with several seeds. Android's `ParityTest` works out the same lines in Kotlin and compares them. So:

- An iOS change to the rules makes `golden.txt` out of date, and the *iOS rules match golden.txt* check fails until it's regenerated.
- Once it's regenerated, Android's `ParityTest` fails until the change is ported, and names the games that differ.

**`parity/ANDROID_SYNCED_TO`** holds the last iOS commit that Android was brought in step with. `parity/status.sh` lists everything that changed on iOS since, which catches what `golden.txt` can't: looks, wording, screens and how a game moves.

**CI** (`.github/workflows/android.yml`) runs both on every pull request, along with the Android tests, lint, and debug and release builds. It's separate from the TestFlight workflow and never blocks an iOS upload. If iOS needs to go out first, that's fine: the failing check is the reminder.

## Porting a change from iOS

1. `parity/status.sh` lists what there is to port.
2. If the rules or a generator changed, run `parity/generate.sh` and commit `golden.txt`.
3. Port the logic and its tests: `LoopingGame/Games/<Name>/` → `android/core/src/{main,test}/.../games/<name>/`. Files have the same names on both sides. `android/README.md` has the Swift → Kotlin notes.
4. Port the view: `<Name>View.swift` → `android/ui/src/.../games/<name>/<Name>View.kt`.
5. `cd android && ./gradlew :core:test`. To look into a puzzle that differs, `parity/generate.sh puzzle stacker 3 42` prints the iOS one in full (game, tier, seed).
6. Look at it: `./gradlew :desktop:run -PappArgs="-gallery shots -only stacker"` draws it in light and dark. Then try it on a phone.
7. `parity/status.sh --done`, and commit the mark with the port.

A new game also needs a `MiniGameID`, a line in `MiniGameRegistry.kt`, a view in `GameViews.kt` and a symbol in `Style.kt`.

**Randomness is where ports break.** `rng.next() % n` in Swift is `rng.nextModulo(n)` in Kotlin, and `Int.random(in:using: &rng)` is `rng.nextInt(range)`. They draw different numbers, so swapping them changes every puzzle after that point. The order of the draws matters too.

## Where they differ, and why

### Missing on Android

| Missing | Why | What it would take |
|---|---|---|
| Duel and Party (the Multiplayer button) | They run on Game Center's matchmaking, which is Apple only. Google shut down its equivalent (real-time multiplayer in Play Games Services) in 2020, so there's nothing to swap in | A small server that both apps talk to. That would also let iPhones and Androids play each other |
| Leaderboards, for the modes and the dailies | Game Center again | Play Games Services has leaderboards. It needs a Play Console project and an ID per board. Scores would be separate from iOS's; one shared board would need a server |

So Android's home screen has Solo across the full width with Daily and Practice under it, and no Multiplayer or leaderboard button. Scores stay on the phone.

If you change duel or party rules on iOS, there's nothing to port. The "Points" rules a duel uses are in Android's models all the same (`MiniGameRules.scored`), to keep the files alike.

### Different because the phones are

| | iOS | Android |
|---|---|---|
| Font | SF Rounded | The phone's own font. Android has no rounded system font, and SF can't be used outside Apple's platforms |
| Symbols | SF Symbols | Material icons, the closest match for each (`Style.kt`) |
| Going back | On-screen buttons | Also the Back button or gesture. In a run it pauses first, and it closes menus and Practice |
| Vibration | Taps from the system's feedback generators | The nearest system effects; how they feel varies a lot by phone (`AndroidHaptics.kt`) |
| Sounds | AVAudioEngine | The same synthesised sounds through SoundPool. Some phones add a slight delay |
| Large text setting | Follows it | Follows it up to 115%. Android goes to 200%, which pushes boards off the screen |
| Less motion | Reduce Motion | "Remove animations" |
| Screen sizes | iPhones only | Anything. Tablets show a phone-width game in the middle |
| Leaving mid-run | The run waits | The run waits, but Android closes background apps sooner, which loses it |
| Saved scores | UserDefaults | SharedPreferences, restored by Android's backup |
| Oldest system | iOS 18 | Android 8.0 |

### Different in how they're released

| | iOS | Android |
|---|---|---|
| Steps | `docs/TESTFLIGHT.md`, `RELEASE_TODO.md` | `android/PLAY_STORE.md` |
| Build number | TestFlight build | `versionCode`. The two are unrelated |
| Test builds | Replace the store app | Install beside it: "Thumbs Debug", and "Thumbs Preview" at full speed |
| Debug options | Launch arguments | The same ones, in an `args` extra. No `-autoplay`, `-duelBot` or `-partyBots` |

**When you add a difference on purpose, add it here.** Anything that differs and isn't on this page is a bug.
