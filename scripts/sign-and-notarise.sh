#!/bin/bash
# Signs the app with a Developer ID, sends it to Apple for notarisation, staples the ticket.
set -euo pipefail
APP="$1"
keychain="$RUNNER_TEMP/release.keychain-db"; password="$(uuidgen)"
trap 'security delete-keychain "$keychain" 2>/dev/null; rm -f "$RUNNER_TEMP/id.p12" notarise.zip' EXIT
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -t 3600 "$keychain"
security unlock-keychain -p "$password" "$keychain"
base64 -D <<< "$DEVELOPER_ID_P12" > "$RUNNER_TEMP/id.p12"
security import "$RUNNER_TEMP/id.p12" -k "$keychain" -P "$DEVELOPER_ID_P12_PASSWORD" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain" $(security list-keychains -d user | tr -d '"')
identity="$(security find-identity -v -p codesigning "$keychain" | grep -m1 'Developer ID Application' | awk '{print $2}')"
[ -n "$identity" ] || { echo "::error::The certificate is not a Developer ID Application certificate"; exit 1; }

sign() { codesign --force --timestamp --options runtime --sign "$identity" "$@"; }
# Inside out: every nested program first, the app last.
sparkle="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
sign "$sparkle/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$sparkle/XPCServices/Downloader.xpc"
sign "$sparkle/Autoupdate"
sign "$sparkle/Updater.app"
sign "$APP/Contents/Frameworks/Sparkle.framework"
sign "$APP/Contents/Resources/MediaBridge/libUltiMedia.dylib"
sign --entitlements App/UltiNotch.entitlements "$APP"
codesign --verify --deep --strict "$APP"

ditto -c -k --keepParent "$APP" notarise.zip
xcrun notarytool submit notarise.zip --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD" --wait | tee notarise.log
grep -q 'status: Accepted' notarise.log || {
  id="$(awk '/id:/{print $2; exit}' notarise.log)"
  xcrun notarytool log "$id" --apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD"
  exit 1
}
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose "$APP"
