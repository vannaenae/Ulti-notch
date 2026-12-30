#!/bin/bash
# CI only: runs the built app for real and prints screenshots as base64 "IMG" lines.
set -uo pipefail
bad=""
APP="$1"; BIN="$APP/Contents/MacOS/UltiNotch"; bridge="$APP/Contents/Resources/MediaBridge"
fail() { echo "::error::$1"; exit 1; }
# Waits for the drag window: its first line can take a while on a busy machine.
ready() { for _ in $(seq 120); do grep -q '^frame' "$1" && return; sleep 0.5; done; fail "the drag window never opened"; }
shot() { screencapture -x s.png && sips -s format jpeg -s formatOptions 70 -Z 1600 s.png --out s.jpg >/dev/null; echo "IMG app-$1 $(base64 -i s.jpg | tr -d '\n')"; }
run() { "$BIN" "$@" > app.log 2>&1 & pid=$!; sleep 6; kill -0 $pid || { cat app.log; fail "app crashed with: $*"; }; }
stop() { kill $pid; wait $pid 2>/dev/null; sleep 1; }

codesign --verify --strict "$APP" || fail "bad signature"
# These test Macs may not enforce this, but people's Macs do: hardened without a team can't load Sparkle.
csrutil status
flags=$(codesign -dv "$APP" 2>&1 | grep -E '^(CodeDirectory|TeamIdentifier)'); echo "$flags"
grep -q 'flags=.*runtime' <<<"$flags" && grep -q 'TeamIdentifier=not set' <<<"$flags" && fail "would quit at launch on a normal Mac: hardened runtime without a Developer ID"
osascript -e 'tell application "System Events" to tell every desktop to set picture to "/System/Library/Desktop Pictures/Solid Colors/Teal.png"' || true

# A player to follow.
mkdir -p FakePlayer.app/Contents/MacOS
/usr/libexec/PlistBuddy -c 'Add CFBundleIdentifier string io.github.vannaenae.FakePlayer' -c 'Add CFBundleExecutable string FakePlayer' -c 'Add CFBundlePackageType string APPL' FakePlayer.app/Contents/Info.plist >/dev/null
swiftc -swift-version 5 -o FakePlayer.app/Contents/MacOS/FakePlayer "$(dirname "$0")/FakePlayer.swift" || fail "fake player"
codesign --force --sign - FakePlayer.app
FakePlayer.app/Contents/MacOS/FakePlayer > player.log 2>&1 & player=$!
sleep 4

# Bridge alone: must load in Apple's perl, see the song, deliver a command, and exit with its input.
(sleep 2; echo toggle; sleep 2) | /usr/bin/perl "$bridge/media-bridge.pl" "$bridge/libUltiMedia.dylib" > bridge.txt
cut -c1-300 bridge.txt; cat player.log
grep -q '"ready"' bridge.txt || fail "bridge did not start"
grep -q 'Bridge Test Song' bridge.txt || fail "bridge did not see the playing song"
grep -q 'command' player.log || fail "bridge command did not reach the player"

run -onboarded YES; shot playing
pgrep -f media-bridge.pl >/dev/null || fail "app did not start the bridge"
echo "RESOURCES $(top -l 2 -s 8 -pid $pid -stats cpu,mem | tail -1) (cpu % while playing, memory)"; stop
pgrep -f media-bridge.pl && fail "bridge outlived the app"
run -onboarded YES -demoOpen YES; shot open; stop
run -onboarded YES -demoOpen YES -island.style glass; shot glass; stop
run -onboarded NO; shot welcome; stop
run -onboarded NO -demoStep 1; shot connect; stop
run -onboarded NO -demoStep 2; shot three-things; stop
run -onboarded YES -demoSettings YES; shot settings; stop
run -onboarded YES -demoSettings YES -demoTab app.ultinotch.timer -timer.focus 40; shot settings-timer; stop
run -onboarded YES -demoSettings YES -demoTab app.ultinotch.controls; shot settings-controls; stop
run -onboarded YES -demoSettings YES -demoTab app.ultinotch.calendar; shot settings-calendar; stop
run -onboarded YES -demoSettings YES -demoTab app.ultinotch.media; shot settings-media; stop
run -onboarded YES -module.app.ultinotch.lockscreen.enabled YES -demoLockScreen YES; sleep 1; shot lockcard; stop

