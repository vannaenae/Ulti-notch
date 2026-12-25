#!/bin/bash
# Trial, removed before merging: snapping real apps' windows, as its own app with its own permission.
set -uo pipefail
SRC="$1"; ID=io.github.vannaenae.UltiNotch; DB="/Library/Application Support/com.apple.TCC/TCC.db"
sw_vers; csrutil status
mkdir -p t && cd t
swiftc -swift-version 5 -o drag "$(dirname "$0")/DragHelper.swift" 2>/dev/null || swiftc -swift-version 5 -o drag ../scripts/ci/DragHelper.swift || exit 1
W=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSScreen.screens.js[0].frame.size.width'); C=$((${W%.*} / 2)); echo "width $W"
osascript -e 'tell application "System Events" to tell every desktop to set picture to "/System/Library/Desktop Pictures/Solid Colors/Teal.png"' || true
shot() { screencapture -x -C s.png && sips -s format jpeg -s formatOptions 60 -Z 1280 s.png --out s.jpg >/dev/null; echo "IMG $1 $(base64 -i s.jpg | tr -d '\n')"; }
grant() { # as if switched on in System Settings, tied to this exact build like macOS does
  codesign -dr- "$1" 2>/dev/null | sed 's/^#* *//' | tee req.txt; sed 's/^designated => //' req.txt | csreq -r- -b req.bin
  sudo sqlite3 "$DB" "DELETE FROM access WHERE client='$ID'; INSERT INTO access (service,client,client_type,auth_value,auth_reason,auth_version,csreq,indirect_object_identifier_type,indirect_object_identifier,flags) VALUES('kTCCServiceAccessibility','$ID',0,2,4,1,X'$(xxd -p req.bin | tr -d '\n')',0,'UNUSED',0);"
  sudo launchctl kickstart -k system/com.apple.tccd 2>/dev/null || sudo killall tccd; sleep 2; }
start() { pkill -x UltiNotch; sleep 1; open "$1"; sleep 5; pgrep -x UltiNotch >/dev/null || echo "NOT RUNNING"; }
place() { osascript -e "tell application \"$1\" to activate" -e 'delay 0.7' -e "tell application \"System Events\" to tell process \"$1\"" -e 'set position of window 1 to {150, 260}' -e 'set size of window 1 to {620, 380}' -e 'end tell' >/dev/null; sleep 0.8; }
where_() { osascript -e "tell application \"System Events\" to tell process \"$1\" to get {position, size} of window 1" | tr -d ' '; }
check() { local f; f=$(where_ "$2"); IFS=, read -r x _ w _ <<<"$f"; if [ "$x" -le 2 ] && [ $((w-C)) -le ${3:-3} ] && [ $((C-w)) -le 3 ]; then echo "RESULT PASS $1 [$f]"; else echo "RESULT FAIL $1 [$f]"; fi; }
try() { # name app viaY
  place "$2"; ./drag drag 460 268 $C "$3" $((C-190)) 89 2 & sleep 2.2; shot "$1-top"; sleep 1.2; shot "$1-tile"; wait $!; sleep 2; shot "$1-after"; check "$1" "$2" "${4:-3}"; ./drag press 53 none; sleep 1; }

