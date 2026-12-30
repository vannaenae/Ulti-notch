# Changelog

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/). Versions follow SemVer once the first build ships.

## [Unreleased]

### Added
- AI Coding: the notch says what Claude Code is doing now in plain words, with the time it has taken. Open it for the last few steps. Waiting for you, done and failed each look different. If you connected before, press Update Connection once.
- Claude usage: the time until each limit resets, a calm, near and full state, and when the figures were last good if they're old or a refresh failed.
- Timer: 5, 10, 25 and 50 minutes or your own time, a ring that shrinks, Done and +5 min at the end, and ⌃⌥T to start the last one again.
- Calendar: choose how long before a meeting the countdown starts.
- File Tray: files that were moved or deleted show as missing. The tray says when it's full, at 50.
- Converting shows each file's name, how far it is and how it ended. One that fails doesn't stop the others, and says why in plain words.
- Clipboard History: choose how long copies are kept, how many, and delete them all from Settings. Drag text or a picture out of it.
- Now Playing: volume for Spotify and Apple Music, a switch between the two, and the player's icon. The position bar is hidden for live streams.
- Prompter: your script scrolls under the camera, with speed, text size and mirroring. Off until you switch it on.
- Appearance: a background colour, corners and motion, with a preview, and one button that puts it all back.
- Typewriter: types a message of yours under the notch when you ask, when the Mac wakes or once a day. Off until you switch it on.
- Party Mode: two seconds of confetti when you ask, when a timer is up or when a coding session is done. Off until you switch it on, and silent.
- Shortcuts: a combination that's already used says so and asks before it takes it.
- Welcome guide: says why each permission is needed and what happens without it, and ends with three things to try.

### Changed
- Clipboard History keeps nothing until you've read what it keeps and said yes. This also goes for people who had it before.
- Clearing the clipboard history can't be undone any more: what you clear is gone.
- Meeting names are hidden beside the closed notch, for when you share your screen. Switch them on in Settings → Calendar.
- The timer is silent unless you switch its sound on. A break is 10 minutes instead of 15.
- The notch opens a little sooner and faster.
- Open at login always shows what macOS says, also after you change it in System Settings.

### Fixed
- A window you grab right after snapping it stays with you.
- Files dragged out of the tray together are always copied, never moved.
- Songs without words say so, and songs without lyrics show their title instead of an error.

## [0.3.0-preview.13] - 2026-12-27

### Added
- Keep awake: choose 30 min, 1, 2 or 5 hours, or until you stop it. The button shows the time left, and the notch says when your Mac can sleep again.
- Keep awake stops when the battery is low and the Mac isn't plugged in. You can switch this off in Settings → Controls.
- Command palette: "Keep awake for 1 hour" and "Keep awake for 2 hours".
- AI Coding warns you once when 80% of a Claude or Codex plan is used, and again when you reach the limit, with the time it resets. Choose another level, or turn it off, in Settings → AI Coding.
- When a timer is up, the notch shakes until you open it, for up to 10 seconds. It also comes out over a full-screen app.

### Changed
- Bigger icons everywhere in the notch. The open notch is a little wider to make room; you can still change its size in Settings.
- Settings → Controls no longer lists every shortcut you have. Choose the ones you want from a menu.
- With two displays, a shortcut goes to the notch you're typing in, even if the pointer is on the other display. Pressing ⌥Space again closes the palette instead of opening a second one.

### Removed
- Moving a full-screen window with Window Snap. It wasn't reliable, so a full-screen window now stays as it is.
- Choosing calendars one by one in Settings → Calendar. All your calendars show.

