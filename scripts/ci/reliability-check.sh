#!/bin/bash
# CI only: runs the built app for a while: what it uses, screens coming and going, sleep, and many
# openings. Prints screenshots as base64 "IMG" lines, like launch-check.sh.
set -uo pipefail
bad=""; pid=""; player=""; screen=""
APP="$1"; BIN="$APP/Contents/MacOS/UltiNotch"; bridge="$APP/Contents/Resources/MediaBridge"
fail() { echo "::error::$1"; exit 1; }
shot() { # <name> [2 for the second screen]
  rm -f s.png s.jpg; screencapture -x -D "${2:-1}" s.png && sips -s format jpeg -s formatOptions 70 -Z 1600 s.png --out s.jpg >/dev/null && echo "IMG app-$1 $(base64 -i s.jpg | tr -d '\n')"; }
run() { "$BIN" "$@" > app.log 2>&1 & pid=$!; sleep 6; kill -0 $pid || { cat app.log; fail "app crashed with: $*"; }; }
stop() { kill $pid; wait $pid 2>/dev/null; sleep 1; }
alive() { kill -0 $pid 2>/dev/null; }
over() { awk -v a="$1" -v b="$2" 'BEGIN { exit !(a > b) }'; }
trap 'kill $pid $player $screen 2>/dev/null' EXIT

