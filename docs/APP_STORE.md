# App Store

There are two editions of one app. The direct download keeps every feature. The App Store edition runs in Apple's sandbox and leaves out what Apple doesn't allow.

## What the App Store edition leaves out

| Feature | Why |
|---|---|
| Now Playing from browsers and other apps | Needs a private API. Apple Music and Spotify still work. |
| Volume and brightness | Brightness needs a private API; catching the keys needs Accessibility. |
| Window Snap | The sandbox doesn't let an app move other apps' windows. |
| Lock Screen Player | Private API. |
| AI coding status | Edits files in the home folder. |
| Stopping local servers | The sandbox hides other processes. |
| Headphone battery | No public API. Connecting still shows. |
| Lyrics | Apple asks you to confirm rights to third-party content, and lrclib.net is a volunteer database. |
| Granola, Spotify likes | Could work. Both need accounts the reviewer won't have, so they wait until after 1.0. |
| Its own updates | The App Store does that. |

Files made by Convert and Compress land in Downloads, not beside the original.

`Edition.isAppStore` marks the differences in code. `project.yml` has the target, `scripts/archive-app-store.sh` builds and checks it, and CI runs it in the sandbox.

The App Store edition's bundle ID is `com.soulspce.UltiNotch`. **It can't be changed after the first upload.** The direct download stays `io.github.vannaenae.UltiNotch`: a new ID would lose people's settings and permissions and break its updates. To a Mac they are two apps, so nobody should run both.

## Steps

Only a person can do these. Apple has no way to do them from a script.

1. **Join the [Apple Developer Program](https://developer.apple.com/programs/enroll/).** Yearly fee. An individual account shows your legal name as the seller. A company account shows the company, and needs a D-U-N-S number.
2. **Host `website/`.** Fill in the marked blanks in `terms.html` first. Until then it stays off the live site, and so does the link to it. The upload stops if the policy isn't live or still has blanks.
3. **Register the bundle ID** at [Identifiers](https://developer.apple.com/account/resources/identifiers/list): App IDs → App → explicit → `com.soulspce.UltiNotch`. No capabilities to tick.
4. **Create the app** at [App Store Connect](https://appstoreconnect.apple.com/apps): + → New App → macOS. Name `UltiNotch` (one word: `Ulti Notch` is taken), that bundle ID, SKU `ulti-notch`. This is where you find out whether the name is free.
5. **Store the upload key:** run `scripts/setup-app-store.sh` on your Mac.
6. **Upload:** GitHub → Actions → App Store → Run workflow. The build appears under TestFlight after Apple processes it.
7. **Try it from TestFlight** on a real Mac, using the list below.
8. **Fill in the listing** with the text below, add screenshots, press Add for Review.

## Check on a real Mac before review

CI can't cover these.

- Apple Music and Spotify: press pause in the notch, allow the question, then artwork and position appear.
- Calendar, reminders, camera, open at login.
- Meeting Mute in a real call.
- Drop a file on the tray, quit, reopen, drag it out.
- AirPods connecting.

## Listing

**Name:** UltiNotch
**Subtitle:** Your notch, put to work
**Category:** Utilities. **Price:** Free. **Age rating:** answer No to everything.
**Keywords:** `notch,menu bar,now playing,music,clipboard,file tray,calendar,meeting,timer,pomodoro,mirror,mute` (no other company's names: Apple rejects those here)
**Support address:** `https://github.com/vannaenae/Ulti-notch/issues`
**Copyright:** 2026 SoulSPCE Collective Limited
**Privacy policy:** `https://vannaenae.github.io/Ulti-notch/privacy.html`

**Description:**

> UltiNotch turns the notch on your MacBook into something you use. Point at it and it opens. Move away and it closes.
>
> • Now Playing for Apple Music and Spotify: artwork, controls and scrubbing
> • File tray: drop files on the notch and drag them out later. Convert, compress or AirDrop them on the way
> • Clipboard history: search what you copied and pin what you need
> • Calendar: your next meeting, a countdown and a join button
> • Reminders and a quick note: see what's due, add one in plain words, jot something down
> • Meeting mute: one button while you're in a call
> • Focus timer, camera mirror, downloads, headphones and battery
> • Command palette: press Option and Space, then type what you want to do
>
> No notch? Other screens get a matching island at the top.
>
> No account. No ads. No tracking. Free and open source.

**Screenshots:** at least one, PNG or JPEG, 2880 × 1800 (1280 × 800, 1440 × 900 and 2560 × 1600 also work). Take them from the App Store edition: showing a feature it doesn't have gets it rejected.

**App privacy:** Data Not Collected. There are no servers, accounts or analytics. The only thing it fetches is Spotify's artwork.

## Version 1.1

1.0 was waiting for review on 30 December 2026. While it waits, don't swap its build: that takes it out of the queue. 1.1 is the next version, once 1.0 is approved and the list in `testing/MANUAL_TEST_CHECKLIST.md` has been done on a real Mac.

**What's new:**

> • Timer: 5, 10, 25 and 50 minutes or your own time, and 5 more minutes when it's up
> • Prompter: your script scrolls under the camera while you record or present
> • Clipboard history asks before it keeps anything, and you choose for how long
> • Calendar: meeting names stay hidden beside the notch until you say otherwise
> • Convert several files at once, with a result for each
> • Your own background colour, corners and motion
> • Typewriter messages and a little confetti, both off until you want them

**Add to the description:** "Prompter: your script scrolls under the camera".

**Add to the reviewer's Apple events note:** volume, beside play, pause, skip, seek and shuffle. Check first that Music's volume works in the App Store edition. If the sandbox refuses it, its volume button does nothing: hide it for Music there, and leave volume out of the note.

**Privacy policy:** `website/privacy.html` describes 1.1. Put it live when 1.1 goes out, not before.

## Notes for the reviewer

> UltiNotch has no Dock icon. It lives at the notch, or the top centre of screens without one, and has a menu bar icon. No account is needed. Point at the top centre of the screen to open it.
>
> Now Playing: play a song in Apple Music or Spotify. Press a button in the notch and allow the macOS question.
> File tray: drag any file from Finder to the top centre of the screen.
>
> Entitlements:
> - Apple events to com.apple.Music (scripting-targets) and com.spotify.client (temporary exception): play, pause, skip, seek, shuffle, artwork and position, for the song the user is playing. Spotify declares no scripting access groups, so scripting-targets can't be used for it. No other app is contacted.
> - Downloads folder: shows download progress when that feature is on, and saves files the user converts or compresses.
> - User-selected files and bookmarks: keeps files the user drops in the tray available after a relaunch.
> - Calendar, reminders and camera: asked for only when the user presses the button for them. Nothing is recorded, and UltiNotch sends none of it anywhere.
> - Outgoing network: Spotify artwork.

## Likely objections

- **Spotify exception.** Apple grants these case by case. If it's refused, take the exception out of `project.yml`: Spotify's song still shows, without controls or artwork.
