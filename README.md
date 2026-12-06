# Kinetik Camera

**Tactile 3D Pro Photography, Live 3D LUT Grading, Pro Video & Non-Destructive Photo Lab**

Kinetik Camera brings physical camera ergonomics to mobile photography and cinema. Every surface responds to device tilt via accelerometer-driven specular lighting, every dial clicks with low-latency mechanical acoustics and micro-haptics, and every frame is graded on-device using 33×33×33 3D LUTs and filmic tone curves—with **zero cloud uploads, zero ads, and zero telemetry**.

---

## Key Features

- **Tactile 3D Hardware Chassis**: Tilt-reactive beveled body (`Anodized Aluminum`, `Brushed Titanium`, `Soft Ceramic`, `Translucent Poly`, `Classic Leatherette`), corner Torx fasteners, knurled Style and Exposure/Action dials, mechanical toggle switches, lens counter turret (`0.5x`, `1x`, `3x`, `FRONT`), and a coin-machined shutter button with burst halo and video REC morph.
- **12 Built-in 3D Film LUTs + Custom Recipes**: Ships with `Zero`, `Kinetik Cine`, `Portra 400`, `Koda 64`, `Chrome`, `Tokyo Mono`, `AgBr Expired`, `800T Night`, `Deakins`, `Altman 70s`, `Velvia 50`, and `Cross XPro`, plus full `.cube` LUT import/export and custom Film Recipes.
- **Pro Capture Pipelines**: `NaturalRAW` (filmic highlight rolloff, organic grain, zero AI sharpening), `ProRAW`, and `Basic`, optional simultaneous `.DNG` RAW capture, Auto Exposure Bracketing (`±1 EV`, `±2 EV`), self-timer (`3s`, `10s`), aspect ratios (`4:3`, `3:2`, `16:9`, `1:1`, `65:24` XPan), and embedded EXIF Film Recipe tags.
- **Pro Video**: `4K UHD` / `1080p HD` at `24`, `30`, or `60 fps` with stabilization, microphone audio recording, tally LED, and live audio peak meter.
- **Optical Viewfinder Aids**: Real-time 32-bin RGB + Luma histogram with clipping LEDs, dual-axis horizon level (snaps emerald within `±1°`), Sobel GPU focus peaking, exposure zebra stripes, composition grids, and a calibrated radial manual focus ring with 2.5× magnifier loupe.
- **Non-Destructive Photo Lab**: Full darkroom editor with real-time GLSL shader preview, hold-to-compare, draggable split-screen wipe, Light & Color sliders, Film FX (grain, halation, vignette), Crop & Geometry, Copy/Paste Recipe, and full-resolution isolate export.
- **Colorway Studio & QR Skin Sharing**: 10 industrial presets, 6-channel Custom Mixer, 5 chassis materials, die-cut camera stickers, and `KINETIK1:...` QR code skin sharing & import.
- **52-Week Shooting Activity Heatmap**: Contribution grid colored by your active colorway accent, daily shooting streaks, favorite style, most used lens, and daily log.
- **Respect Hardware Mute Switch**: Automatically silences shutter, dial, and focus audio when your phone's hardware ringer/mute switch is engaged.

---

## Architecture

Kinetik Camera combines a reactive Flutter hardware UI, Impeller GLSL fragment shaders, an isolate-backed full-resolution processor, and custom native camera/audio plugins:

```text
lib/
├── main.dart / app.dart                # Root app shell & dark hardware theme
├── core/
│   ├── models/                         # CameraSettings, CameraColorway, FilmStyle, ShootingState, PhotoEntry
│   ├── lut/                            # CubeLut (33³), CubeLutParser, BuiltinLuts, LutTextureCache (1089×33 RGBA8)
│   └── engine/
│       ├── camera_controller.dart      # KinetikCameraController state & capture lifecycle
│       ├── camera_platform.dart        # MethodChannel ('com.kinetik.camera/engine') & EventChannel ('com.kinetik.camera/telemetry')
│       ├── photo_processor.dart        # Isolate-based full-res JPEG/EXIF/LUT/grain/halation renderer
│       ├── tilt_lighting.dart          # Low-pass accelerometer tilt lighting & attitude telemetry
│       ├── haptic_sound_engine.dart    # Haptics + acoustic cue dispatcher honoring mute switch
│       ├── storage_service.dart        # SharedPreferences persistence
│       ├── file_store*.dart            # Cross-platform file storage (IO & Web)
│       └── synthetic_sensor.dart       # Procedural viewfinder & capture fallback (Web/Desktop/Tests)
├── widgets/                            # TactileChassis, KnurledDial, TactileToggleSwitch, TactileShutterButton,
│                                       # PrecisionFocusRingOverlay, ViewfinderOverlays, HistogramWidget, ShaderPreview
└── features/
    ├── onboarding/                     # 3-step tactile onboarding & permissions
    ├── camera/                         # Main viewfinder & PhotoReviewOverlay
    ├── gallery/                        # Film Roll browser & EXIF PhotoViewer
    ├── photo_lab/                      # Non-destructive darkroom editor
    ├── styles/                         # StylesManagerScreen (reorder, tune, recipes, .cube import/export)
    ├── studio/                         # ColorwayStudioScreen (3D preview, presets, mixer, stickers, QR)
    ├── activity/                       # ActivityHeatmapScreen (52-week heatmap & streaks)
    └── settings/                       # SettingsScreen (capture, pro video, acoustics, aids, privacy)

shaders/
├── live_camera_pipeline.frag           # Real-time 3D LUT + highlight rolloff + grain + halation + peaking + zebra
└── photo_lab_pipeline.frag             # Photo Lab shader with vibrance & split-screen wipe (u_splitX)

android/app/src/main/kotlin/com/kinetik/kinetik_camera/
├── MainActivity.kt                     # Registers ProCameraPlugin & intercepts physical volume shutter keys
├── ProCameraPlugin.kt                  # Camera2 surface texture, manual ISO/shutter/WB/focus, DNG RAW, MediaRecorder
└── CameraAudioPool.kt                  # Low-latency SoundPool with ringer-mode mute detection

ios/Runner/
├── AppDelegate.swift                   # Registers ProCameraPlugin
├── ProCameraPlugin.swift               # AVFoundation session, FlutterTexture frames, DNG RAW, Pro Video, volume shutter
└── CameraAudioPool.swift               # AVAudioPlayer pool switching .ambient vs .playback for hardware mute respect
```

