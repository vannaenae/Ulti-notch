#!/bin/bash
# CI only: runs the App Store edition in its sandbox and tries what the sandbox could break.
# Prints screenshots as base64 "IMG" lines, like launch-check.sh.
set -uo pipefail
bad=""
APP="$1"; BIN="$APP/Contents/MacOS/UltiNotch"; here="$(dirname "$0")"
fail() { echo "::error::$1"; exit 1; }
# Waits for the drag window: its first line can take a while on a busy machine.
ready() { for _ in $(seq 120); do grep -q '^frame' "$1" && return; sleep 0.5; done; fail "the drag window never opened"; }
shot() { screencapture -x s.png && sips -s format jpeg -s formatOptions 70 -Z 1600 s.png --out s.jpg >/dev/null; echo "IMG store-$1 $(base64 -i s.jpg | tr -d '\n')"; }
run() { "$BIN" "$@" > app.log 2>&1 & pid=$!; sleep 6; kill -0 $pid || { cat app.log; ls ~/Library/Logs/DiagnosticReports; fail "app crashed with: $*"; }; }
stop() { kill $pid; wait $pid 2>/dev/null; sleep 1; }

echo "== Music's scripting access groups, which project.yml names"
sdef /System/Applications/Music.app | grep -oE '<(property|command|class)[^>]*name="(player position|playpause|next track|shuffle enabled|sound volume|raw data|current track|artwork)"[^>]*>|access-group [^>]*' | sort | uniq -c

swiftc -swift-version 5 -o drag "$here/DragHelper.swift" || fail "drag helper"
swiftc -swift-version 5 -o download "$here/FakeDownload.swift" || fail "fake download"
W=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSScreen.screens.js[0].frame.size.width'); C=$((${W%.*} / 2))

run -onboarded NO; shot welcome
[ -d ~/Library/Containers/com.soulspce.UltiNotch/Data ] && echo "PASS sandboxed" || bad="$bad sandbox"; stop
run -onboarded NO -demoStep 1; shot connect; stop
run -onboarded YES -demoSettings YES -demoTab app.ultinotch.media; shot settings; stop
run -onboarded YES -demoSettings YES -demoTab about; shot about; stop

run -onboarded YES -module.app.ultinotch.downloads.enabled YES
echo "== a song, announced as Spotify does"
osascript -l JavaScript -e 'ObjC.import("Foundation"); $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately("com.spotify.client.PlaybackStateChanged", $(), $({"Player State":"Playing","Name":"Store Test Song","Artist":"Somebody","Album":"Album","Duration":200000,"Playback Position":30}), true)'
sleep 2; ./drag move $C 6; sleep 1.5; shot playing; ./drag move $C 600; sleep 1

echo "== a download"
./download & sleep 4; shot download; wait $!; sleep 1; shot downloaded

echo "== files"
mkdir -p files; sips -s format png "$APP/Contents/Resources/AppIcon.icns" --out files/store-photo.png >/dev/null; FILE="$PWD/files/store-photo.png"
rm -f ~/Downloads/store-photo*
./drag window "$FILE" > window.log 2>&1 & helper=$!; sleep 3; ready window.log
read -r _ X Y _ _ < <(grep '^frame' window.log | tail -1)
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
./drag click @convert.JPG; sleep 2; ./drag move $C 600; sleep 1
[ -s ~/Downloads/store-photo.jpg ] && echo "PASS convert" || bad="$bad convert"
./drag drag $((X+200)) $((Y+150)) $C 24 @drop.zip 1; sleep 3; shot compress; ./drag move $C 600; sleep 1
unzip -Z1 ~/Downloads/store-photo.png.zip | grep -qx store-photo.png && echo "PASS compress" || bad="$bad compress"
echo "== a PDF and a Word document"
kill $helper; rm -f ~/Downloads/store-page* ~/Downloads/store-letter*
sips -s format pdf files/store-photo.png --out files/store-page.pdf >/dev/null
printf 'Dear Sam,\n\nThis came from a Word document.' > letter.txt; textutil -convert docx letter.txt -output files/store-letter.docx
for pair in store-page.pdf:store-page.jpg store-letter.docx:store-letter.pdf; do
  format=$(tr a-z A-Z <<<"${pair##*.}")
  ./drag window "$PWD/files/${pair%:*}" > window.log 2>&1 & helper=$!; sleep 3; ready window.log
  read -r _ X Y _ _ < <(grep '^frame' window.log | tail -1)
  ./drag drag $((X+200)) $((Y+150)) $C 24 @drop.convert 1; sleep 1; sample $pid 1 -file sample.txt >/dev/null 2>&1; shot "convert-${pair%:*}"
  ./drag click "@convert.$format"; sleep 3; ./drag move $C 600; sleep 1
  [ -s ~/Downloads/"${pair#*:}" ] && echo "PASS convert ${pair%:*}" || { bad="$bad convert-${pair%:*}"; cat window.log; echo "what the app was doing after the drop:"; grep -m1 -A60 "Call graph" sample.txt | cut -c1-200; }
  kill $helper
done
ls -l ~/Downloads
stop
# Quit and opened again: only a bookmark still opens the original.
run -onboarded YES; ./drag move $C 6; sleep 1.5
./drag press 19 control-option; sleep 1.5; shot tray-after-relaunch
# The first file is the PNG: Convert to, then JPG.
./drag rclick @tray.item.store-photo.png; sleep 1; ./drag click "@menu:Convert to"; sleep 1; shot tray-menu
./drag click @menu:JPG; sleep 3; shot tray-menu-converted; ./drag move $C 600
[ -s ~/Downloads/"store-photo 2.jpg" ] && echo "PASS convert from the menu" || bad="$bad menu-convert"
defaults read ~/Library/Containers/com.soulspce.UltiNotch/Data/Library/Preferences/com.soulspce.UltiNotch shelf.items
stop
echo "== drop a file in full screen, on a screen without a camera"
cp files/store-photo.png files/fullscreen-photo.png
run -onboarded YES; ./drag full "$PWD/files/fullscreen-photo.png" > full.log & full=$!; sleep 3; ready full.log; sleep 2; ./drag move $C 600; sleep 1
hidden=$(./drag pixel $C 12)
./drag drag $C 500 $C 24 @drop.tray 4 & sleep 5.5; shot fullscreen-filedrag; wait $!; sleep 1.5; grep 'drag ended' full.log
./drag move $C 600; sleep 3; again=$(./drag pixel $C 12); shot fullscreen-filedrag-after
echo "top of the screen: before $hidden, after $again"
defaults read ~/Library/Containers/com.soulspce.UltiNotch/Data/Library/Preferences/com.soulspce.UltiNotch shelf.items 2>/dev/null | grep -q fullscreen-photo.png && echo "PASS drop in full screen" || bad="$bad full-screen-drop"
[ "${hidden%% *}" -gt 150 ] && [ "${again%% *}" -gt 150 ] && echo "PASS hidden before and after" || bad="$bad full-screen-drop-hides"
kill $full; wait $full 2>/dev/null; sleep 2; stop

log show --last 5m --style compact --predicate 'process == "kernel" AND eventMessage CONTAINS "Sandbox: UltiNotch"' 2>/dev/null | sed 's/.*Sandbox: //' | sort | uniq -c | sort -rn | head -30
[ -z "$bad" ] || fail "FAIL:$bad"