# --- A real mouse on the real app ---
ID=io.github.vannaenae.UltiNotch
# Nothing copied is kept until the user says yes on the clipboard page.
defaults write $ID clipboard.agreed -bool true
swiftc -swift-version 5 -o drag "$(dirname "$0")/DragHelper.swift" || fail "drag helper"
W=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSScreen.screens.js[0].frame.size.width'); C=$((${W%.*} / 2))
echo "screen width $W"
mkdir -p files; sips -s format png "$APP/Contents/Resources/AppIcon.icns" --out files/photo.png >/dev/null; FILE="$PWD/files/photo.png"
defaults delete $ID shelf.items 2>/dev/null
run -onboarded YES -module.app.ultinotch.snap.enabled YES -module.app.ultinotch.hud.enabled YES -module.app.ultinotch.downloads.enabled YES
./drag window "$FILE" > window.log 2>&1 & helper=$!; sleep 3; ready window.log; cat window.log
read -r _ X Y _ _ < <(grep '^frame' window.log | tail -1)

types() { # <when>: the notch gets the keyboard while another app's window is in front
  printf '{"b":1}' | pbcopy; ./drag press 49 option; sleep 1; ./drag type "tidy"; sleep 0.5; ./drag state; shot "types-$1"; ./drag press 36 none; sleep 1
  if [ "$(pbpaste | wc -l | tr -d ' ')" -gt 0 ]; then echo "PASS types $1"; else bad="$bad types-$1"; ./drag focus; ./drag click $((X+200)) $((Y+120)); fi
  ./drag move $C 600; sleep 1
}
echo "== typing in the notch over another app, before and after something has read what's in it"
types first; types again; ./drag has drop.tray; types after-reading

echo "== hover"; ./drag move $C 6; sleep 1; shot hover; ./drag move $C 600; sleep 1

echo "== drop a file on Tray"
./drag drag $((X+200)) $((Y+150)) $C 24 @drop.tray 4 & sleep 5.5; shot filedrag; wait $!; sleep 1.5
defaults read $ID shelf.items; tail -1 window.log
defaults read $ID shelf.items 2>/dev/null | grep -q photo.png && echo "PASS file tray" || bad="$bad tray"

echo "== drop a file on Convert"
# Holds a file over Convert, which has to light up while AirDrop beside it stays dark, then lets go.
hold_on_convert() {
  local held x y w tile beside; ./drag drag $((X+200)) $((Y+150)) $C 24 @drop.convert 6 > held.log & held=$!
  for _ in $(seq 60); do grep -q holding held.log && break; sleep 0.25; done; sleep 1; shot convert-held
  read -r x y w _ < <(sed -n 's/^drop.convert is at //p' held.log)
  tile=$(./drag pixel $((x + w - 10)) $((y + 20))); beside=$(./drag pixel $((x - 18)) $((y + 20)))
  kill -0 $held 2>/dev/null || echo "the file was let go before the look"
  echo "while held: Convert is $tile, AirDrop is $beside"
  [ "${tile##* }" -gt 150 ] && [ "${beside##* }" -lt 100 ] && echo "PASS the tile lights up" || bad="$bad tile-lights-up"
  wait $held; cat held.log; }
hold_on_convert; sleep 1.5; shot convert
./drag click @convert.JPG; sleep 2; ls files; [ -s files/photo.jpg ] && echo "PASS convert" || bad="$bad convert"
./drag move $C 600; sleep 1

echo "== snap a window to the left half"
./drag drag $((X+200)) $((Y+12)) $C 45 @snap.halves.0 4 & sleep 5.5; shot snapping; wait $!; sleep 1.5
grep '^frame' window.log | tail -2; shot snapped
read -r _ X2 _ W2 _ < <(grep '^frame' window.log | tail -1)
[ "$X2" -le 1 ] && [ $((W2 - C)) -le 2 ] && [ $((C - W2)) -le 2 ] && echo "PASS window snap" || bad="$bad snap"
read -r _ X Y _ _ < <(grep '^frame' window.log | tail -1); types after-snapping

echo "== volume key"; ./drag key 0; sleep 0.5; shot volume

echo "== a download"
swiftc -swift-version 5 -o download "$(dirname "$0")/FakeDownload.swift" || fail "fake download"
./download & sleep 4; shot download; wait $!; sleep 1; shot downloaded
./drag press 49 option; sleep 1; ./drag type "downloads"; sleep 0.5; ./drag press 36 none; sleep 1; shot downloads-list; ./drag press 53 none; sleep 1
defaults read $ID downloads.finished >/dev/null 2>&1 && echo "PASS finished download kept" || bad="$bad downloads-list"

