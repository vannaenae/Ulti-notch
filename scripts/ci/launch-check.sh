#!/bin/bash
# CI only: runs the built app for real and prints screenshots as base64 "IMG" lines.
set -uo pipefail
APP="$1"; BIN="$APP/Contents/MacOS/Ulti Notch"; bridge="$APP/Contents/Resources/MediaBridge"
fail() { echo "::error::$1"; exit 1; }
shot() { screencapture -x s.png && sips -s format jpeg -s formatOptions 70 -Z 1600 s.png --out s.jpg >/dev/null; echo "IMG app-$1 $(base64 -i s.jpg | tr -d '\n')"; }
run() { "$BIN" "$@" > app.log 2>&1 & pid=$!; sleep 6; kill -0 $pid || { cat app.log; fail "app crashed with: $*"; }; }
stop() { kill $pid; wait $pid 2>/dev/null; sleep 1; }

codesign --verify --strict "$APP" || fail "bad signature"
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

run -welcomeShown YES; shot playing
pgrep -f media-bridge.pl >/dev/null || fail "app did not start the bridge"
echo "RESOURCES $(top -l 2 -s 8 -pid $pid -stats cpu,mem | tail -1) (cpu % while playing, memory)"; stop
pgrep -f media-bridge.pl && fail "bridge outlived the app"
run -welcomeShown YES -demoOpen YES; shot open; stop
run -welcomeShown YES -demoOpen YES -island.style glass; shot glass; stop
run -welcomeShown NO; shot welcome; stop
run -welcomeShown YES -demoSettings YES; shot settings; stop
kill $player
