#!/bin/bash
# Trial, removed before merging: films the new features, driven by a real mouse and keyboard.
set -uo pipefail
SRC="$1"; ID=io.github.vannaenae.UltiNotch; DB="/Library/Application Support/com.apple.TCC/TCC.db"; here="$PWD/scripts/ci"
mkdir -p t && cd t
swiftc -swift-version 5 -o drag "$here/DragHelper.swift" || exit 1
mkdir -p FakePlayer.app/Contents/MacOS
/usr/libexec/PlistBuddy -c 'Add CFBundleIdentifier string io.github.vannaenae.FakePlayer' -c 'Add CFBundleExecutable string FakePlayer' -c 'Add CFBundlePackageType string APPL' FakePlayer.app/Contents/Info.plist >/dev/null
swiftc -swift-version 5 -o FakePlayer.app/Contents/MacOS/FakePlayer "$here/FakePlayer.swift" || exit 1
codesign --force --sign - FakePlayer.app
W=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSScreen.screens.js[0].frame.size.width'); C=$((${W%.*} / 2)); echo "width $W"
osascript -e 'tell application "System Events" to tell every desktop to set picture to "/System/Library/Desktop Pictures/Solid Colors/Teal.png"' || true
defaults write com.apple.finder CreateDesktop -bool false; killall Finder; sleep 2 # no disk icons in the film
shot() { screencapture -x -C s.png && sips -s format jpeg -s formatOptions 60 -Z 1280 s.png --out s.jpg >/dev/null; echo "IMG $1 $(base64 -i s.jpg | tr -d '\n')"; }
A=/Applications/UltiNotch.app; rm -rf $A; cp -R "$SRC" /Applications/
codesign -dr- $A 2>/dev/null | sed 's/^#* *//;s/^designated => //' > req.txt; csreq -r- -b req.bin < req.txt
sudo sqlite3 "$DB" "DELETE FROM access WHERE client='$ID'; INSERT INTO access (service,client,client_type,auth_value,auth_reason,auth_version,csreq,indirect_object_identifier_type,indirect_object_identifier,flags) VALUES('kTCCServiceAccessibility','$ID',0,2,4,1,X'$(xxd -p req.bin | tr -d '\n')',0,'UNUSED',0);"
sudo launchctl kickstart -k system/com.apple.tccd 2>/dev/null || sudo killall tccd; sleep 2
for f in snap agents media; do defaults write $ID module.app.ultinotch.$f.enabled -bool YES; done
for k in onboarded media.lyrics demoNotch island.hidesInFullScreen; do defaults write $ID $k -bool YES; done

# Claude Code: a stand-in with sample numbers, as there's no Claude login on a test Mac.
mkdir -p ~/.local/bin ~/.claude/projects/my-app
echo '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"/usr/bin/true http://ulti-notch/claude"}]}]}}' > ~/.claude/settings.json
cat > ~/.local/bin/claude <<X
#!/bin/sh
read -r line; case "\$line" in *get_usage*) echo '{"type":"control_response","response":{"subtype":"success","response":{"rate_limits_available":true,"rate_limits":{"five_hour":{"utilization":37,"resets_at":"$(date -u -v+2H +%Y-%m-%dT%H:%M:%S)+00:00"},"seven_day":{"utilization":61,"resets_at":"$(date -u -v+3d +%Y-%m-%dT%H:%M:%S)+00:00"}}}}}';; esac
X
chmod +x ~/.local/bin/claude
for id in a b c d; do echo '{"type":"assistant","timestamp":"'$(date -u +%Y-%m-%dT%H:%M:%S)'.000Z","message":{"id":"'$id'","usage":{"input_tokens":3,"cache_creation_input_tokens":90000,"cache_read_input_tokens":2400000,"output_tokens":14000}}}'; done > ~/.claude/projects/my-app/1.jsonl

in_window() { # <dx> <dy>: a point in the app's window, from its corner
  osascript -e 'tell application "System Events" to tell process "UltiNotch" to get position of window "UltiNotch Settings"' | tr -d ' ' | awk -F, -v x="$1" -v y="$2" '{print $1+x, $2+y}'; }
