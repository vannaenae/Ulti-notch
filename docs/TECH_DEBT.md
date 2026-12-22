# Technical debt

Running list. Each item: what, why it's debt, when to pay it.

| # | Item | Why it matters | Pay by |
|---|---|---|---|
| TD1 | No local compile in the agent environment; code verified by CI only | Slower feedback; a CI failure is the first signal | Ongoing — you running `swift test` locally closes the gap |
| TD2 | `ModuleHost.setEnabled` coalesces rapid toggles; a toggle request that arrives mid-transition returns before the final state is applied and can't report a later activation error | Settings UI needs the error to show it | Phase 1 Settings work: expose per-module status (`.starting`, `.active`, `.failed(Error)`) |
| TD3 | `ModuleLifecycle.deactivate()` also runs when `activate` throws part way; modules must be idempotent | Easy to get wrong | Phase 1: add a shared test helper every module test uses |
| TD4 | No "break through suppression" rule: a `.critical` activity (incoming call) can't currently unhide the island in a full-screen app | Calls and agent approvals in Phase 2–3 need it | Before Phase 2 calls module |
| TD5 | Layout defaults (`IslandLayout`) are guesses, not measured | Visual fit on real notches | Phase 1 shell: measure on hardware, record in `docs/testing` |
| TD6 | `ActivityBoard.resolve` sorts on every call (O(n log n)) | Irrelevant at < 20 activities; noted so nobody adds per-frame resolution | Only if profiling shows it |
| TD7 | Islands keyed by `CGDirectDisplayID`, not display UUID | Per-display tuning can't persist across reconnects | When per-display settings land |
| TD8 | Global `mouseMoved` monitor wakes the app on every pointer move (cheap rect check) | Small CPU while the mouse moves; zero when still | Only if Instruments shows it; switch to tracking areas |
| TD9 | Clicks on the transparent part of the window while the pointer is inside the island's hysteresis margin are swallowed | Rare mis-click near the island edge | Tighten margin after hardware testing |
| TD10 | Now Playing uses private MediaRemote through a helper hosted by `/usr/bin/perl` (`Bridge/`) | Apple could close it; falls back to Music and Spotify only | Check on every macOS beta; CI's launch check covers loading |
| TD11 | Equalizer is decorative | Real audio levels need a screen-audio permission | Opt-in later |
| TD12 | Releases are ad-hoc signed | Gatekeeper friction; permissions reset per update | Once Developer ID secrets exist |
| TD15 | Brightness HUD uses private DisplayServices, built-in display only | External displays keep the system pop-up | DDC support, if asked for |
| TD16 | Lock screen player uses private SkyLight calls | Any macOS update can break it; looked up at run time and off by default | Re-check on each macOS beta |
| TD17 | AirPods battery comes from `system_profiler` | No public API; if its format changes only the percentage disappears | Re-check on each macOS release |
| TD18 | If the app crashes while the microphone is muted, it stays muted | Quitting normally unmutes it | Save the state and restore on launch, if it ever happens |