echo "== command palette: tidy JSON"
mkdir -p site; (cd site && exec python3 -m http.server 48123 >/dev/null 2>&1) & web=$!; sleep 1
printf '{"b":1,"a":[2]}' | pbcopy
./drag press 49 option; sleep 1.5; shot palette
./drag type "48123"; sleep 0.7; shot palette-port; for _ in 1 2 3 4 5; do ./drag press 51 none; done
./drag type "tidy"; sleep 0.5; ./drag press 36 none; sleep 0.8; shot tidied; pbpaste
[ "$(pbpaste | wc -l | tr -d ' ')" = 5 ] && echo "PASS palette" || bad="$bad palette"
echo "== palette: arrows and stopping a server"
./drag press 49 option; sleep 1; ./drag type "48123"; sleep 0.5; ./drag press 125 none; sleep 0.3; ./drag press 36 none; sleep 2
kill -0 $web 2>/dev/null && { bad="$bad stop-server"; kill $web; } || echo "PASS stop server"

echo "== shortcuts"
printf 'first copy' | pbcopy; sleep 1.2; printf 'second copy' | pbcopy; sleep 1.2
./drag press 9 control-option; sleep 1; ./drag state; shot clipboard
./drag click @clipboard.card.1; sleep 0.8; echo "clipboard after clicking the older copy: $(pbpaste)"
[ "$(pbpaste)" = "first copy" ] && echo "PASS clipboard history" || bad="$bad clipboard"
./drag press 53 none; sleep 1; ./drag move $C 600; sleep 1; shot closed
read -r _ X Y _ _ < <(grep '^frame' window.log | tail -1); ./drag click $((X+200)) $((Y+120)); sleep 0.5
./drag press 49 option; sleep 1; ./drag type "right half"; sleep 0.5; ./drag press 36 none; sleep 1.5; shot snap-palette
read -r _ X3 _ _ _ < <(grep '^frame' window.log | tail -1); echo "from the palette: x=$X3"
[ $((X3 - C)) -le 2 ] && [ $((C - X3)) -le 2 ] && echo "PASS snap from palette" || bad="$bad snap-palette"
./drag press 123 control-option; sleep 1; read -r _ X3 _ _ _ < <(grep '^frame' window.log | tail -1); [ "$X3" -le 1 ] || bad="$bad snap-left"
./drag press 124 control-option; sleep 1; shot snap-shortcut; grep '^frame' window.log | tail -1
read -r _ X3 _ _ _ < <(grep '^frame' window.log | tail -1)
[ $((X3 - C)) -le 2 ] && [ $((C - X3)) -le 2 ] && echo "PASS snap shortcut" || bad="$bad snap-shortcut"
kill $helper; stop
echo "== bigger: everything is where it says it is at 150%"
rm -f files/photo*.jpg
run -onboarded YES -island.size 1.5 -island.style glass
./drag window "$FILE" > window.log 2>&1 & helper=$!; sleep 3; ready window.log; read -r _ X Y _ _ < <(grep '^frame' window.log | tail -1)
./drag move $C 6; sleep 1; shot big-hover; ./drag move $C 600; sleep 1
./drag drag $((X+200)) $((Y+150)) $C 24 @drop.convert 1; sleep 1.5; shot big-convert
./drag click @convert.JPG; sleep 2; [ -s files/photo.jpg ] && echo "PASS bigger convert" || bad="$bad big-convert"
./drag move $C 600; sleep 1
printf 'first copy' | pbcopy; sleep 1.2; printf 'second copy' | pbcopy; sleep 1.2
./drag press 9 control-option; sleep 1; shot big-clipboard
./drag click @clipboard.card.1; sleep 0.8; [ "$(pbpaste)" = "first copy" ] && echo "PASS bigger clipboard" || bad="$bad big-clipboard"
./drag press 53 none; sleep 1; ./drag move $C 600; sleep 1
./drag press 49 option; sleep 1; ./drag type "tidy"; sleep 0.7; shot big-palette; ./drag press 53 none; sleep 1
kill $helper; stop
run -onboarded YES -island.size 0.85; ./drag move $C 6; sleep 1; shot small-hover; ./drag move $C 600; stop

