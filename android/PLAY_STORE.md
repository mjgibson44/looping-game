# Releasing on Google Play

What's left before Two Thumbs Up can go on Google Play, in order. The app side is set up; most of what's left needs a person with the Play Console account. Google's rules were checked in December 2026.

## 1. Decide who publishes it
- [ ] Pick whose Play Console account it goes under (a one-time $25 fee). The name on the account is shown on the listing.
- [ ] **A personal account opened after 13 November 2023 must run a closed test first:** at least 12 testers, opted in for 14 days in a row, before Google allows a public release ([rules](https://support.google.com/googleplay/android-developer/answer/14151465)). Organisation accounts don't, but need a D-U-N-S number. Start on this early: it's the longest wait.
- [ ] Settle the app id, `com.mgibson.loopinggame` (the same as on iOS). It can never change once published.

## 2. Make the upload key
Once, on your own computer:

```sh
keytool -genkeypair -v -keystore upload.jks -alias upload -keyalg RSA -keysize 2048 -validity 10000
```

Keep `upload.jks` and its passwords in a password manager, and **never commit them**. Then create `android/keystore.properties` (git ignores it):

```properties
storeFile=/full/path/to/upload.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

CI can use the environment variables `ANDROID_KEYSTORE_FILE`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD` instead. Leave Play App Signing on in the Console: Google then holds the real signing key, and a lost upload key can be replaced.

## 3. Build it
```sh
./gradlew :core:test :app:lintDebug
./gradlew :app:bundleRelease -PversionCode=1     # app/build/outputs/bundle/release/app-release.aab
```

`versionCode` must go up with every upload. The version name comes from `MARKETING_VERSION` in `../project.yml`.

- [ ] Try the shrunk code on a real phone, not only a debug build: shrinking can break things that work in debug. `./gradlew :app:installPreview` installs it as "Thumbs Preview", without the upload key. CI attaches the same APK to every run.

## 4. Test on phones
Not done yet: the app has only run on the JVM (the desktop build, and Robolectric, which opens every game).
- [ ] Every game at tiers 1 and 6, on a small phone and a tall one
- [ ] The timing games (Beat Tap, Piano, Echo, Keep Count): is the sound late?
- [ ] Two fingers at once: Ice Cold Beer's two joysticks, Jumper
- [ ] Vibration, mute, dark mode, gesture and button navigation
- [ ] A call or a switch to another app in the middle of a run
- [ ] A finished daily can't be replayed, also after closing the app
- [ ] The icon, themed icon and splash screen

## 5. Fill in the Play Console
- [ ] **Listing:** text in `store/LISTING.md`, icon `store/graphics/icon.png` (512×512) and feature graphic `store/graphics/feature.png` (1024×500).
- [ ] **Screenshots:** at least 2, taken on a phone. Don't reuse the iPhone ones: they show Apple's font and the Multiplayer button.
- [ ] **Privacy policy URL:** https://www.mjgibson.com/two-thumbs-up/privacy/. Read it first and check that it also covers Android.
- [ ] **Data safety:** no data collected, none shared. The app has no internet permission.
- [ ] **Ads:** none. **App access:** no login.
- [ ] **Content rating:** fill in the questionnaire (no violence, no user content, no purchases).
- [ ] **Target audience:** including under-13s brings in Google's Families rules.
- [ ] **Category:** Game → Casual or Puzzle. Price and countries: match iOS.

## 6. Release
1. Internal testing: upload the `.aab` and try it from the Play Store.
2. Closed testing, if section 1 says so.
3. Read the pre-launch report, which runs the app on Google's own phones.
4. Production, to a share of players first.

## Every year
Google raises the Android version that new apps and updates must target each August. The app targets Android 16 (API 36), which has been [required since 31 August 2026](https://support.google.com/googleplay/android-developer/answer/11926878).