swiftc -swift-version 5 -o drag "$(dirname "$0")/DragHelper.swift" || fail "drag helper"
clang -fobjc-arc -framework AppKit -o screens "$(dirname "$0")/ScreenHelper.m" || fail "screen helper"
mkdir -p FakePlayer.app/Contents/MacOS
/usr/libexec/PlistBuddy -c 'Add CFBundleIdentifier string io.github.vannaenae.FakePlayer' -c 'Add CFBundleExecutable string FakePlayer' -c 'Add CFBundlePackageType string APPL' FakePlayer.app/Contents/Info.plist >/dev/null
swiftc -swift-version 5 -o FakePlayer.app/Contents/MacOS/FakePlayer "$(dirname "$0")/FakePlayer.swift" || fail "fake player"
codesign --force --sign - FakePlayer.app
# A plain light picture, so a black notch stands out on every screen.
wallpaper() { osascript -e 'tell application "System Events" to tell every desktop to set picture to "/System/Library/Desktop Pictures/Solid Colors/Teal.png"' || true; }
wallpaper
main() { # The middle of the main screen, which changes size when a second one comes or goes.
  W=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSScreen.screens.js[0].frame.size.width'); C=$((${W%.*} / 2)); echo "screen width $W"; }
main

opens() { # <step> <middle of the screen> <1|2: which screen>: hover opens it, and moving away closes it
  local shut open again
  ./drag move "$2" 600; sleep 1.5; shut=$(./screens dark "$3")
  ./drag move "$2" 6; sleep 1.5; open=$(./screens dark "$3")
  ./drag move "$2" 600; sleep 1.5; again=$(./screens dark "$3")
  echo "$1: black below the camera: shut $shut%, pointed at $open%, away again $again%"
  alive && [ "${shut:-100}" -lt 30 ] && [ "${open:-0}" -gt 50 ] && [ "${again:-100}" -lt 30 ] && echo "PASS $1" || bad="$bad ${1// /-}"
}

echo "== battery"
# Seconds of work so far by the part of macOS that draws every window, the moving sound bars included.
drawing() { ps -axo cputime=,comm= | awk '/WindowServer$/ { n = split($1, t, ":"); s = 0; for (i = 1; i <= n; i++) s = s * 60 + t[i]; print s; exit }'; }
resources() { # <state> <most cpu allowed> <settings...>
  local state=$1 most=$2 cpu wakeups memory idle count drawn; shift 2
  run -onboarded YES "$@"; ./drag move $C 600; sleep 9; drawn=$(drawing)
  read -r cpu wakeups memory idle count < <(./screens usage $pid 30)
  if [ -z "${count:-}" ]; then echo "no figures for $state"; tail -5 app.log; bad="$bad resources-$state"; stop; return; fi
  echo "RESOURCES $state cpu $cpu wakeups/s $wakeups memory $memory"
  echo "$state: $count processes, $idle of the wakeups/s from idle, app's own time so far $(ps -o cputime= -p $pid | tr -d ' ')"
  echo "$state: macOS drawing the screen, $(awk -v a="${drawn:-0}" -v b="$(drawing)" 'BEGIN { printf "%.2f", (b - a) / 30 * 100 }')% cpu"
  over "$cpu" "$most" && bad="$bad cpu-$state" || echo "PASS cpu $state"
  stop
}
resources idle 3
FakePlayer.app/Contents/MacOS/FakePlayer > player.log 2>&1 & player=$!
sleep 4
# Without a song to follow, the figures for playing would mean nothing.
(sleep 3) | /usr/bin/perl "$bridge/media-bridge.pl" "$bridge/libUltiMedia.dylib" > bridge.txt
grep -q 'Bridge Test Song' bridge.txt || { cat player.log; bad="$bad nothing-playing"; }
resources playing 15
kill $player; wait $player 2>/dev/null; player=""; sleep 1
resources all-on 3 -module.app.ultinotch.agents.enabled YES -module.app.ultinotch.downloads.enabled YES -module.app.ultinotch.clipboard.enabled YES -clipboard.agreed 1

echo "== screens"
plug() { # Plugs in a second screen. Its answer is in hold.log.
  ./screens hold 1280 800 > hold.log 2>&1 & screen=$!
  for _ in $(seq 60); do
    grep -q '^screen' hold.log && return 0
    kill -0 $screen 2>/dev/null || break
    sleep 0.25
  done
  unplug; return 1
}
unplug() { kill $screen 2>/dev/null; wait $screen 2>/dev/null; screen=""; }
why() { local reason; reason=$(sed -n 's/^SKIP //p' hold.log); echo "${reason:-the screen helper stopped or did not answer: $(tail -1 hold.log)}"; }
place() { alive && ./screens islands $pid "$1" "$2"; }
islands() { # <step> <how many screens> <all|main: which have an island>. A moment to catch up is fine.
  local seen
  for _ in $(seq 40); do seen=$(place "$2" "$3") && { echo "$1: $seen"; return 0; }; sleep 0.25; done
  echo "$1: ${seen:-the app is gone}"; return 1
}
step() { islands "$@" && echo "PASS $1" || bad="$bad ${1// /-}"; }
second() { read -r X2 _ W2 _ < <(./screens second); C2=$((X2 + W2 / 2)); }
screens() {
  local n ok=yes before
  run -onboarded YES; ./drag move $C 600
  step "one screen" 1 all
  plug || { echo "SKIP screens: $(why)"; stop; return; }
  wallpaper; sleep 2; second; main
  step "second screen" 2 all
  opens "hover on the main screen" $C 1
  opens "hover on the second screen" $C2 2
  ./drag move $C2 6; sleep 1.5; shot screens-main; shot screens-second 2
  for n in 1 2 3 4 5; do
    ./drag move $C2 6; sleep 0.6 # open when the screen goes
    unplug; islands "unplugged $n" 1 all || ok=no
    [ $n = 1 ] && shot screens-unplugged
    plug || { echo "SKIP screens from replug $n: $(why)"; [ $ok = yes ] || bad="$bad replug"; stop; return; }
    second; islands "plugged in again $n" 2 all || ok=no
  done
  sleep 3; islands "after five times" 2 all || ok=no
  [ $ok = yes ] && echo "PASS unplugging while open, five times" || bad="$bad replug"
  before=$(./screens second); ./screens mode; sleep 3
  if [ "$(./screens second)" = "$before" ]; then echo "SKIP resolution: the second screen stayed at $before"; else
    second; step "another resolution" 2 all; fi
  wallpaper; sleep 2; opens "hover after all that" $C2 2
  shot screens-resolution 2; stop

  # Without a built-in screen, the main one takes its place.
  run -onboarded YES -island.displays builtIn
  step "built-in screen only" 2 main
  unplug; step "built-in screen only, unplugged" 1 main; stop
}
screens
[ -z "$screen" ] || unplug
sleep 2; main

echo "== sixty openings"
run -onboarded YES; opens "hover before" $C 1; sleep 3
read -r _ _ before _ < <(./screens usage $pid 1)
for _ in $(seq 60); do ./drag move $C 6; sleep 0.5; ./drag move $C 600; sleep 0.8; done
opens "hover after sixty" $C 1; sleep 3
read -r _ _ after _ < <(./screens usage $pid 1)
echo "memory: before ${before:-?} MB, after ${after:-?} MB"
[ -n "${before:-}" ] && [ -n "${after:-}" ] && ! over "$after" "$(awk -v b="$before" 'BEGIN { print b + 80 }')" && echo "PASS memory" || bad="$bad memory"
stop

# Last, because a Mac that locks when its screen sleeps can't be used afterwards.
echo "== screen asleep"
asleep() { [[ "$(./screens display)" == asleep* ]]; }
run -onboarded YES; ./drag move $C 600; sleep 2
pmset displaysleepnow; sleep 5; state=$(./screens display)
if ! asleep; then echo "SKIP screen asleep: the screen was $state 5 s after pmset displaysleepnow"; else
  read -r cpu wakeups memory _ < <(./screens usage $pid 15)
  if asleep; then echo "RESOURCES screen-asleep cpu ${cpu:-?} wakeups/s ${wakeups:-?} memory ${memory:-?}"; else echo "SKIP figures while asleep: the screen woke by itself"; fi
  alive && echo "PASS alive while the screen sleeps" || bad="$bad asleep"
fi
caffeinate -u -t 2; sleep 3; state=$(./screens display); echo "after waking: $state"; shot woken
alive && echo "PASS alive after waking" || bad="$bad woken"
if [ "$state" = "awake unlocked" ]; then step "island after waking" 1 all; opens "hover after waking" $C 1
else echo "SKIP hover after waking: the screen was $state"; fi
stop
[ -z "$bad" ] || fail "FAIL:$bad"