film() { rm -f rec.mov; screencapture -v -C -V "$2" rec.mov & rec=$!; sleep 2.5; t0=$(perl -MTime::HiRes=time -e 'print time-1.5'); echo "FILM $1"; }
mark() { perl -MTime::HiRes=time -e 'printf "MARK %.1f %s\n", time-$ARGV[0], $ARGV[1]' "$t0" "$1"; }
send() { wait $rec; ls -l rec.mov; base64 -i rec.mov | tr -d '\n' | fold -w 60000 | awk -v f="$1" '{print "VID" f " " NR " " $0}'; echo; }

FakePlayer.app/Contents/MacOS/FakePlayer Yellow Coldplay 267 32 > player.log 2>&1 & player=$!; sleep 1
open $A; sleep 5; ./drag move $C 500
film 1 82
mark "Lyrics move with the song"; ./drag move $C 8; sleep 1; ./drag move $C 60; sleep 14; shot lyrics; ./drag move $C 500; sleep 1.5
mark "Claude plan limits and tokens (sample numbers)"; ./drag press 49 option; sleep 1; ./drag type "ai coding"; sleep 0.8; ./drag press 36 none; sleep 0.6; ./drag move $C 60; sleep 6; shot usage; ./drag move $C 500; sleep 1.5
mark "Hide the menu bar icon in Settings"; open $A; sleep 2.5; read -r TX TY < <(in_window 737 119); echo "click at $TX $TY"
./drag move $TX $TY; sleep 0.6; ./drag click $TX $TY; sleep 3; echo "icon setting $(defaults read $ID menuBar.shows)"; shot hidden-icon
./drag click $TX $TY; sleep 2; echo "icon setting $(defaults read $ID menuBar.shows)"
mark "Full screen: hidden, then click the notch"; ./drag full > full.log & full=$!; sleep 6; ./drag move $C 400; sleep 2; ./drag move $C 10; sleep 0.8; ./drag click $C 12; ./drag move $C 40; sleep 5; shot fullscreen; ./drag move $C 500; sleep 3; shot fullscreen-away; kill $full; sleep 2
mark "Quit from Settings"; open $A; sleep 2; read -r TX TY < <(in_window 698 390); echo "click at $TX $TY"; ./drag move $TX $TY; sleep 0.8; ./drag click $TX $TY; sleep 2
pgrep -x UltiNotch && echo "RESULT FAIL quit" || echo "RESULT PASS quit"; mark end; send 1
kill $player

echo hello > note.txt; open -a TextEdit note.txt; open /Applications; sleep 4; open $A; sleep 5
osascript -e 'tell application "System Events" to tell process "UltiNotch" to click button 1 of window "UltiNotch Settings"' 2>/dev/null
where_() { osascript -e "tell application \"System Events\" to tell process \"$1\" to get {position, size} of window 1" | tr -d ' '; }
put() { osascript -e "tell application \"System Events\" to tell process \"$1\"" -e "set position of window 1 to {$2, $3}" -e "set size of window 1 to {$4, $5}" -e 'end tell' >/dev/null; }
osascript -e 'tell application "Finder" to activate' -e 'delay 0.5' -e 'tell application "TextEdit" to activate' -e 'delay 0.5'
put Finder 420 330 540 320; put TextEdit 90 150 520 330; ./drag move 700 560; sleep 1
film 2 36
mark "Window snap: drag to the notch"; ./drag drag 420 164 $C 30 $((C-190)) 89 1; sleep 1.5; echo "left $(where_ TextEdit)"
./drag click 800 345; sleep 0.6
./drag drag 800 345 $C 30 $((C-153)) 89 1; sleep 1.5; echo "right $(where_ Finder)"
mark "Or press Control Option and an arrow"; ./drag press 123 control-option; sleep 1.6; echo "shortcut left $(where_ Finder)"
./drag press 124 control-option; sleep 1.6; echo "shortcut right $(where_ Finder)"
mark "Drop on Full to fill the screen"; ./drag drag 330 39 $C 30 $((C+172)) 89 1; sleep 1.5; echo "full $(where_ TextEdit)"; mark end; send 2
exit 0
