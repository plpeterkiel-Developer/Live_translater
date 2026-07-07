# LiveTranslater

A local macOS menu-bar app that reads Danish subtitles aloud as they appear
on screen, so a child who can't read yet can follow an English-language
documentary that only has Danish subtitles (no Danish audio track).

It does **not** capture or translate audio, and it does not decrypt or
intercept any video stream. It watches a small screen region you point it
at (where the subtitle text appears in your browser), reads the Danish text
there with on-device OCR, and speaks it aloud with the built-in macOS Danish
voice — all fully offline.

You mute the video's own audio yourself; the app doesn't touch it.

## Requirements

- A Mac with Xcode 15+ / Swift 5.10+ toolchain (this project cannot be built
  or run outside macOS — there is no Linux or Windows path).
- macOS 14 (Sonoma) or later.
- Safari or Chrome, with a documentary that has a Danish subtitle track
  turned on.

This repository was authored in an environment without access to macOS or
Xcode, so the Swift code has not been compiled or run yet. Build it on your
Mac and expect to fix any small compiler issues that show up — see
"Known risks / what to check first" below.

## Building

```sh
cd LiveTranslater
swift build
```

Or open the folder in Xcode (`File > Open...` and select the folder — Xcode
opens `Package.swift` as a project directly) and run the `LiveTranslater`
scheme.

## One-time setup on first run

1. Launch the app. It appears only as a small icon in the menu bar (no Dock
   icon, no main window).
2. macOS will prompt for **Screen Recording** permission the first time it
   tries to capture — this is required for reading the subtitle region.
   Grant it in **System Settings > Privacy & Security > Screen Recording**,
   then relaunch the app (Xcode re-signs the app on every build during
   development, which can make macOS ask again — that's expected while
   iterating).
3. No model downloads are required: Vision's OCR and the built-in Danish
   voice ("Sara") both ship with macOS. Optionally, for better speech
   quality, download an Enhanced Danish voice via **System Settings >
   Accessibility > Spoken Content > System Voice > Manage Voices...** — the
   app will prefer it automatically if present.

## Using it

1. Start playing the documentary in Safari/Chrome with Danish subtitles
   turned on, and mute the video yourself.
2. Click the menu-bar icon > **Calibrate…**. A draggable rectangle overlay
   appears over the browser window; drag/resize it over the area where the
   subtitles appear. A small preview HUD shows the OCR'd text live — confirm
   it's reading real Danish text before continuing.
3. Click **Finish Calibration**, then **Start**.
4. If you move or resize the browser window, or the subtitles stop being
   read correctly, re-run **Calibrate…**.

## Project layout

```
Sources/LiveTranslater/
  App/          App entry point, menu-bar-only setup (NSApp.setActivationPolicy(.accessory))
  Capture/      ScreenCaptureKit-based cropped screenshot capture (ScreenCapturer, WindowPicker)
  OCR/          OCREngine protocol + VisionOCREngine (Vision framework text recognition)
  Pipeline/     SubtitleStateTracker (debounce), SpeechQueueController (pacing), PipelineController (tick loop)
  Speech/       SpeechEngine protocol + AVSpeechEngine (AVSpeechSynthesizer, Danish voice selection)
  Calibration/  Draggable overlay window + live OCR preview, UserDefaults persistence
  UI/           Menu-bar status item and controls
Tests/LiveTranslaterTests/
  SubtitleStateTrackerTests.swift   unit tests for the debounce logic (no macOS APIs needed, run anywhere)
  OCRAccuracyTests.swift            Phase 0 gate: measures Vision's Danish OCR accuracy against real screenshots
DevAssets/sample_subtitle_screenshots/   put your own captured PNG + ground-truth .txt pairs here
```

## Known risks / what to check first (do these before relying on the app)

1. **Vision's Danish OCR accuracy is unverified.** Apple's documented
   supported-language list for `VNRecognizeTextRequest` does not clearly
   list Danish, unlike some of its other frameworks. This needs to be
   checked empirically on your Mac:
   - Capture ~20-30 real screenshots of Danish subtitles from an actual
     documentary (light and dark backgrounds, one and two-line subtitles).
   - Save each as `DevAssets/sample_subtitle_screenshots/<name>.png`, and
     write out what the subtitle actually says as
     `DevAssets/sample_subtitle_screenshots/<name>.txt` (same basename).
   - Run `swift test --filter OCRAccuracyTests` (or run it in Xcode). It
     prints a character error rate for several language-code/correction
     settings (`da-DK`, `da`, `nb-NO`, automatic) so you can see which
     setting the `VisionOCREngine` in `Capture`/`Pipeline` should default to.
   - If none of them give usable accuracy, the fallback documented in the
     plan is swapping in a Tesseract-based `OCREngine` (e.g. via
     `SwiftyTesseract` + the `dan.traineddata` language pack) — the
     `OCREngine` protocol is the seam for that; nothing else would need to
     change.
2. **This hasn't been compiled yet.** ScreenCaptureKit and Vision APIs can
   have small signature differences across SDK versions — if `swift build`
   surfaces type errors, they should be narrow (e.g. an argument label or
   availability annotation), not structural.
3. **Screen Recording permission during development**: expect to re-grant
   it after rebuilds until you have a stable signed build.
4. **Window matching**: `WindowPicker` currently offers the first matching
   window it finds (preferring Safari/Chrome). If you have multiple browser
   windows/tabs open, you may want to make the picker UI show a list to
   choose from — this is a small, contained change in
   `Sources/LiveTranslater/UI/StatusItemController.swift`.

## What's intentionally not built (deferred, see plan)

- No dubbing/audio-ducking of the original English track — this app never
  touches audio playback, only reads subtitle text and speaks Danish.
- No settings UI, no multi-language support, no multi-monitor picker.
- No alternate OCR/TTS backends beyond Vision + AVSpeechSynthesizer unless
  Phase 0 testing shows they're needed.