### Rendering Parity (Shader + CPU Isolate)

- **Live Viewfinder & Photo Lab**: `LutTextureCache` packs any 33×33×33 `CubeLut` into a `1089 × 33` RGBA8 horizontal strip texture (`b * 33 + r` along X, `g` along Y). Both `shaders/live_camera_pipeline.frag` and `shaders/photo_lab_pipeline.frag` perform hardware bilinear + manual blue-slice trilinear interpolation in Impeller.
- **Full-Resolution Export**: `PhotoProcessor.processAsync` runs in a background Dart isolate via `compute()`, executing the exact same exposure, filmic highlight knee, WB, contrast, saturation/vibrance, trilinear 3D LUT lookup, halation, deterministic midtone-weighted grain, vignette, geometry transforms, and JPEG EXIF embedding (`KINETIK|style=...|int=...|exp=...|grain=...`).

---

## Prerequisites

- **Flutter SDK**: `3.50+` (Dart `3.14+`)
- **Android**: Android SDK (`compileSdk 36`, `minSdk 26`, `targetSdk 35`), JDK 17
- **iOS**: macOS with Xcode 16+ and CocoaPods (`gem install cocoapods`)

---

## Building the Android APK

1. Fetch Dart and Flutter dependencies:
   ```bash
   flutter pub get
   ```
2. Run a debug build on a connected Android device:
   ```bash
   flutter run
   ```
3. Build a release APK (or split per ABI for smaller downloads):
   ```bash
   flutter build apk --release
   # Optional per-ABI builds:
   flutter build apk --release --split-per-abi
   ```
   The compiled APK will be written to `build/app/outputs/flutter-apk/app-release.apk`.

> **Signing note**: `android/app/build.gradle.kts` uses the debug signing config for release builds out of the box so local verification works immediately. Configure a release `signingConfig` and `key.properties` before Play Store distribution.

---

## iOS Xcode Setup

1. Fetch Flutter packages and generate iOS plugin metadata:
   ```bash
   flutter pub get
   ```
2. Install CocoaPods dependencies inside `ios/`:
   ```bash
   cd ios && pod install
   cd ..
   ```
3. Open the Xcode **workspace** (always open `.xcworkspace`, **not** `.xcodeproj`, so CocoaPods frameworks link properly):
   ```bash
   open ios/Runner.xcworkspace
   ```
4. In Xcode:
   - Select the **Runner** target → **Signing & Capabilities**.
   - Choose your Apple Developer **Team** and set a unique **Bundle Identifier** if deploying to a physical iPhone/iPad.
   - Verify camera, microphone, photo library, and motion usage strings in `ios/Runner/Info.plist`.
5. Run on a physical iOS device (recommended for AVFoundation hardware lenses, DNG RAW, and mute-switch acoustics):
   ```bash
   flutter run --release
   ```

---

## `.cube` 3D LUT Import & Export Guide

Kinetik Camera supports standard **Adobe `.cube` 3D LUT** files:

- **Supported Grid Sizes**: `17×17×17`, `32×32×32`, `33×33×33`, `64×64×64`, and `65×65×65` (automatically trilinearly resampled to `33³` for GPU shader upload). Note that `LUT_1D_SIZE` 1D LUTs are rejected with an error.
- **Supported Directives**: `TITLE`, `LUT_3D_SIZE`, `DOMAIN_MIN`, `DOMAIN_MAX`, and `#` comments.
- **Importing a `.cube` File**:
  1. Open **Settings → Film Styles & .cube LUTs** (or tap the Styles shortcut from the Style Dial popover).
  2. Tap **Import .cube LUT** and select any UTF-8 `.cube` file from Files, Drive, or iCloud.
  3. The LUT is validated, normalized to `33³`, saved locally, and immediately mounted onto your physical Style Dial.
- **Exporting Any Style as `.cube`**:
  - Expand any built-in style, custom Film Recipe, or imported LUT in **Film Styles & LUTs** and tap **Export .cube** to share a standard `33×33×33` Adobe `.cube` file.

---

## Verification

Run static analysis and the unit test suite:

```bash
flutter analyze
flutter test
```