echo "== the size slider"
defaults delete $ID island.size 2>/dev/null
run -onboarded YES -demoSettings YES -demoTab look; shot settings-look
# 0.85 to 1.5 along its track: 100% is just under a quarter of the way.
./drag drag @settings.size:0.23 @settings.size:0.4 @settings.size:0.55 2 & sleep 2.8; shot size-preview; wait $!; sleep 3; shot size-settled
size=$(defaults read $ID island.size 2>/dev/null); echo "size: $size"
grep -q '^1\.[1-4]' <<<"$size" && echo "PASS size slider" || bad="$bad size-slider"
./drag tap settings.resetLook; sleep 1; size=$(defaults read $ID island.size 2>/dev/null); echo "after Reset: $size"; shot size-reset
[ "$size" = 1 ] && echo "PASS size reset" || bad="$bad size-reset"
defaults delete $ID island.size 2>/dev/null; stop

echo "== full screen"
run -onboarded YES -module.app.ultinotch.snap.enabled YES; ./drag full > full.log & full=$!; sleep 3; ready full.log; sleep 2; shot fullscreen; tail -1 full.log
grep -q ' full$' full.log || bad="$bad full-screen-setup"
./drag press 124 control-option; sleep 3; shot fullscreen-snapped; tail -1 full.log
tail -1 full.log | grep -q ' full$' && echo "PASS a full-screen window stays as it is" || bad="$bad snap-full-screen"
kill $full; wait $full 2>/dev/null; sleep 2; stop

echo "== drop a file in full screen, on a screen without a camera"
cp files/photo.png files/fullscreen-photo.png
run -onboarded YES; ./drag full "$PWD/files/fullscreen-photo.png" > full.log & full=$!; sleep 3; ready full.log; sleep 2; ./drag move $C 600; sleep 1
hidden=$(./drag pixel $C 12)
./drag drag $C 500 $C 24 @drop.tray 4 & sleep 5.5; shot fullscreen-filedrag; wait $!; sleep 1.5; grep 'drag ended' full.log
./drag move $C 600; sleep 3; again=$(./drag pixel $C 12); shot fullscreen-filedrag-after
echo "top of the screen: before $hidden, after $again"
defaults read $ID shelf.items 2>/dev/null | grep -q fullscreen-photo.png && echo "PASS drop in full screen" || bad="$bad full-screen-drop"
[ "${hidden%% *}" -gt 150 ] && [ "${again%% *}" -gt 150 ] && echo "PASS hidden before and after" || bad="$bad full-screen-drop-hides"
kill $full; wait $full 2>/dev/null; sleep 2; stop

echo "== a mouse wheel moves the clipboard's cards, both ways"
scroll_clipboard() { # <size>
  local end start n
  run -onboarded YES -island.size "$1"
  for n in 1 2 3 4 5 6 7; do printf "scroll $n" | pbcopy; sleep 1.2; done
  ./drag press 9 control-option; sleep 1; ./drag scroll @clipboard.card.1 -40; sleep 0.7; shot "clipboard-scrolled-$1"
  ./drag click @clipboard.card.6; sleep 1; end=$(pbpaste)
  # The copied card is now the first one, so 7 comes second.
  ./drag scroll @clipboard.card.6 40; sleep 0.7; shot "clipboard-back-$1"; ./drag click @clipboard.card.1; sleep 1; start=$(pbpaste)
  echo "size $1: last card '$end', second card '$start'"
  [ "$end" = "scroll 1" ] && [ "$start" = "scroll 7" ] && echo "PASS clipboard scrolls at $1" || bad="$bad clipboard-scroll-$1"
  ./drag press 53 none; ./drag move $C 600; sleep 1; stop
}
scroll_clipboard 1
scroll_clipboard 1.5

echo "== a quick note: the notch stays open while you type, and the note is still there after a relaunch"
note="$HOME/Library/Application Support/Ulti Notch/note.txt"; rm -f "$note"
beside() { ./drag pixel $((C-190)) 100; } # inside the note when the notch is open, below its one line
run -onboarded YES; ./drag move $C 600; sleep 1; shut=$(beside)
./drag press 45 control-option; sleep 1; ./drag type "Buy oat milk"; ./drag move $C 60; sleep 1; open=$(beside)
./drag move $C 600; sleep 2; away=$(beside); shot note
./drag press 53 none; sleep 1.5; closed=$(beside); echo "beside the camera: shut $shut, typing $open, pointer away $away, after Escape $closed"
[ "$open" != "$shut" ] && [ "$away" = "$open" ] && [ "$closed" = "$shut" ] && echo "PASS stays open while typing" || bad="$bad note-stays-open"
stop; run -onboarded YES; ./drag press 45 control-option; sleep 1; shot note-again; ./drag press 53 none; sleep 1; stop
cat "$note"; echo; grep -q "Buy oat milk" "$note" && echo "PASS note kept" || bad="$bad note"

