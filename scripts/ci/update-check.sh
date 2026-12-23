#!/bin/bash
# Runs a real update with a throwaway key: an installed copy finds a newer one, checks its
# signature, replaces itself on quit and opens again. A wrongly signed one must be refused.
set -euo pipefail
APP="$1"; W="$(mktemp -d)"; PORT=8765; HERE="$PWD"
export VERSION=v9.9.9 BUILD=99999
newkey() { openssl rand -base64 32; }
key="$(newkey)"; public="$(SPARKLE_PRIVATE_KEY="$key" swift scripts/update-public-key.swift)"
mkdir "$W/new" "$W/site" "$W/installed"
prepare() { # <folder> <build>
  rm -rf "$1/Ulti Notch.app"; ditto "$APP" "$1/Ulti Notch.app"; local plist="$1/Ulti Notch.app/Contents/Info.plist"
  plutil -replace SUPublicEDKey -string "$public" "$plist"
  plutil -replace SUFeedURL -string "http://localhost:$PORT/appcast.xml" "$plist"
  plutil -replace CFBundleVersion -string "$2" "$plist"
  # Only for this test: a feed on this Mac, and no question before installing.
  plutil -replace NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$plist"
  plutil -replace SUAutomaticallyUpdate -bool YES "$plist"
  codesign --force --sign - --entitlements App/UltiNotch.entitlements "$1/Ulti Notch.app" 2>/dev/null
}
prepare "$W/new" "$BUILD"
ditto -c -k --keepParent "$W/new/Ulti Notch.app" "$W/site/new.zip"
python3 -m http.server $PORT --bind 127.0.0.1 --directory "$W/site" 2>> "$W/requests.log" & server=$!
trap 'kill $server; pkill -x "Ulti Notch" || true; rm -f "$HERE/appcast.xml"' EXIT

attempt() { # <signing key>; prints the build installed afterwards
  prepare "$W/installed" 1; : > "$W/requests.log"
  SPARKLE_PRIVATE_KEY="$1" scripts/make-appcast.sh "$W/site/new.zip" "http://localhost:$PORT/new.zip"
  mv appcast.xml "$W/site/"
  defaults delete io.github.vannaenae.UltiNotch SULastCheckTime 2>/dev/null || true
  open -n "$W/installed/Ulti Notch.app" --args -onboarded YES
  for _ in $(seq 30); do grep -q new.zip "$W/requests.log" && break; sleep 1; done
  sleep 8; pkill -x "Ulti Notch" || true; sleep 8
  plutil -extract CFBundleVersion raw "$W/installed/Ulti Notch.app/Contents/Info.plist"
}
bad="$(attempt "$(newkey)")"; good="$(attempt "$key")"
cat "$W/requests.log"
[ "$bad" = 1 ] && echo "PASS wrongly signed update refused" || { echo "FAIL wrongly signed update installed ($bad)"; exit 1; }
[ "$good" = "$BUILD" ] && echo "PASS update installed" || { echo "FAIL update not installed ($good)"; exit 1; }
codesign --verify --deep --strict "$W/installed/Ulti Notch.app"
open -n "$W/installed/Ulti Notch.app" --args -onboarded YES; sleep 5
pgrep -x "Ulti Notch" >/dev/null && echo "PASS updated app opens" || { echo "FAIL updated app doesn't open"; exit 1; }
