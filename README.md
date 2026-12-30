<img src="App/Assets.xcassets/AppIcon.appiconset/icon_128@2x.png" width="128" alt="">

# UltiNotch

Free, open source (MIT) macOS app that turns the MacBook notch into a Dynamic Island style command surface. Live activities, widgets and utilities in one quiet, fast app. Non-notch displays get a floating island.

## Download

Free, from [the website](https://vannaenae.github.io/Ulti-notch/) or the [Releases page](https://github.com/vannaenae/Ulti-notch/releases). Open the DMG and drag UltiNotch to Applications.

The app is signed and notarised by Apple. If macOS blocks it, you have a preview from before `v0.3.0-preview.8`: download the latest one.

## Build from source

```bash
brew install xcodegen
xcodegen generate
open UltiNotch.xcodeproj
```

**What works:** system-wide Now Playing with artwork and scrubbing, volume and brightness HUD, calendar with meeting countdown, a prompter, Apple Reminders in plain words, a quick note (⌃⌥N), synced lyrics, file tray with convert and compress, a page of Mac controls (keep awake, dark mode, mute, lock, capture, colour picker, your own shortcuts), clipboard history, download progress, Granola meeting notes, headphones with their battery, mute in meetings, command palette (⌥Space), timer, camera mirror, battery, window snapping (drag to the notch, or ⌃⌥← ⌃⌥→ ⌃⌥↩; a window in full screen stays as it is), Claude Code and Codex steps, status and approvals, and how much of your Claude and Codex plans is used.

| Doc | What it covers |
|---|---|
| [`docs/SCOPE.md`](docs/SCOPE.md) | Scope and assumptions |
| [`docs/PHASE1_PLAN.md`](docs/PHASE1_PLAN.md) | Phase 1 features: Droppy parity, simpler  |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Architecture, module protocol, folder structure |
| [`docs/APP_STORE.md`](docs/APP_STORE.md) | The App Store edition and how to upload it |
| [`docs/RISKS.md`](docs/RISKS.md) | Technical risk research (Now Playing, HUD, windows, glass, permissions) |
| [`docs/TECH_DEBT.md`](docs/TECH_DEBT.md) | Running technical debt list |
| [`docs/testing/MANUAL_TEST_CHECKLIST.md`](docs/testing/MANUAL_TEST_CHECKLIST.md) | Manual UI test checklist |
| [`CHANGELOG.md`](CHANGELOG.md) | Changes |

## Build and test the core

Requires macOS 14.6+ and Xcode 16 or later.

```bash
cd Packages/UltiNotchKit
swift test
```

What the running app costs: `scripts/measure.sh "idle" 60`. It only reads macOS's own figures.

## Requirements

macOS 14.6 or later. Apple silicon first.