echo "== controls: keep awake, capture, and the way to add a shortcut"
awake() { pmset -g assertions | grep -c "Keep awake is on in UltiNotch"; }
run -onboarded YES; ./drag press 49 option; sleep 1; ./drag type "controls"; sleep 0.5; ./drag press 36 none; sleep 0.8; ./drag move $C 100; sleep 0.5; shot controls
# The first click shows how long.
before=$(awake); ./drag click @control.awake; sleep 1; choosing=$(awake); shot controls-awake-choices
./drag click @control.awake.60; sleep 1; during=$(awake); shot controls-awake; ./drag click @control.awake; sleep 1; after=$(awake)
echo "keep awake: before $before, choosing $choosing, on $during, off $after"
[ "$before" = 0 ] && [ "$choosing" = 0 ] && [ "$during" -gt 0 ] && [ "$after" = 0 ] && echo "PASS keep awake" || bad="$bad keep-awake"
./drag click @control.add; sleep 2; shot controls-add
osascript -e 'tell application "System Events" to tell process "UltiNotch" to get name of windows' | grep -q "UltiNotch Settings" && echo "PASS add a shortcut" || bad="$bad add-shortcut"
stop; run -onboarded YES
./drag press 53 none; ./drag move $C 600; sleep 1
./drag press 49 option; sleep 1; ./drag type "screenshot"; sleep 0.5; ./drag press 36 none; sleep 4; shot controls-capture
pgrep -fl "screencaptureui|Screenshot.app" && echo "PASS capture opens" || bad="$bad capture"
./drag press 53 none; sleep 1; stop
echo "shortcuts on this Mac: $(shortcuts list 2>&1 | head -3)"

echo "== the timer is up: the notch moves until it's opened, also over a full-screen app"
ring() { ./drag press 49 option; sleep 1; ./drag type "quick timer"; sleep 0.5; ./drag press 36 none; ./drag move $C 600; sleep 1; } # done at once
# Enough pictures for more than one whole ring, or they can all miss the far ends of the swing.
film() { # <name> [pictures]
  local n; rm -f "$1"-edge-*.png; for n in $(seq -w "${2:-12}"); do screencapture -x -m "$1-edge-$n.png"; sleep 0.05; done; }
