# Build pentru Android și iOS

Verificat cu Godot 4.8.stable pe macOS. Ce se personalizează (bundle ID, Team ID, versiuni, chei) e în [CONFIG.md](../CONFIG.md).

## Ce trebuie instalat

| Ce | Pentru | De unde |
|---|---|---|
| Template-urile de export Godot **4.8.stable** (Android + iOS) | ambele | Editor → Manage Export Templates → Download and Install. Versiunea trebuie să fie exact cea a editorului. |
| JDK 17 sau mai nou | Android | Temurin / Microsoft OpenJDK |
| Android SDK: platform-tools, build-tools 36.1.0, platform `android-36`, NDK 29.0.14206865 | Android (NDK și platforma doar pentru AAB) | Android Studio → SDK Manager |
| Editor Settings → Export → Android: *Java SDK Path*, *Android SDK Path* | Android | se setează o dată pe fiecare calculator |
| Xcode și un cont Apple Developer | iOS | App Store, developer.apple.com |

Scripturile spun exact ce lipsește:

```bash
queens-gameplay/tools/build_android.sh check
```

```bash
queens-gameplay/tools/build_ios.sh check
```

## Android

APK de test pentru un telefon conectat prin USB (`build/android/Queens-debug.apk`):

```bash
queens-gameplay/tools/build_android.sh
```

AAB pentru Play Console (`build/android/Queens.aab`), cu cheia de upload în mediu:

```bash
queens-gameplay/tools/build_android.sh release
```

- Presetul `Android` folosește template-ul gata compilat. `Android Play Store` folosește Gradle, fiindcă AAB-ul nu se poate face altfel. Scriptul instalează singur proiectul Gradle în `queens-gameplay/android/` (ignorat de git).
- `targetSdk` 36: din 31 august 2026 Google Play cere Android 16 (API 36) pentru aplicații noi și update-uri ([cerința](https://support.google.com/googleplay/android-developer/answer/11926878?hl=en)). `minSdk` 24 e minimul din Godot 4.8.
- Arhitecturi: `arm64-v8a` și `armeabi-v7a`. Singura permisiune e `INTERNET`.
- Texturile se importă și ca ETC2/ASTC (`rendering/textures/vram_compression/import_etc2_astc`).
- Pe ecrane late (tablete, pliabile), Android 16 ignoră blocarea orientării pentru aplicațiile cu target 36. Jocul poate fi deci deschis și în portrait pe o tabletă: de verificat pe device.

## iOS

```bash
queens-gameplay/tools/build_ios.sh
```

Rezultatul e `build/ios/Queens.xcodeproj`. Îl deschizi în Xcode, alegi device-ul și Run. Pentru store rulezi cu `release`, apoi Product → Archive → Distribute App.

- iPhone și iPad, doar landscape (`display/window/handheld/orientation` = sensor landscape).
- Fără cameră, microfon, poze, push, Game Center sau tracking. Datele declarate în privacy manifest sunt în preset, la `privacy/collected_data/*`, și trebuie să rămână la fel ca în `STORE-COMPLIANCE.md`.
- **App Transport Security:** nu adăugăm nicio excepție. ATS nu acoperă `WebSocketPeer`, care folosește socket-uri proprii, deci `wss://` e impus de scriptul de build, nu de iOS.
- `ITSAppUsesNonExemptEncryption=false` e deja în template-ul Godot (folosim doar TLS standard).

## Ce conțin build-urile de mobil

Toate preseturile exclud testele, scenele `*_lab`, `docs/` și `tools/`. Cele de mobil exclud și `addons/godotsteam/`. `SteamManager` observă că lipsește extensia și jocul merge fără Steam.

Verificare fără template-uri și fără telefon: împachetezi doar datele și le rulezi pe desktop.

```bash
godot --headless --path queens-gameplay --export-pack Android /tmp/queens-android.zip
```

```bash
godot --main-pack /tmp/queens-android.zip
```

## Cum arată pe telefon, fără telefon

`tools/touch_audit.sh /tmp/capturi` deschide jocul la cinci mărimi (telefoane 844×390,
800×360 și 667×375 pt, tablete 1024×768 și 1280×800) și verifică ținte de cel puțin
44 pt, text de cel puțin 12 pt, zona sigură, suprapunerile de pe masă și atingerile
(tras, decartat, apăsare lungă, zoom la Valet). Durează cam 35 de secunde.

Pentru o singură fereastră, cu un server local:

```bash
QUEENS_DEVICE=phone QUEENS_POINT_SCALE=2 QUEENS_WINDOW=1688x780 QUEENS_SAFE_AREA=47,0,47,21 QUEENS_QUALITY=mobile godot --path queens-gameplay --windowed
```

`QUEENS_DEVICE` pornește și emularea atingerii din mouse. `QUEENS_KEYBOARD=200` simulează
o tastatură de 200 pt cât timp un câmp de text e activ. Variabilele sunt descrise în
`scripts/device.gd`.

## Starea pe Mac-ul de dezvoltare (23 dec 2026)

Android SDK, JDK 21 și Xcode 27.1 sunt instalate. Exportul se oprește doar din cauza mediului:

- Android: lipsesc `android_debug.apk`, `android_release.apk` și `android_source.zip` din `export_templates/4.8.stable/`; căile Java SDK și Android SDK sunt goale în Editor Settings. Mesajul „Debug keystore not configured” vine tot de aici: Godot își creează singur keystore-ul de debug după ce are calea Java.
- iOS: lipsește `ios.zip` din același folder.