### Fixed
- The notch closes when the Mac locks, the screens go off or you switch user. Before, an open page could stay on behind the lock screen, with the camera running if it was the mirror.
- Muting a microphone and then unplugging it no longer leaves it silent when you plug it back in.
- Now Playing recovers by itself if its helper stops. Before, browsers and most players were gone until you reopened UltiNotch.
- Music or Spotify no longer shows as playing after it crashed or was forced to quit.
- Announcements, such as headphones connecting, no longer stay beside the notch if the Mac's clock is corrected meanwhile.
- A meeting's name shows once before it starts, not again after each volume change.
- With one display above another, pointing at the bottom of the upper one no longer opens the notch on the lower one.
- When displays share Spaces, a maximised window on the second display no longer hides the notch there.
- Window layouts can't be picked by accident on a display where the notch is hidden.
- Lock Screen Player: the card appears if music starts while the Mac is locked, goes when it ends, moves when you connect or disconnect a display, and is no longer cut off when you switch lyrics on.
- Lyrics that couldn't load are tried again when you open the notch.
- Granola: the first look the next day no longer shows an error when its session had run out.
- AI Coding: sessions that were closed without a goodbye no longer show as working the next day.
- Less work in the background: the clipboard and the lock screen's lyrics rest while the screens are off, and the moving sound bars take less power.

## [0.3.0-preview.12] - 2026-12-27

### Fixed
- Dropping a file did nothing while UltiNotch was hidden for a full-screen app, which on a screen without a notch is always. Now it comes out when you drag a file to the top middle of the screen, and hides again afterwards.

## [0.3.0-preview.11] - 2026-12-27

### Added
- File tray: with two or more files, press "Drag all" and drag to take every file out at once.
- Settings → Calendar: choose which calendars show. Meetings you declined no longer show or count down.
- Command palette: "Join next meeting" opens the link of the meeting that's on, or of the next one in the coming 12 hours.
- Command palette: the timer commands use the lengths you set in Settings, and there's one for each timer button.
- Claude Code's questions show their choices in the notch. Click one to answer, or tick several and send. To type your own answer, go to its window as before.
- AI Coding shows how much of your Codex plan is used, beside Claude's. It comes from what Codex keeps on this Mac.
- Reminders: see what's due in Apple Reminders, tick it off, and add one in plain words, like "call dentist fri 3pm". It shares a new tab with the note.
- Quick note: one note that's always there, saved as you type. ⌃⌥N opens it ready to type.

### Changed
- The notch stays open while you're typing in it, wherever the pointer goes. Escape, or a click elsewhere, closes it.

### Fixed
- When Claude Code or Codex asks for approval, anything unusual in the request is shown too, such as running outside the sandbox. Before, you saw only the command, address or file.
- Undo in the file tray and the clipboard keeps what you added since. Pressing Clear twice no longer loses the first lot.
- Clipboard: a long run of copied pictures no longer fills the memory. The oldest go once they pass 100 MB together. Pinned ones stay.
- Open at login says why when macOS refuses, and opens the right page when macOS wants your approval.
- Shuffle and Like open the page where you can allow them if macOS refused before, instead of doing nothing.
- Closing the notch or skipping a song at the wrong moment no longer signs you out of Granola or Spotify.
- Granola: closing the page while it loads no longer shows "Couldn't reach Granola", and the first look after a while away works.
- Compressing several files tells you if one of them failed, and leaves no half-made zip behind.
- Calendar no longer works the Mac hard for an hour on the night the clocks go back.
- Command palette: opening it twice quickly no longer lists each local server twice.
- The copy of a coding tool's settings, made before UltiNotch first changes them, is as private as the original and is never replaced.
- VoiceOver reads clipboard cards and can pin them. It reads the song's position and can move it.
- Less work in the background: during downloads, and while you drag anything anywhere.

## [0.3.0-preview.10] - 2026-12-27

### Added
- Controls: a tab of buttons to keep the Mac awake, switch dark mode, mute the microphone at any time, lock the screen, take a screenshot or recording, and copy a colour from anywhere on screen.
- Controls also runs your own shortcuts from Apple's Shortcuts app. Choose them, and which buttons show, in Settings → Controls.
- AI Coding calls each conversation by its name, in Claude Code and Codex, instead of only its folder.
- Click today's tokens to see each conversation's tokens and cost. Claude's cost is Claude Code's own figure, Codex's is worked out from OpenAI's API prices. A subscription doesn't charge you either.
- Downloads has a tab that lists what has finished. Click one to open it, or show it in Finder.
- Settings → Tabs: choose which tabs the notch has, their order, and whether it opens where you left it.
- More to choose in Settings: the notch's colour, how long it stays open, how long names show under it, swipe gestures, how long volume and brightness show, and what AI Coding and Downloads show.

