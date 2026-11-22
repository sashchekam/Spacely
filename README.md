<p align="center">
  <img src="App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="96" height="96" alt="Mint ribbon folded into an S on a dark teal background">
</p>

<h1 align="center">Spacely</h1>

<p align="center">
  Make room on your iPhone or iPad by compressing photos and videos in your library.
</p>

<p align="center">
  <strong>iOS &amp; iPadOS 17+</strong> · Swift 6 · SwiftUI · In development
</p>

## See Spacely in action

<table align="center">
  <tr>
    <th scope="col">Estimate savings</th>
    <th scope="col">Choose a preset</th>
    <th scope="col">Compare quality</th>
  </tr>
  <tr>
    <td align="center"><a href="docs/screenshots/overview.png"><img src="docs/screenshots/overview.png" width="228" alt="Library overview with estimated savings for videos, RAW photos, screenshots, and other photos"></a></td>
    <td align="center"><a href="docs/screenshots/compression.png"><img src="docs/screenshots/compression.png" width="228" alt="Video compression settings with a savings estimate, quality presets, and options for saving originals"></a></td>
    <td align="center"><a href="docs/screenshots/comparison.png"><img src="docs/screenshots/comparison.png" width="228" alt="Video preview with a draggable divider between the original and compressed frames"></a></td>
  </tr>
</table>

The screenshots show the English interface on an iPhone 17 Pro simulator with sample data.

## What it does

- **Find files worth compressing.** Scan your photo library, see estimated savings by category, or pick individual items.
- **Choose how much space to save.** Pick a compression preset and inspect a zoomable before-and-after preview of a photo or video frame.
- **Work through a batch.** Compress photos, videos, and Live Photos on-device. Track progress, resume an interrupted batch, and retry individual failures.
- **Decide what to keep.** Save compressed copies alongside the originals, or confirm removal of the originals after the compressed versions are saved to Photos.
- **Check savings from the Home Screen.** A widget shows estimated savings, and quick actions open a category or the photo picker.

Spacely supports English, French, German, Russian, Simplified Chinese, and Spanish.

## Run locally

Use Xcode 26 (tested with 26.0.1), Tuist 4, and an iOS Simulator runtime. The commands below use iOS 26.0 by default.

```bash
tuist install
scripts/sim.sh run -r overview --mock --lang en --show
```

The simulator build runs without signing. The `--mock` flag loads a sample library, so you can explore immediately. For an Xcode build, run `tuist generate --no-open`, open `Spacely.xcworkspace`, and select the `Spacely` scheme.

For device signing, copy the example to `Configurations/Signing.local.xcconfig` and set `DEVELOPMENT_TEAM`. [Signing example](Configurations/Signing.local.xcconfig.example)

The app reads its Firebase configuration from `App/Resources/GoogleService-Info.plist`. Mock runs use local defaults.

## Develop and test

```bash
scripts/sim.sh open browser/videos
scripts/sim.sh test
scripts/sim.sh uitest
scripts/sim.sh integration
scripts/lint.sh
```

The simulator script opens screens by route, runs Swift Testing and XCTest suites, and captures screenshots. Integration tests exercise PhotoKit through the app. Linting uses SwiftLint.

Run `scripts/sim.sh run --mock --lang en --show` to see the S ribbon compress and move into the savings card at launch. Add `--access notDetermined` to see it transition into the onboarding illustration.

To regenerate the default, dark, and tinted icons and the shared launch mark, run `scripts/app-icon.sh` with `rsvg-convert` (librsvg) available.

| Path | Purpose |
| --- | --- |
| [`App/`](App/) | App entry point, dependency setup, widgets, and UI and integration tests |
| [`Modules/Features/`](Modules/Features/) | SwiftUI screens and reducers built with The Composable Architecture |
| [`Modules/Core/`](Modules/Core/) | Library scanning, media compression, the queue, and persistence |
| [`Modules/UI/`](Modules/UI/) | Shared design system and UI components |

See [the development plan](PLAN.md) for implementation notes, [`AppRoute`](Modules/Features/AppFeature/Sources/AppRoute.swift) for available routes, and [the analytics catalog](docs/analytics/README.md) for event definitions.