defaults write $ID onboarded -bool YES; defaults write $ID module.$ID.x -bool NO; defaults write $ID module.app.ultinotch.snap.enabled -bool YES
rm -rf /Applications/UltiNotch.app; cp -R "$SRC" /Applications/; A=/Applications/UltiNotch.app
echo hello > note.txt; open -a TextEdit note.txt; open /Applications; open -a Safari; sleep 6; shot apps
grant $A; start $A
try textedit-45 TextEdit 45
try textedit-edge TextEdit 0
try finder-edge Finder 0
try safari-edge Safari 0 70
place TextEdit; ./drag press 123 control-option; sleep 1.5; check shortcut-textedit TextEdit
place Safari; ./drag press 123 control-option; sleep 1.5; check shortcut-safari Safari 70
echo "== the next version, installed over it"
pkill -x UltiNotch; sleep 1
/usr/libexec/PlistBuddy -c 'Set CFBundleShortVersionString 9.9.9' $A/Contents/Info.plist; codesign --force --sign - --preserve-metadata=entitlements $A
start $A; shot updated
osascript -e 'tell application "TextEdit" to activate'; sleep 1
place TextEdit; ./drag drag 460 268 $C 45 $((C-190)) 89 2 & sleep 2.6; shot nopermission-drag; wait $!; sleep 1.5; shot nopermission-dropped
place TextEdit; ./drag press 123 control-option; sleep 1.5; check updated-shortcut TextEdit
echo "== the update cleared the old entry and asked again; now switch it on"
echo "old entries left: $(sudo sqlite3 "$DB" "SELECT count(*) FROM access WHERE client='$ID' AND auth_value=2")"
shot asked; grant $A; sleep 4
place TextEdit; ./drag press 123 control-option; sleep 1.5; check regranted-shortcut TextEdit
osascript -l JavaScript -e 'ObjC.import("Foundation"); $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately("com.apple.accessibility.api", $(), $(), true)'; sleep 4
place TextEdit; ./drag press 123 control-option; sleep 1.5; check regranted-told-shortcut TextEdit
old=$(pgrep -x UltiNotch); shot before-reopen
osascript -e 'tell application "System Events" to tell process "UltiNotch"' -e 'set frontmost to true' -e 'repeat with e in (entire contents of window 1)' -e 'try' -e 'if class of e is button and name of e is "Reopen UltiNotch" then' -e 'click e' -e 'return "clicked"' -e 'end if' -e 'end try' -e 'end repeat' -e 'end tell'
sleep 6; echo "RESULT pid $old then $(pgrep -x UltiNotch)"
place TextEdit; ./drag press 123 control-option; sleep 1.5; check reopened-shortcut TextEdit
try reopened-45 TextEdit 45
echo "== video"
pkill -x UltiNotch; killall universalAccessAuthWarn; osascript -e 'quit app "Safari"'; sleep 1; start $A; osascript -e 'tell application "System Events" to tell process "UltiNotch" to click button 1 of window 1' 2>/dev/null
put() { osascript -e "tell application \"System Events\" to tell process \"$1\"" -e "set position of window 1 to {$2, $3}" -e "set size of window 1 to {$4, $5}" -e 'end tell' >/dev/null; }
osascript -e 'tell application "Finder" to activate' -e 'delay 0.5' -e 'tell application "TextEdit" to activate' -e 'delay 0.5'
put Finder 420 330 540 320; put TextEdit 90 150 520 330; ./drag move 700 560; sleep 1
rm -f rec.mov; screencapture -v -C -V 36 rec.mov & rec=$!; sleep 2.5
./drag drag 420 164 $C 30 $((C-190)) 89 1; sleep 1.5; echo "left $(where_ TextEdit)"
./drag click 800 345; sleep 0.6
./drag drag 800 345 $C 30 $((C-153)) 89 1; sleep 1.5; echo "right $(where_ Finder)"
./drag press 123 control-option; sleep 1.6; echo "shortcut left $(where_ Finder)"
./drag press 124 control-option; sleep 1.6; echo "shortcut right $(where_ Finder)"
./drag drag 330 39 $C 30 $((C+172)) 89 1; sleep 1.5; echo "full $(where_ TextEdit)"
wait $rec; ls -l rec.mov
avconvert -p PresetHighestQuality -s rec.mov -o out.mp4 --replace >/dev/null 2>&1 || cp rec.mov out.mp4; ls -l out.mp4
[ "$(stat -f%z rec.mov)" -lt 12000000 ] && cp rec.mov out.mp4
base64 -i out.mp4 | tr -d '\n' | fold -w 60000 | awk '{print "VID " NR " " $0}'; echo
exit 0