### Fixed
- Full screen on a display without a notch: UltiNotch hid and pointing couldn't bring it back. Push the pointer against the middle of the top edge and it opens.
- Dropping a kind of file for the first time could freeze the notch while macOS looked up its icon.

### Changed
- Clipboard and file tray: scroll up and down, or turn a mouse wheel, to move along the cards. Swiping sideways still works.

## [0.3.0-preview.9] - 2026-12-27

### Added
- With "Hide in full screen" on, pointing at the notch brings UltiNotch out, as it does everywhere else. A click still works, and is the way if "Open on hover" is off.

## [0.3.0-preview.8] - 2026-12-26

### Changed
- Signed and notarised by Apple, so macOS opens it without the trip to Privacy & Security.

## [0.3.0-preview.7] - 2026-12-25

### Added
- AI Coding: today's tokens, and your Claude plan's limits without needing a terminal session. UltiNotch asks your own copy of Claude Code and never sees your login.
- Settings → General: hide the menu bar icon, check for updates, and quit.
- With "Hide in full screen" on, click the notch to bring UltiNotch out. It hides again when you move away.

### Changed
- Lyrics glide along with the song. Songs nobody has timed move too, at a rough pace.

### Fixed
- Window Snap stopped working after an update, because macOS forgets the permission while still showing it switched on. UltiNotch now clears the old entry and asks again, and its settings have a button to reopen it if macOS still holds back.
- Without the permission, dropping a window on a layout or pressing a snap shortcut did nothing. Both now open the page where you can allow it.

## [0.3.0-preview.6] - 2026-12-24

### Added
- Convert PDFs to JPG or PNG (several pages go in a folder), and Word, RTF, OpenDocument, text and Markdown files and photos to PDF. When a file can't be converted, the tray says why.
- Size when open: make the open notch smaller or bigger, from 85% to 150%, in Settings → Appearance. Closed, it stays the size of the notch.

### Changed
- The notch stays open while you use a right-click menu in it.
- The welcome guide says exactly what lyrics send: the song's title, artist, album and length.

### Fixed
- Settings: "Volume & Brightness" and "Lock Screen Player" were cut short in the sidebar.
- AI Coding: disconnecting Claude Code deleted a status line you had edited after connecting. It now leaves it alone.

## [0.3.0-preview.5] - 2026-12-24

### Added
- App Store edition: a second, sandboxed build without private API, and a workflow that uploads it to App Store Connect (`docs/APP_STORE.md`).
- Claude usage: how much of your 5-hour and weekly limits is used, and when they reset, on the AI Coding page. Press Connect or Show Claude usage once. Needs Claude Code in a terminal and a Pro or Max plan. No password or token: Claude Code reports it through its status line, and your own status line keeps working.
- Shortcut to fill the screen with a window (⌃⌥↩).

### Changed
- The app is called UltiNotch, one word.
- AI Coding lists a Claude Code session as soon as it opens, not after its first message.

### Fixed
- Window Snap did nothing to a full-screen window. It now leaves full screen and goes where you sent it.
- Window Snap missed some apps, such as busy ones and Chrome or Electron apps. It now tries again, and beeps if the app refuses.
- Window Snap was hard to trigger, and with two screens could fail on one of them. A drag now counts from anywhere on the screen, and windows too big for a layout stay on the screen.
- After an update macOS could drop the Accessibility permission and features just looked switched off. Settings now says so, with a button that fixes it.
- AI Coding says when hooks are switched off in Claude Code's settings, and recovers if its connection fails.

## [0.3.0-preview.4] - 2026-12-23

### Added
- Shuffle button for Spotify and Music. macOS asks once for permission to control the player.
- Like button for Spotify. Needs connecting once in Settings with your own Spotify developer app (Premium).
- Automatic updates no longer wait for an Apple certificate, only for an update key (`scripts/setup-updates.sh`).

