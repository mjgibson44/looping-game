# Looping for Android

The Android version of Looping, written in Kotlin with Jetpack Compose. It plays the same 29 mini games
with the same rules as the iOS app (see `../CLAUDE.md` for the game's design). Not included yet: Duel
(the iOS version runs on Game Center) and online leaderboards. Best scores are kept on the device.

New here? `GETTING_STARTED.md` walks through installing the tools, running the app on a phone and
finding your way around the code.

## Layout

| Folder | What | Built by |
|---|---|---|
| `core/` | Pure Kotlin: the run (`RunSession`, tiers, modes, game cycle), stats, sound synthesis, and every game's generator and model. Unit tested on the JVM. | `:core` |
| `ui/src/` | The Compose UI: theme, components, screens and every game's view. Not a module of its own: its sources are compiled by both `:app` and `:desktop`. | `:app`, `:desktop` |
| `app/` | The Android app: `MainActivity`, storage (SharedPreferences), vibration, sound (SoundPool), icon. | `:app` |
| `desktop/` | The same UI on the desktop (Compose for Desktop), for quick checks and headless screenshots without an Android device. | `:desktop` |

Each game is split like on iOS:
- `core/src/main/kotlin/com/mgibson/loopinggame/games/<name>/`: `<Name>Generator.kt` (a pure function of difficulty and `SeededRNG`) and `<Name>Model.kt` (the game state, with `step(dt)` for real-time games).
- `core/src/test/kotlin/com/mgibson/loopinggame/games/<name>/<Name>Test.kt`: unit tests.
- `ui/src/com/mgibson/loopinggame/games/<name>/<Name>View.kt`: `@Composable fun <Name>View(ctx: MiniGameContext)`.
- `core/.../core/MiniGameRegistry.kt` holds each game's title and reward; `ui/src/.../games/GameViews.kt` maps each game to its view.

## Building

Open this folder (`android/`) in Android Studio, or from the command line with the Android SDK installed
(`ANDROID_HOME` set, or `sdk.dir` in `local.properties`):

```sh
./gradlew :app:assembleDebug      # build/outputs/apk/debug/app-debug.apk
./gradlew :app:installDebug       # install on a connected device or emulator
./gradlew :core:test              # unit tests (no SDK needed)
```

Without an Android SDK, Gradle leaves `:app` out and still builds `:core` and `:desktop`.

Debug launch options (the iOS app's launch arguments) go in an `args` extra:

```sh
adb shell am start -n com.mgibson.loopinggame/.android.MainActivity --es args "-practice stacker -tier 3"
```

`-pool <id,id,...>` limits a run to some games; `-startingTime <seconds>` shrinks the starting bank;
`-practice <id> [-tier 1...6] [-rules Timed|Lives|\"Lives Expert\"|Points] [-seed <hex>]` opens a game in Practice (the seed is shown on its result card).

### Desktop build and screenshots

```sh
./gradlew :desktop:run -PappArgs="-practice stacker -tier 3"            # a window (needs a display)
./gradlew :desktop:run -PappArgs="-screenshot out.png -practice stacker -tier 3 -dark -se -time 2 -tap 187,600@1.0"
```

`-screenshot <file>` renders headless. `-dark` is dark mode, `-se` an iPhone SE-sized screen (375×667,
otherwise 390×844), `-time <s>` how long to run first. `-tap x,y@t`, `-hold x,y@t1-t2` and
`-drag x1,y1>x2,y2@t1-t2` touch the screen (points in dp, repeatable); `-frames <dir> [-every <s>]`
also saves a frame every so often.

The desktop build uses Compose for Desktop 1.5, the newest release that resolves from Maven Central
alone; the app uses Jetpack Compose from Google's Maven. Keep the shared UI to API both have.

## Porting notes (Swift → Kotlin)

- `SeededRNG` is the same SplitMix64. `rng.next()` returns a `Long` holding the 64 bits;
  `Int(rng.next() % UInt64(n))` is `rng.nextInt(n)`. `rng.unit()`, `rng.chance(p)` are the same.
  `Int.random(in:using:)`, `randomElement`, `shuffled` become `rng.nextInt(range)`, `rng.pick(list)`,
  `rng.shuffled(list)` (deterministic, not bit-identical to Swift's).
- Swift's `x.rounded()` rounds halves away from zero; Kotlin's `round` doesn't. Use `x.roundedAway()` /
  `x.roundToIntAway()`. `Double.lerp(a, b, t)` / `Int.lerp` are `lerp(a, b, t)`.
- `Tier(difficulty:)` is `Tier.of(difficulty)`; `tier.pick(...)` is the same. `CGPoint` math is `Vec2`.
- Models are classes ported from structs. Where Swift copies a model (`var copy = model`), give the
  class a `copy()` that copies every field; keep collections as read-only lists that get replaced, so
  a copy never shares state.
- In a view, hold the model with `val game = rememberModel { ... }`, read `game.model` (in composition
  or a `Canvas`), and change it only through `game.update { ... }`, which redraws. Real-time games use
  `GameLoop(running = ...) { dt -> game.update { step(dt) } }`, which runs at a fixed 120 Hz and stops
  during the run's Ready beat.
- Compose skips a child composable whose parameters are the same objects as last time, and the model is
  always the same object. So don't pass `game.model` to a child composable: pass `game` (the
  `ModelState`) and read `game.model` inside it, or pass plain values. Reading it inside a `Canvas` is fine.
- `ctx.finish(...)` is called exactly once, usually from a `LaunchedEffect(model.outcome)`;
  `Task.sleep` becomes `delay`.
- Colours: `Theme.*` (and `SystemColors.*` for the few games that need several colours) adapt to dark
  mode, including inside a `Canvas`. Text sizes: `AppFont.*` match iOS's text styles.
