#!/bin/bash
# Archives the App Store edition and checks it for what Apple rejects.
# Usage: archive-app-store.sh <version> <build number> <privacy policy address>
set -euo pipefail
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate
# Package.swift reads this. The app quits at launch if the package was built without it.
export APP_STORE=1
xcodebuild archive -project UltiNotch.xcodeproj -scheme UltiNotchStore -configuration Release \
  -destination 'generic/platform=macOS' -archivePath build/UltiNotch.xcarchive -derivedDataPath build/store -quiet \
  MARKETING_VERSION="$1" CURRENT_PROJECT_VERSION="$2" PRIVACY_POLICY_URL="$3"

APP="build/UltiNotch.xcarchive/Products/Applications/Ulti Notch.app"
bad=0
problem() { echo "::error::$1"; bad=1; }
found="$(strings -a - "$APP/Contents/MacOS/Ulti Notch" | grep -E 'PrivateFrameworks|SkyLight|SLS(Main|Space|Show|Copy)|DisplayServices|MediaRemote|/usr/bin/perl' | sort -u || true)"
[ -z "$found" ] || problem "private API in the binary: $found"
[ ! -e "$APP/Contents/Frameworks/Sparkle.framework" ] || problem "Sparkle is inside"
[ ! -e "$APP/Contents/Resources/MediaBridge" ] || problem "the media bridge is inside"
codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -convert xml1 -o - - | tee build/entitlements.plist
[ "$(plutil -extract 'com\.apple\.security\.app-sandbox' raw build/entitlements.plist)" = true ] || problem "not sandboxed"
plutil -p "$APP/Contents/Info.plist"
[ "$(plutil -extract LSMinimumSystemVersion raw "$APP/Contents/Info.plist")" = 14.6 ] || problem "wrong minimum macOS"
lipo -archs "$APP/Contents/MacOS/Ulti Notch"
exit $bad