### Changed
- New logo, in the Dock and the menu bar.
- On screens without a notch, artwork and sound bars sit at the edges of a notch-sized island.

## [0.3.0-preview.3] - 2026-12-22

### Added
- Welcome guide has a second step for connecting Calendar, lyrics, Accessibility, the clipboard and open at login.

### Changed
- In full screen the island gets smaller and stays inside the black strip beside the camera. Hiding it is a choice in Settings; screens without a notch always hide it.
- The mute button shows only during a meeting, not whenever something uses the microphone.
- The closed island is exactly the MacBook notch's size, on every screen, and no longer swells when you point at it.
- Artwork and sound bars sit closer together, side by side on screens without a notch.

### Fixed
- Lyrics: finds many more songs (remasters, other albums), and shows the words when nobody has timed them.
- Clipboard: a copy could be missed when an app was slow to fill the clipboard. Says so when macOS is blocking access.
- Full-screen apps such as Calendar weren't always noticed.
- Settings: names in the sidebar were cut short.

## [0.3.0-preview.2] - 2026-12-22

### Added
- New Settings window: a sidebar with a page for each feature. New choices for timer lengths and sound, meeting countdown, clipboard size and low-battery level.
- Settings opens once after an update, so it's clear the new version is running.

### Fixed
- 0.3.0-preview.1 could quit as soon as it opened: macOS refused to load the updater in a build without a Developer ID.

## [0.3.0-preview.1] - 2026-12-22

### Added
- Window Snap: drag a window to the notch and let go on a layout (halves, thirds, wide, quarters, full), with a preview of where it will land. Off by default; needs Accessibility.
- Drop actions: hold a file over the notch and choose Tray, AirDrop, Convert or Compress.
- File conversion: images to JPG, PNG or HEIC, video to MP4 or audio, sound to M4A. Originals are never changed.
- Synced lyrics beside the player. Off by default; looks songs up on lrclib.net.
- Lock screen player (experimental, off by default; uses private macOS calls).
- Headphones: AirPods and other Bluetooth headphones show their name and battery when they connect.
- Downloads: a progress ring while browsers or AirDrop save to Downloads. Off by default.
- Microphone: shows when an app is using it, with a mute button that works in every call app.
- Granola Notes: sign in to Granola, read meeting notes in the notch, start a new note. Off by default; talks to Granola only.
- Automatic updates (Sparkle), active once releases are signed.
- AI Coding: see when Claude Code or Codex is working, done or waiting, and allow or deny from the notch. Off by default; adds hooks to the tool's settings only when you press Connect.
- Command palette (⌥Space): open any page, run any command, find and stop local dev servers, tidy JSON.
- Shortcuts for clipboard history, mute, window halves and pages, all changeable in Settings.
- CI drives a real mouse against the built app.

## [0.2.0-preview.3] - 2026-12-22

### Added
- System-wide Now Playing: any app or browser tab that shows in Control Center (YouTube, YouTube Music, Podcasts, ...), with artwork, colour from the artwork, a draggable position bar, and click-to-open player.
- Volume & Brightness beside the notch instead of the macOS pop-up. Off by default; needs Accessibility.
- Calendar: week strip, agenda, countdown ten minutes before meetings, Join button for Zoom, Meet, Teams and Webex.
- Timer with presets, pause, and a countdown beside the notch. Camera mirror.
- Tabs left of the camera, battery and settings right of it. Glass style. Haptic tap on open.
- Settings window (open at login, style, displays, full screen, hover delay, haptics), welcome guide, app icon.
- The tray opens as a dragged file gets close, before it touches the notch.
- Snapshot tests that draw every screen, and a CI check that launches the real app.

### Fixed
- The island was drawn underneath the menu bar, hiding its top.

### Changed
- New island shape with flared top corners, spring motion, and content that comes into focus as it opens.
- The open island is 460 × 148 points, down from 580 × 188 while in development, and 540 × 180 in preview 2.
- The island grows only as wide as its content needs. A paused song leaves after 8 seconds.
- Hides in full screen by default.
- Clipboard history is a row of cards.

## [0.1.0-preview.2] - 2026-12-01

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
