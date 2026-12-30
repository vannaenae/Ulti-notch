# Manual test checklist

Run before every release, and after any change to the shell. Record the Mac model, macOS version and display setup with each run.

## Shell and displays
- [ ] Notch MacBook, built-in only: collapsed island matches the notch exactly (no visible edge in classic black)
- [ ] External non-notch display: floating island at top centre
- [ ] Hot-plug external display while island is expanded: no crash, island appears/disappears on that display
- [ ] Change resolution / "More Space" scaling: island re-centres on the notch
- [ ] Clamshell mode (lid closed, external only)
- [ ] Mirror displays
- [ ] "Displays have separate Spaces" on and off
- [ ] Menu bar auto-hide on and off

## Spaces, full screen, Stage Manager
- [ ] Switch Spaces: island does not slide or flicker
- [ ] Native full-screen app: behaviour matches the per-display setting (hide / show / critical only)
- [ ] Split View full screen
- [ ] Browser video in full screen (not a native full-screen Space)
- [ ] Stage Manager on: island stays above, not part of any stage
- [ ] Mission Control and App Exposé: island not shown as a window
- [ ] Cmd-` and Cmd-Tab never focus the island

## Sleep, lock, wake
- [ ] Lock screen and unlock
- [ ] System sleep and wake (lid close/open) ×10
- [ ] Display sleep only (hot corner) and wake
- [ ] Wake with a different display set attached than at sleep
- [ ] Open the Mirror page with its shortcut and lock with Ctrl-Cmd-Q: the camera light goes off. The same with Controls > Lock, when the display sleeps, and when switching user
- [ ] Copy something and let the display sleep at once: it's in the clipboard history after waking, and later copies arrive too

## Two displays
- [ ] One display above the other: resting the pointer, or dragging a file or window, at the bottom of the upper one doesn't open the lower notch. Pushing the pointer into the lower notch still does
- [ ] ⌥Space with the pointer on one display, move it to the other, ⌥Space again: the palette closes. Open it again and choose Calendar with the pointer elsewhere: it opens on the palette's display
- [ ] "Displays have separate Spaces" off, Dock on the main display: maximise a window on the other display and switch apps. The notch stays. Real full screen still hides it
- [ ] While the notch is hidden for full screen, drag a window to the top centre: no blue preview, and the window stays as it was

## Interaction
- [ ] Hover expands after the delay; brushing past the notch does not
- [ ] Leaving collapses after the grace period; re-entering cancels it
- [ ] Click expands; click outside and Escape close
- [ ] Two-finger swipe down/up walks collapsed → expanded → panel and back
- [ ] Keyboard shortcuts open and close the island
- [ ] Clicks on transparent window areas reach the menu bar and apps below
- [ ] Frontmost app keeps focus when the island is clicked
- [ ] Drag a file onto the island: opens shelf; stays open until drop

## Accessibility
- [ ] VoiceOver reads the live activity label
- [ ] Reduce Transparency switches to classic black
- [ ] Reduce Motion replaces springs with fades

## Performance (see PERF.md once written)
- [ ] `scripts/measure.sh "idle" 300`, then with music, the prompter and a timer. Write the figures down with the Mac's model
- [ ] Idle CPU < 1% over 5 min, core modules on
- [ ] Memory < 150 MB
- [ ] Animation Hitches template: no hitches over 50 expand/collapse cycles

## Battery
- [ ] Unplug: island shows battery % for ~3 s, then returns to what it showed before
- [ ] Plug in: green bolt + % for ~3 s
- [ ] Below 20% on battery: red battery stays in the island until plugged in
- [ ] Desktop Mac (no battery): module shows "No battery", nothing appears in the island
- [ ] Toggle off in Settings: no battery activity appears; Activity Monitor shows no CPU change
- [ ] Discovery: a first-time user sees it the first time they plug or unplug

## Now Playing
- [ ] Play in Music: equalizer appears beside the notch
- [ ] Play in Spotify: same
- [ ] Hover: expanded view shows title, artist, player name and controls
- [ ] First press of play/pause asks for Automation permission with the plain reason; controls work after allowing
- [ ] Deny Automation: track info still shows; controls do nothing, no crash
- [ ] Switch between Music and Spotify: island follows the one touched last
- [ ] Pause: compact activity disappears; expanded view still shows the track
- [ ] Toggle off: no activity, no CPU
- [ ] Discovery: appears on its own the first time music plays

## File Tray
- [ ] Drag a file from Finder onto the notch: island opens on the File Tray page; drop adds it
- [ ] Drag several files at once
- [ ] Drag a file out of the tray into Finder, Mail or Messages: it copies there
- [ ] Two or more files: press "Drag all" and drag to Finder, Mail and a browser's upload box. All of them arrive, a count shows by the pointer, and they stay in the tray
- [ ] Start "Drag all" and let go over the notch: nothing happens, and the drop choices never show
- [ ] App Store edition: quit, reopen, then "Drag all": the files open where they land
- [ ] Double-click opens the file
- [ ] Right-click → Quick Look, AirDrop, Compress (creates "Name.zip" next to it and adds it), Show in Finder, Remove
- [ ] Drag ONE file out to a Finder folder on the same disk: the original is still where it was
- [ ] Rename or delete a file that's in the tray: it shows as missing, and the rest work
- [ ] Convert six files with one broken one: five are done, one says why. Convert again: "name 2", nothing overwritten
- [ ] Add more than 50 files: the tray says it's full
- [ ] Remove, then Undo restores it; Clear, then Undo restores all
- [ ] Quit and relaunch: tray items are still there (deleted files are dropped)
- [ ] Tray icon + count shows beside the notch only when nothing else is playing
- [ ] Toggle off: dropping on the notch does nothing

## Clipboard History
- [ ] Copy text, a link, a hex colour (#FF8800), an image: each appears with the right style
- [ ] Copy a password from 1Password/Keychain: it does NOT appear
- [ ] Search filters as you type (typing doesn't steal focus from the app you were in until you click the field)
- [ ] Click an item: it's back on the clipboard and moves to the top
- [ ] Pin keeps an item at the top and through Clear
- [ ] First time: the page explains what's kept and for how long, and nothing copied before "Keep my copies" ever shows
- [ ] Clear, then "Delete all": gone at once, with no Undo. Quit and reopen: nothing left
- [ ] Settings: keep for 1 hour, 20 copies at most. The oldest go, pinned ones stay
- [ ] Drag text into TextEdit and a picture into Mail. Copy a very big picture: it isn't kept
- [ ] Toggle off: history is wiped from memory, and copies made while it's off don't show after switching it on

## Now Playing (system-wide)
- [ ] Play a YouTube video in Safari and Chrome: title, artwork and controls appear
- [ ] Drag the position bar; the player follows
- [ ] Volume shows for Spotify and Apple Music only, and moves the app's own volume
- [ ] Both open: switch between them. The icon shows which one is meant
- [ ] A live stream: "Live", no position bar. A song without artwork: a clean stand-in
- [ ] Lyrics: seek, pause, next song. The bright line is always the one being sung. An instrumental says so
- [ ] Pause: the island closes after about 8 seconds
- [ ] Quit UltiNotch: no `perl` helper left in Activity Monitor
- [ ] After more than a minute, end the `perl` helper in Activity Monitor: a new one starts, and a YouTube video still shows
- [ ] Force quit Spotify while it plays: it leaves the notch
- [ ] The moving bars still look smooth, on a 60 Hz display and on a ProMotion one
- [ ] Lyrics on, Wi-Fi off, start a song: "Couldn't reach the lyrics site". Wi-Fi on, open the notch again: the words appear

## Volume & Brightness
- [ ] Switch on, allow Accessibility: starts working without a relaunch
- [ ] Keys change the level and the macOS pop-up does not appear; Option-Shift gives fine steps
- [ ] HDMI output with no volume control: keys still reach macOS
- [ ] Switch off: the macOS pop-up is back

## Calendar, Timer, Mirror
- [ ] "Show my events" asks once; events appear without a relaunch
- [ ] An event with a Zoom/Meet/Teams link shows Join, and counts down in the last 10 minutes
- [ ] In the last 10 minutes before a meeting, press a volume key with Volume & Brightness on: the meeting's name isn't shown a second time
- [ ] Decline a meeting: it leaves the notch, and there's no countdown
- [ ] ⌥Space, "Join next meeting": opens the link. With no meeting link in the next 12 hours it says so; without calendar access it asks
- [ ] Change the Focus length in Settings: ⌥Space, "focus" shows and starts that length
- [ ] Timer pauses, resumes and cancels. Silent at the end, unless its sound is on in Settings
- [ ] Start 5 minutes, close the lid for 2, open it: the time left is right. Close it past the end: it's up on opening
- [ ] The last 10 seconds pulse softly; with Reduce Motion they don't. Done closes it, +5 min goes on
- [ ] ⌃⌥T starts the last length again
- [ ] Two meetings back to back: each gets its countdown. An all-day event gets none
- [ ] Meeting names don't show beside the closed notch until switched on in Settings
- [ ] When the time is up the notch shakes with "Time's up" for 10 seconds, or until you open it. It also comes out over a full-screen app, and hides again. With Reduce motion on it doesn't shake
- [ ] Settings → Controls → Add a shortcut: the menu lists your shortcuts. Choose one and it's a button in the notch; Remove takes it away
- [ ] Mirror: the camera light is on only while the page is open

## Keep awake
- [ ] Click Keep awake: the times show, and Back returns to the buttons. Nothing is kept awake yet
- [ ] Choose 30 min: the button lights up with the time left, going down by the minute. `pmset -g assertions` lists "Keep awake is on in UltiNotch". Click it: off, and gone from the list
- [ ] Until I stop it: lit, without a time
- [ ] Let 30 min run out: "Your Mac can sleep again", and the screen turns off as usual after that
- [ ] Choose 30 min, close the lid, and open it after more than 30 min: it ends within a few seconds
- [ ] On battery, dropping to the level under Settings → Battery (20% at first): "Battery is low, so your Mac can sleep again". Not when the setting under Controls is off
- [ ] Start it while already that low: it stays on. Plug in, unplug, and get low again: it stops
- [ ] Desktop Mac (no battery): it never stops because of the battery
- [ ] ⌥Space, "keep awake": 1 hour and 2 hours start at once; "Keep the Mac awake, or let it sleep" switches it on and off
- [ ] Switch Controls off in Settings, or quit, while it's on: gone from `pmset -g assertions`
- [ ] App Store edition: the same

## Prompter, looks, Typewriter, Party Mode
- [ ] Prompter: paste 5,000 words and start. It scrolls smoothly, and the notch stays open with the pointer elsewhere
- [ ] Speed and size change without a jump. Mirror flips it. Edit goes back to the text. Escape closes it
- [ ] While it runs: finish a download (shows afterwards) and let Claude Code ask something (small and orange beside the camera)
- [ ] With two displays, only the notch with the prompter stays open
- [ ] Settings → Appearance: every change shows in the preview and in the notch. Reset puts all of it back
- [ ] Typewriter: Show types the message. During a question from Claude Code it says it has to wait
- [ ] Typewriter on wake: types after unlocking, not behind the lock screen
- [ ] Party Mode: Celebrate throws confetti for about two seconds and nothing under it is blocked. No sound
- [ ] All of it with Reduce Motion on: no scrolling, typing or confetti

## Settings, shortcuts, welcome
- [ ] Give a feature ⌃⌥V: it says Clipboard history has it. Cancel changes nothing. Use It Anyway moves it
- [ ] Give one ⌃⌥3 and ⌘C: both warn
- [ ] Switch Open at login off in System Settings, come back: the switch is off
- [ ] Quit from Settings, the notch's right-click menu, the palette and the menu bar. Nothing of ours is left in Activity Monitor
- [ ] Welcome guide, saying no to everything: it goes on, and the app works. It doesn't come back by itself
- [ ] Its last page only names things that are on and allowed

## Shell v2
- [ ] Closed island is invisible against the notch
- [ ] Full-screen video hides it; leaving full screen brings it back
- [ ] After typing in clipboard search and closing, typing goes to the app you were in

## Window Snap, drop actions, lyrics, lock screen
- [ ] Drag a window to the notch: layouts appear, the preview matches, the window lands there
- [ ] Snap a window, then grab and resize it at once: it stays as you make it
- [ ] Moving away without letting go on a layout leaves the window alone
- [ ] Hold a file over the notch: Tray, AirDrop, Convert and Compress each work
- [ ] Convert a HEIC photo to JPG: right way up, original untouched
- [ ] Lyrics button: lines follow the song, and scrubbing keeps them in step
- [ ] Lock screen player on: lock the Mac while music plays, card appears, buttons work, card goes on unlock
- [ ] While locked: end the music (card goes), start it from headphones or a phone (card appears), switch lyrics on and off (nothing cut off), connect or disconnect a display (card is centred). After the display sleeps and wakes, the card is there again
- [ ] Lock with nothing playing: the password field and buttons work as usual

## Headphones, downloads, microphone
- [ ] Connect AirPods: name appears within a second or so, then the battery. No Bluetooth permission prompt.
- [ ] Turn on Downloads in Settings, download a large file in Safari and in Chrome: ring moves, then the file name. **Note whether macOS asks for access to Downloads.**
- [ ] Join a Zoom or Meet call: microphone appears after a few seconds. Open the notch, mute: the other side can't hear you. Unmute works.
- [ ] Mute, then leave the call: microphone works again. Same when quitting UltiNotch while muted.
- [ ] Mute with AirPods as the microphone, then switch to the built-in one.
- [ ] Mute a USB microphone that has no mute switch, unplug it, plug it back in: its input volume in System Settings is what it was

## Granola Notes
- [ ] Turn it on in Settings, open its page, Sign in: Granola's page opens in the browser, then the notch shows your meetings
- [ ] Pick a meeting: its notes appear and scroll
- [ ] New note opens a note in the Granola app, and it starts recording
- [ ] Quit and reopen: still signed in. Right-click New note > Sign out: signed out
- [ ] Close the browser tab half-way, press Start again: works

## AI Coding
- [ ] Connected before this version: "Update Connection" shows. Press it, then start a new Claude Code session
- [ ] Give Claude a task: the notch shows the step and the time. Open it: the last few steps are what the terminal shows
- [ ] Tell running, waiting, done and failed apart from two metres away
- [ ] Wi-Fi off for 15 minutes: the usage figures say when they were last good
- [ ] In a real Claude Code session, ask it to use its question tool: the choices show in the notch, click one, and Claude goes on with that answer
- [ ] The same with several questions, one allowing several answers: tick, Next, Previous, Send. Claude names exactly what you picked
- [ ] Answer in the terminal instead: the card goes away. "Answer in its window" leaves the question there
- [ ] Double-click a choice while another question waits: the next one isn't answered by it
- [ ] With Codex signed in to a plan and used once: its row shows, and matches /status in Codex. With an API key there's no row
- [ ] Set "Warn me when a plan is nearly used" just below what's used now, then send Claude Code a message: one line under the notch, with the right reset time. Another message, or a relaunch, doesn't bring it back
- [ ] The same with Codex, and with Claude Code in an editor, where it can take 10 minutes
- [ ] When it comes just as a conversation is done, "is done" shows first and the warning after it

## Notes & Reminders
- [ ] "Show my reminders" asks once, in the signed build and in the App Store one. Reminders appear without a relaunch. **Note if nothing is asked.**
- [ ] After Don't Allow, the button opens Reminders under Privacy & Security
- [ ] Add "call dentist fri 3pm": it's in the Reminders app and on the iPhone, titled "call dentist", on Friday at 15:00 with an alert. "buy milk" has no date.
- [ ] Tick one off: struck through for about 4 seconds, then gone here and on the iPhone. A second click in time brings it back.
- [ ] Tick one off and quit UltiNotch at once: it's done in the Reminders app
- [ ] Overdue ones are orange and first; one ticked off on the iPhone goes away here
- [ ] ⌃⌥N: type at once, without clicking. Escape closes, and typing goes to the app you were in.
- [ ] Point at the notch, click in the note, type, and move the pointer away: the notch stays open. Click another app, or switch with Cmd-Tab: it closes.
- [ ] Type and quit UltiNotch at once, then reopen: the text is there
- [ ] Clear, then the arrow brings the note back
- [ ] Switch off Reminders in Settings: the note fills the page. Switch off both: the tab goes.
