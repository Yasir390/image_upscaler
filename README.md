# Image Upscaler (com.yaara.image_upscaller)

Free, unlimited AI photo enhancer for Android. Every AI model runs **on the phone**:
no server, no per-image cost, and photos never leave the device.

## Features (v1)
- **Upscale** ×2 / ×4 / ×8 (Real-ESRGAN, tiled so any image size fits in memory)
- **Face enhance**, the "Remini effect" (GFPGAN v1.4 + ML Kit face detection, aligned and feather-blended)
- **Colorize** black & white photos (DDColor; chroma predicted at 512px, full-res luminance kept)
- **Anime / Art** mode (Real-ESRGAN anime 6B)
- **Max quality / Fast** modes (Fast = realesr-general-x4v3), with a per-phone time estimate that learns from each job
- fp16 models on phones with ARMv8.2 half-precision math (~1.5× faster), fp32 fallback otherwise
- Before/after slider, zoom view, save full-res to the gallery, share, local history
- One-time in-app model download (tap Download): progress, pause/resume, size-checked; then fully offline
- Settings: face strength, max output size (16/32/48 MP), JPG/PNG, JPG quality, NNAPI acceleration (beta)

## Architecture
```
lib/                      Flutter UI (black + red theme)
  core/engine.dart        MethodChannel/EventChannel bridge to Kotlin
  core/models.dart        Model registry + kModelBaseUrl (fp32/fp16 files, sizes, speed defaults)
  core/model_manager.dart Download (resumable), verify size, delete models
  ui/download_sheet.dart  The Download screen shown on first Enhance
  core/speed_profile.dart Learns this phone's speed, estimates job time
  ui/                     Home, Editor, Processing, Result, History, Settings
android/app/src/main/kotlin/com/yaara/image_upscaller/
  MainActivity.kt         Channels, background worker, keeps screen on
  engine/OrtModel.kt      ONNX Runtime session (4 threads, CPU; optional NNAPI)
  engine/Benchmark.kt     Debug-only speed test (adb ... --es bench <files>)
  engine/TiledUpscaler.kt Overlapping tiles, edge clamping, any output size
  engine/FaceRestorer.kt  ML Kit landmarks -> FFHQ alignment -> GFPGAN -> paste back
  engine/Colorizer.kt     DDColor + Lab color math
  engine/EnhancePipeline.kt  decode (EXIF) -> colorize -> upscale -> faces -> save
tools/prepare_models.py   Builds and verifies all ONNX models
```

## AI models (downloaded in the app)
The APK is ~63 MB. On first use the app shows a **Download** screen and fetches only the models
that feature needs, in the variant the phone supports (fp16 or fp32), into app storage.

Hosted at: **https://huggingface.co/yasir390/image-upscaller-models** (public), set as
`kModelBaseUrl` in `lib/core/models.dart`. The app checks each file's exact size, so if you
replace a model, update its `fp32Bytes` / `fp16Bytes` in `models.dart` too.

To rebuild the files on another PC (Python 3.10+), then upload them:
```
python -m venv venv
venv\Scripts\pip install torch --index-url https://download.pytorch.org/whl/cpu
venv\Scripts\pip install onnx onnxruntime onnxscript onnxconverter-common numpy huggingface_hub
venv\Scripts\python tools\prepare_models.py --out build_models
hf auth login
hf upload yasir390/image-upscaller-models build_models . --include "*.onnx"
```

## Run / build
```
flutter run
flutter build appbundle        # for Play Store
flutter build apk --release --split-per-abi   # install app-arm64-v8a-release.apk on phones
```
Release builds use `android/app/proguard-rules.pro`: without its keep rules R8 strips
ONNX Runtime / ML Kit classes and enhancing fails only in release.
`android/gradle.properties` sets `kotlin.incremental=false` because the project (D:) and the
pub cache (C:) are on different drives, which breaks Kotlin's incremental caches.

## Licenses
Real-ESRGAN: BSD-3-Clause. GFPGAN: Apache-2.0. DDColor: Apache-2.0. ONNX Runtime: MIT.
ML Kit face detection: Google ML Kit terms. All of these allow a free (or ad-supported) app.
Do **not** swap in CodeFormer: its license is non-commercial.

## Before publishing
- Add a release signing config (`android/app/build.gradle.kts`, currently signs with the debug key).
- Replace the launcher icon (e.g. with `flutter_launcher_icons`).
- Tested so far: x86_64 emulator and a Redmi (Helio G85, 6 GB). Also test a flagship and a very old ARMv8.0 phone (fp32 path).
- Write a privacy policy (simple: no data collected, photos stay on the device).