edges() { # <name>: how far the right edge of the island travelled in its film
  local all
  all=$(./drag edge 12 "$1"-edge-*.png | sort -n | tr '\n' ' '); echo "$1: right edge at $all"; read -r low _ <<<"$all"; high=${all% }; high=${high##* }; }
# GitHub's Macs come with Reduce Motion on, and then the notch rightly stays still.
defaults write com.apple.universalaccess reduceMotion -bool false; echo "reduce motion: $(defaults read com.apple.universalaccess reduceMotion)"
run -onboarded YES -timer.quick 0; ./drag move $C 600; ring; shot timer-done; film ringing; edges ringing
[ "$low" -gt 0 ] && [ $((high - low)) -ge 8 ] && echo "PASS the notch moves" || bad="$bad timer-moves"
# Measured afterwards: the alarm ends by itself, so there's no time for it in between.
ring; rung=$SECONDS; film again; ./drag move $C 6; sleep 0.6; ./drag move $C 600; sleep 1.2; film answered 6; took=$((SECONDS - rung)); shot timer-answered
edges again; again=$((high - low)); edges answered
echo "answered within $took s" # Longer than the alarm would prove nothing.
[ "$again" -ge 8 ] && [ "$took" -le 8 ] && [ "$low" -gt 0 ] && [ $((high - low)) -le 1 ] && echo "PASS opening it stops it" || bad="$bad timer-answered"
sleep 10; ./drag full > full.log & full=$!; sleep 3; ready full.log; sleep 2; ./drag move $C 600; sleep 1
before=$(./drag pixel $C 6); ring; shot fullscreen-timer-done; during=$(./drag pixel $C 6); sleep 12; after=$(./drag pixel $C 6); shot fullscreen-timer-after
echo "top of the screen: before $before, ringing $during, after $after"
[ "${before%% *}" -gt 150 ] && [ "${during%% *}" -lt 60 ] && [ "${after%% *}" -gt 150 ] && echo "PASS comes out over a full-screen app" || bad="$bad timer-full-screen"
kill $full; wait $full 2>/dev/null; sleep 2; stop
defaults write com.apple.universalaccess reduceMotion -bool true

echo "== full screen: point at the notch, or click it"
from_full_screen() { # <name> <move|click> <hidden|small> <settings...>
  local name=$1 how=$2 resting=$3 full rest out again before after; shift 3
  looks() { [ "${1%% *}" -gt 150 ] && echo hidden || echo small; } # the notch itself: orange window or black island
  run -onboarded YES -demoNotch "${NOTCH:-YES}" "$@"; ./drag full > full.log & full=$!; sleep 3; ready full.log; sleep 2; ./drag move $C 600; sleep 1
  before=$(looks "$(./drag pixel $C 12)"); rest=$(./drag pixel $((C-190)) 100); ./drag $how $C "${TOP:-12}"; sleep 1.5; shot "fullscreen-$name"; out=$(./drag pixel $((C-190)) 100)
  ./drag move $C 600; sleep 2.5; again=$(./drag pixel $((C-190)) 100); after=$(looks "$(./drag pixel $C 12)"); shot "fullscreen-$name-away"
  echo "beside the camera: at rest $rest ($before), $name $out, away $again ($after), expected $resting"
  [ "$before$after" = "$resting$resting" ] && [ "${rest%% *}" -gt 150 ] && [ "${out%% *}" -lt 60 ] && [ "${again%% *}" -gt 150 ] && echo "PASS full screen $name" || bad="$bad full-screen-$name"
  kill $full; wait $full 2>/dev/null; sleep 2; stop
}
from_full_screen click click hidden -island.hidesInFullScreen YES -island.expandsOnHover NO
from_full_screen point move hidden -island.hidesInFullScreen YES
from_full_screen point-small move small -island.hidesInFullScreen NO
# A screen without a camera: only its top edge counts.
NOTCH=NO TOP=0 from_full_screen point-edge move hidden

echo "== the menu bar icon can go, and the app stays"
# Pressed by name: clicking at a place in the window once hit another window that was in front of it.
run -onboarded YES -demoSettings YES; sleep 0.5; shot settings-general; ./drag tap settings.menuBarIcon; sleep 2; shot no-menu-icon
[ "$(defaults read $ID menuBar.shows)" = 0 ] && kill -0 $pid && echo "PASS menu bar icon" || bad="$bad menu-icon"
./drag tap settings.quit; sleep 2
kill -0 $pid 2>/dev/null && { bad="$bad quit"; stop; } || echo "PASS quit from settings"
defaults delete $ID menuBar.shows 2>/dev/null

echo "== lyrics move with the song"
kill $player; sleep 1; FakePlayer.app/Contents/MacOS/FakePlayer Yellow Coldplay 267 60 > player.log 2>&1 & player=$!; sleep 2
run -onboarded YES -media.lyrics YES -demoOpen YES; ./drag move $C 60; sleep 4
for i in 1 2 3; do shot "lyrics-$i"; sleep 5; done
./drag move $C 600; stop

echo "== Claude Code: the real one, signed out"
mkdir -p ~/.claude; echo '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"/usr/bin/true http://ulti-notch/claude"}]}]}}' > ~/.claude/settings.json
npm install -g @anthropic-ai/claude-code >/dev/null 2>&1; ls -lL "$(npm prefix -g)/bin/claude"; claude --version
ai() { ./drag press 49 option; sleep 1; ./drag type "ai coding"; sleep 0.5; ./drag press 36 none; sleep 0.6; ./drag move $C 60; sleep "$1"; }
run -onboarded YES -module.app.ultinotch.agents.enabled YES; ai 8; shot claude-signed-out; ./drag move $C 600; stop
pgrep -fl "stream-json" && bad="$bad claude-left-running"
echo "== Claude Code: a stand-in with a plan, and today's history"
mkdir -p ~/.local/bin ~/.claude/projects/my-app; date=$(date -u +%Y-%m-%dT%H:%M:%S)
cat > ~/.local/bin/claude <<E
#!/bin/sh
read -r line; case "\$line" in *get_usage*) echo '{"type":"control_response","response":{"subtype":"success","response":{"rate_limits_available":true,"rate_limits":{"five_hour":{"utilization":37,"resets_at":"$(date -u -v+2H +%Y-%m-%dT%H:%M:%S)+00:00"},"seven_day":{"utilization":61,"resets_at":"$(date -u -v+3d +%Y-%m-%dT%H:%M:%S)+00:00"}}}}}';; esac
E
chmod +x ~/.local/bin/claude
for id in a a b; do echo '{"type":"assistant","timestamp":"'$date'.000Z","message":{"id":"'$id'","usage":{"input_tokens":3,"cache_creation_input_tokens":90000,"cache_read_input_tokens":2400000,"output_tokens":18000}}}'; done > ~/.claude/projects/my-app/1.jsonl
{ echo '{"type":"assistant","sessionId":"1","cwd":"/x/my-app","timestamp":"'$date'.000Z","message":{"id":"c","usage":{"input_tokens":30000,"output_tokens":900}}}'
  echo '{"type":"ai-title","aiTitle":"Fix the sign-in page","sessionId":"1"}'; echo '{"type":"cost-state","sessionId":"1","totalCostUSD":1.24}'; } >> ~/.claude/projects/my-app/1.jsonl
defaults delete $ID agents.claudeUsage 2>/dev/null
run -onboarded YES -module.app.ultinotch.agents.enabled YES; ai 4; shot claude-usage; ./drag click @agents.tokens; sleep 1; shot claude-conversations; ./drag move $C 600; stop
defaults read $ID agents.claudeUsage >/dev/null 2>&1 && echo "PASS asked Claude Code" || bad="$bad claude-asked"
defaults delete $ID agents.claudeUsage 2>/dev/null

echo "== Claude's plan and Codex's"
mkdir -p ~/.codex/sessions/2026; echo '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"/usr/bin/true http://ulti-notch/codex"}]}]}}' > ~/.codex/hooks.json
{ echo '{"timestamp":"'$date'.000Z","type":"session_meta","payload":{"id":"t","cwd":"/x/site"}}'
  echo '{"timestamp":"'$date'.000Z","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"limit_id":"codex","primary":{"used_percent":12.0,"window_minutes":300,"resets_at":'$(date -v+3H +%s)'},"secondary":{"used_percent":93.0,"window_minutes":10080,"resets_at":'$(date -v+2d +%s)'}}}}'; } > ~/.codex/sessions/2026/rollout-1.jsonl
run -onboarded YES -module.app.ultinotch.agents.enabled YES; ai 4; shot codex-usage; ./drag move $C 600; stop
warned() { defaults export $ID - | python3 -c 'import plistlib,sys; print(plistlib.loads(sys.stdin.buffer.read()).get("agents.limitWarnings"))'; }
seen=$(warned); echo "$seen"; grep -q '"codex"' <<<"$seen" && echo "PASS a limit seen on the page counts as said" || bad="$bad limit-seen"
rm -f ~/.codex/hooks.json ~/.codex/sessions/2026/rollout-1.jsonl; defaults delete $ID agents.claudeUsage 2>/dev/null; defaults delete $ID agents.limitWarnings 2>/dev/null

echo "== an AI tool asks"
run -onboarded YES -module.app.ultinotch.agents.enabled YES
sock="$HOME/Library/Application Support/Ulti Notch/agents.sock"
hook() { printf '{"session_id":"1","hook_event_name":"%s","cwd":"/x/my-app","tool_name":"Bash","tool_input":{"command":"git push origin main"}}' "$1" | curl -s -m 20 --unix-socket "$sock" -H 'Expect:' --data-binary @- http://ulti-notch/claude; }
now=$(date +%s)
report() { printf '{"session_id":"1","rate_limits":{"five_hour":{"used_percentage":42,"resets_at":%s},"seven_day":{"used_percentage":81,"resets_at":%s}}}' $((now+7800)) $((now+259200+$1)) | curl -s -m 5 --unix-socket "$sock" -H 'Expect:' --data-binary @- http://ulti-notch/claude-usage; }
report 0; sleep 1; shot limit-warning; defaults read $ID agents.claudeUsage >/dev/null 2>&1 && echo "PASS claude usage" || bad="$bad usage"
first=$(warned); echo "$first"; grep -q '"level":80' <<<"$first" && echo "PASS warned about a limit" || bad="$bad limit-warning"
# Once it's gone, the same again with the reset two minutes off, which happens. The next steps start with a clear notch too.
sleep 11; report 120; sleep 1; shot limit-warning-once
[ "$(warned)" = "$first" ] && echo "PASS warned once" || bad="$bad limit-warning-twice"
hook UserPromptSubmit; hook PermissionRequest > answer.json & asked=$!; sleep 1; shot agent-alert
./drag move $C 6; sleep 1.5; shot agent-ask
./drag click @agents.allow; wait $asked; cat answer.json; echo
grep -q '"allow"' answer.json && echo "PASS approve from the notch" || bad="$bad approve"
echo "== Claude Code asks with choices"
ask() { printf '{"session_id":"1","hook_event_name":"PermissionRequest","cwd":"/x/my-app","tool_name":"AskUserQuestion","tool_input":{"questions":[%s]}}' "$1" | curl -s -m 40 --unix-socket "$sock" -H 'Expect:' --data-binary @- http://ulti-notch/claude; }
colour='{"question":"Which colour?","header":"Colour","options":[{"label":"Red","description":"Warm"},{"label":"Blue","description":"Cool"}],"multiSelect":false}'
rooms='{"question":"Which rooms?","header":"Rooms","options":[{"label":"Kitchen","description":"Downstairs"},{"label":"Hall","description":"By the door"}],"multiSelect":true}'
./drag move $C 600; sleep 1; ask "$colour" > answer.json & asked=$!; sleep 1; shot question-alert
./drag move $C 6; sleep 1.5; shot question
./drag click @agents.choice.1; wait $asked; cat answer.json; echo
grep -q '"answers":{"Which colour?":"Blue"}' answer.json && echo "PASS answer a question" || bad="$bad question"
./drag move $C 600; sleep 1; ask "$rooms,$colour" > answer.json & asked=$!; sleep 1; ./drag move $C 6; sleep 1.5
./drag click @agents.choice.0; sleep 0.3; ./drag click @agents.choice.1; sleep 0.3; shot questions-ticked
./drag click @agents.next; sleep 1; ./drag click @agents.choice.0; sleep 0.3; shot questions-last; ./drag click @agents.next
wait $asked; cat answer.json; echo
grep -q '"answers":{"Which colour?":"Red","Which rooms?":"Kitchen, Hall"}' answer.json && echo "PASS answer several questions" || bad="$bad questions"
./drag move $C 600; sleep 1; hook Stop; sleep 1; shot agent-done; stop
run -onboarded YES -module.app.ultinotch.agents.enabled YES -demoSettings YES -demoTab app.ultinotch.agents; shot settings-agents; stop
echo "== tabs in the user's order, in their colour"
run -onboarded YES -demoSettings YES -demoTab tabs -island.tabOrder '("app.ultinotch.controls")' -island.hiddenTabs '("app.ultinotch.mirror")' -island.accent pink
shot settings-tabs; ./drag move $C 6; sleep 1; shot tabs-own-order; ./drag move $C 600; stop
run -onboarded YES -demoSettings YES -demoTab shortcuts; shot shortcuts; stop
echo "== every file out of the tray at once, then one"
cp files/photo.png files/second.png
defaults write $ID shelf.items -array "$FILE" "$PWD/files/second.png"
run -onboarded YES
./drag window "$FILE" > window.log 2>&1 & helper=$!; sleep 3; ready window.log; read -r _ X Y _ _ < <(grep '^frame' window.log | tail -1)
tray() { ./drag move $C 6; sleep 1.5; ./drag press 19 control-option; sleep 1; } # the second tab
tray; shot tray-two
./drag drag @tray.dragAll $C 300 $((X+200)) $((Y+150)) 2 & sleep 3; shot tray-drag-all; wait $!; sleep 1; cat window.log
grep -qx 'dropped 2' window.log && echo "PASS drag all" || bad="$bad drag-all"
./drag move $C 600; sleep 1; tray; shot tray-after-drag-all
./drag drag @tray.item.photo.png $C 300 $((X+200)) $((Y+150)) 2; sleep 1; tail -1 window.log
grep -qx 'dropped 1' window.log && echo "PASS drag one" || bad="$bad drag-one"
kill $helper; ./drag move $C 600; stop; defaults delete $ID shelf.items
echo "== lyrics service"
curl -s -m 15 -A UltiNotch 'https://lrclib.net/api/get?track_name=Bohemian%20Rhapsody&artist_name=Queen&album_name=A%20Night%20at%20the%20Opera&duration=354' | python3 -c 'import json,sys; d=json.load(sys.stdin); print("PASS lyrics service, synced lines:", (d.get("syncedLyrics") or "").count("["))' || echo "lyrics service did not answer"
curl -s -m 15 -A UltiNotch 'https://lrclib.net/api/search?track_name=Yellow&artist_name=Coldplay' | python3 -c 'import json,sys; d=json.load(sys.stdin); print("PASS lyrics search, songs:", len(d), "timed:", sum(bool(e.get("syncedLyrics")) for e in d), "keys:", sorted(d[0]))' || echo "lyrics search did not answer"
kill $player
[ -z "$bad" ] || fail "FAIL:$bad"
