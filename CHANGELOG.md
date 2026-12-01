# Changelog

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions follow SemVer once the first build ships.

## [Unreleased]

### Added
- File Tray: drop files on the notch, drag them out later. Quick Look, AirDrop, Compress, Show in Finder, Remove, Undo. Remembers files across launches (references only, no copies).
- Clipboard History: last 50 copies in memory, search, pin, click to copy again, Clear with Undo. Password-manager copies are never stored.

### Changed
- Live activity is slimmer: 36pt either side of the notch instead of 70pt.

## [0.1.0-preview.1] - 2026-11-28

### Added
- First runnable app: island on every display (hardware notch or floating), hover/click/swipe, Battery and Now Playing (Music, Spotify) modules, menu bar item, Settings with per-module toggles.
- Release workflow: pushing a `v*` tag, or clicking **Run workflow** in GitHub Actions and typing a version, publishes an ad-hoc signed DMG to GitHub Releases.
- Architecture doc, scope and assumptions, technical risk research.
- `UltiNotchKit` Swift package:
  - `NotchCore`: module descriptor and permission model, live activity model and arbitration (`ActivityBoard`), island state machine, notch geometry, reference-counted `ServiceRegistry`, `ModuleHost` lifecycle.
  - `NotchModuleKit`: SwiftUI `NotchModule` protocol, with shelf widgets and command palette actions (`CommandDescriptor`).
  - Unit tests for all of the above (Swift Testing).
- CI: build and test on a GitHub-hosted macOS runner.

### Decided
- Open source under MIT.
- v2 brief adopted: Droppy parity, intuitiveness first. Phase 1 plan in `docs/PHASE1_PLAN.md` (awaiting approval).
- Ulti Notch is free and distributed from GitHub Releases, with Sparkle auto-updates and a Homebrew tap. Distribution plan in `docs/ARCHITECTURE.md` §12.
