#!/bin/bash
# Trial: real Finder icons dragged to Convert, and the right-click menu. $1 app, $2 bundle id
set -uo pipefail
APP="$1"; ID="$2"; BIN="$APP/Contents/MacOS/UltiNotch"
shot() { screencapture -x s.png && sips -s format jpeg -s formatOptions 70 s.png --out s.jpg >/dev/null; echo "IMG conv-$1 $(base64 -i s.jpg | tr -d '\n')"; }
swiftc -swift-version 5 -o drag scripts/ci/DragHelper.swift
C=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); Math.round($.NSScreen.screens.js[0].frame.size.width/2)'); echo "centre $C"
D=~/Desktop; sips -s format png "$APP/Contents/Resources/AppIcon.icns" --out base.png >/dev/null
sips -s format heic base.png --out $D/a.heic >/dev/null; sips -s format jpeg base.png --out $D/b.jpg >/dev/null; sips -s format pdf base.png --out $D/c.pdf >/dev/null
m=$(find /System/Library /Library /System/Applications -name "*.mov" -size +20k 2>/dev/null | head -1); echo "movie: $m"; cp "$m" $D/d.mov; ls -l $D; sleep 3
osascript -e 'tell application "Finder" to close every window'
n=0; for f in a.heic b.jpg c.pdf d.mov; do osascript -e "tell application \"Finder\" to set desktop position of item \"$f\" of desktop to {$((150+n*150)), 500}"; n=$((n+1)); done
osascript -e 'tell application "Finder" to get desktop position of every item of desktop'
xattr -w x y $D/a.heic; touch start; sleep 1
n=0; for f in a.heic b.jpg c.pdf d.mov; do
  echo "=== $f"; defaults delete "$ID" shelf.items 2>/dev/null; defaults delete "$ID" shelf.bookmarks 2>/dev/null
  "$BIN" -onboarded YES > app.log 2>&1 & pid=$!; sleep 5
  ./drag drag $((150+n*150)) 500 $C 24 $((C+54)) 85 1; sleep 1.5; shot "$f-dropped"
  echo "in tray: $(defaults read "$ID" shelf.items 2>&1 | tr -d '\n')"
  ./drag click $((C-128)) 122; sleep 4; shot "$f-converted"
  find $D ~/Downloads -newer start -type f | grep -v DS_Store; cat app.log
  kill $pid; wait $pid 2>/dev/null; n=$((n+1)); sleep 1
done
echo "=== right-click b.jpg"; touch start2; sleep 1
defaults delete "$ID" shelf.items 2>/dev/null; defaults delete "$ID" shelf.bookmarks 2>/dev/null
"$BIN" -onboarded YES & pid=$!; sleep 5
./drag drag 300 500 $C 24 $((C-163)) 85 1; sleep 2; shot tray
./drag rclick $((C-177)) 75; sleep 1; ./drag move $((C-120)) 160; sleep 1.5; shot menu
./drag type "Convert"; sleep 0.5; ./drag press 124 none; sleep 0.7; shot submenu; ./drag press 36 none; sleep 3; shot after-menu
find $D ~/Downloads -newer start2 -type f | grep -v DS_Store
kill $pid
log show --last 4m --style compact --predicate 'eventMessage CONTAINS "UltiNotch" AND (eventMessage CONTAINS "Sandbox" OR subsystem == "com.apple.TCC")' 2>/dev/null | grep -i "deny\|denied\|prompt" | cut -c1-260 | sort -u | head -20
exit 0
